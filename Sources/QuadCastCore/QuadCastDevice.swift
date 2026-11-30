import Foundation
import IOKit
import IOKit.hid

/// Цвет в формате RGB, 0...255.
public struct RGB: Equatable, Hashable, Codable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r; self.g = g; self.b = b
    }

    public static let black = RGB(0, 0, 0)
    public static let white = RGB(255, 255, 255)

    /// Разбор "#ff8800", "ff8800", "f80" или имени цвета.
    public init?(string: String) {
        let s = string.trimmingCharacters(in: .whitespaces).lowercased()
        if let named = RGB.named[s] { self = named; return }
        var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }

    public var hex: String { String(format: "#%02x%02x%02x", r, g, b) }

    public static let named: [String: RGB] = [
        "red": RGB(255, 0, 0), "green": RGB(0, 255, 0), "blue": RGB(0, 0, 255),
        "white": RGB(255, 255, 255), "black": RGB(0, 0, 0), "off": RGB(0, 0, 0),
        "yellow": RGB(255, 200, 0), "orange": RGB(255, 80, 0), "purple": RGB(150, 0, 255),
        "pink": RGB(255, 40, 120), "cyan": RGB(0, 255, 255), "magenta": RGB(255, 0, 255),
    ]

    /// HSV → RGB, h в [0, 1).
    public static func hsv(_ h: Double, _ s: Double = 1, _ v: Double = 1) -> RGB {
        let hh = (h - floor(h)) * 6
        let i = Int(hh) % 6
        let f = hh - floor(hh)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        let (r, g, b): (Double, Double, Double)
        switch i {
        case 0: (r, g, b) = (v, t, p)
        case 1: (r, g, b) = (q, v, p)
        case 2: (r, g, b) = (p, v, t)
        case 3: (r, g, b) = (p, q, v)
        case 4: (r, g, b) = (t, p, v)
        default: (r, g, b) = (v, p, q)
        }
        return RGB(UInt8(clamping: Int((r * 255).rounded())),
                   UInt8(clamping: Int((g * 255).rounded())),
                   UInt8(clamping: Int((b * 255).rounded())))
    }

    public func scaled(_ k: Double) -> RGB {
        let k = max(0, min(1, k))
        return RGB(UInt8((Double(r) * k).rounded()), UInt8((Double(g) * k).rounded()), UInt8((Double(b) * k).rounded()))
    }

    public static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        let t = max(0, min(1, t))
        func m(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8((Double(x) + (Double(y) - Double(x)) * t).rounded()) }
        return RGB(m(a.r, b.r), m(a.g, b.g), m(a.b, b.b))
    }
}

/// Один кадр подсветки: 6 групп по 20 светодиодов (группы 0–1 — верх, 2–5 — низ).
public struct Frame: Equatable, Sendable {
    public static let groupCount = 6
    public static let ledsPerGroup = 20
    public static let upperGroups = 2

    public var groups: [[RGB]]

    public init(groups: [[RGB]]) { self.groups = groups }

    public init(upper: RGB, lower: RGB) {
        groups = (0..<Frame.groupCount).map { g in
            Array(repeating: g < Frame.upperGroups ? upper : lower, count: Frame.ledsPerGroup)
        }
    }

    public init(all c: RGB) { self.init(upper: c, lower: c) }

    public static let off = Frame(all: .black)

    public func scaled(_ k: Double) -> Frame {
        Frame(groups: groups.map { $0.map { $0.scaled(k) } })
    }
}

public enum QuadCastError: Error, CustomStringConvertible {
    case notFound
    case openFailed(IOReturn)
    case writeFailed(IOReturn)
    case noAck

    public var description: String {
        switch self {
        case .notFound: return "Микрофон HyperX QuadCast 2 S (03f0:02b5) не найден"
        case .openFailed(let r):
            if r == kIOReturnNotPermitted || r == kIOReturnNotPrivileged {
                return "Нет доступа к устройству (0x\(String(UInt32(bitPattern: r), radix: 16))). Разрешите «Мониторинг ввода» в Системных настройках → Конфиденциальность и безопасность."
            }
            return "Не удалось открыть устройство: 0x\(String(UInt32(bitPattern: r), radix: 16))"
        case .writeFailed(let r): return "Ошибка записи в устройство: 0x\(String(UInt32(bitPattern: r), radix: 16))"
        case .noAck: return "Устройство не ответило на команду"
        }
    }
}

/// Низкоуровневый доступ к контроллеру подсветки QuadCast 2 S через IOKit HID.
///
/// Протокол (64-байтные output-репорты, первый байт — report ID):
///   0x10 0x01                — инициализация / захват управления
///   0x44 0x01 0x06           — начало кадра из 6 групп
///   0x44 0x02 <g> 00 RGB×20  — данные группы g
/// Каждый репорт подтверждается input-репортом. Если кадры не присылать
/// примерно раз в 300 мс, прошивка возвращает свою стандартную анимацию.
///
/// Все вызовы должны идти из одного потока: ответы принимаются через run loop текущего потока.
public final class QuadCastDevice {
    public static let vendorID = 0x03F0
    public static let productID = 0x02B5
    static let packetSize = 64

    /// Пауза между пакетами групп. Значение из исследованной реализации; можно уменьшить, если прошивка успевает.
    public var interGroupDelay: TimeInterval = 0
    public var ackTimeout: TimeInterval = 0.1
    public var verbose = false

    private let manager: IOHIDManager
    private var device: IOHIDDevice?
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private var lastInput: [UInt8]?
    private var initialized = false
    private var removed = false
    private var runLoop: CFRunLoop?

    public init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey: QuadCastDevice.vendorID,
            kIOHIDProductIDKey: QuadCastDevice.productID,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
    }

    deinit {
        close()
        inputBuffer.deallocate()
    }

    public var isOpen: Bool { device != nil && !removed }

    /// Ищет HID-интерфейс с vendor-коллекцией 0xFF13/0xFF00 (это тот, что принимает report ID 0x10 и 0x44).
    private func findLightingDevice() -> IOHIDDevice? {
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return nil }
        func intProp(_ d: IOHIDDevice, _ key: String) -> Int? {
            IOHIDDeviceGetProperty(d, key as CFString) as? Int
        }
        func hasVendorPair(_ d: IOHIDDevice) -> Bool {
            guard let pairs = IOHIDDeviceGetProperty(d, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Int]] else { return false }
            return pairs.contains { $0[kIOHIDDeviceUsagePageKey] == 0xFF13 && $0[kIOHIDDeviceUsageKey] == 0xFF00 }
        }
        let candidates = Array(set)
        if let d = candidates.first(where: hasVendorPair) { return d }
        // запасной вариант: интерфейс, который система видит как «мышь»
        return candidates.first { intProp($0, kIOHIDPrimaryUsagePageKey) == 1 && intProp($0, kIOHIDPrimaryUsageKey) == 2 }
    }

    public func open() throws {
        close()
        removed = false
        initialized = false
        let r0 = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if r0 != kIOReturnSuccess && verbose { log("IOHIDManagerOpen: 0x\(String(UInt32(bitPattern: r0), radix: 16))") }
        guard let dev = findLightingDevice() else { throw QuadCastError.notFound }
        let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { throw QuadCastError.openFailed(r) }
        device = dev
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(dev, inputBuffer, QuadCastDevice.packetSize, { ctx, _, _, _, _, report, length in
            guard let ctx else { return }
            let me = Unmanaged<QuadCastDevice>.fromOpaque(ctx).takeUnretainedValue()
            me.lastInput = Array(UnsafeBufferPointer(start: report, count: length))
        }, ctx)
        IOHIDDeviceRegisterRemovalCallback(dev, { ctx, _, _ in
            guard let ctx else { return }
            Unmanaged<QuadCastDevice>.fromOpaque(ctx).takeUnretainedValue().removed = true
        }, ctx)
        let rl = CFRunLoopGetCurrent()!
        runLoop = rl
        IOHIDDeviceScheduleWithRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
        if verbose { log("Устройство открыто") }
    }

    public func close() {
        guard let dev = device else { return }
        if let rl = runLoop { IOHIDDeviceUnscheduleFromRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue) }
        IOHIDDeviceRegisterInputReportCallback(dev, inputBuffer, QuadCastDevice.packetSize, nil, nil)
        IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        device = nil
        runLoop = nil
        initialized = false
    }

    /// Отправляет 64-байтный пакет и (опционально) ждёт ответа.
    @discardableResult
    func send(_ packet: [UInt8], expectAck: Bool = true) throws -> [UInt8]? {
        guard let dev = device, !removed else { throw QuadCastError.notFound }
        var buf = packet
        if buf.count < QuadCastDevice.packetSize { buf += Array(repeating: 0, count: QuadCastDevice.packetSize - buf.count) }
        lastInput = nil
        let r = buf.withUnsafeBufferPointer { p in
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(buf[0]), p.baseAddress!, p.count)
        }
        if verbose { log("→ " + hexdump(buf.prefix(8)) + (r == kIOReturnSuccess ? "" : "  [0x\(String(UInt32(bitPattern: r), radix: 16))]")) }
        guard r == kIOReturnSuccess else { throw QuadCastError.writeFailed(r) }
        guard expectAck else { return nil }
        let deadline = Date().addingTimeInterval(ackTimeout)
        while lastInput == nil && Date() < deadline && !removed {
            CFRunLoopRunInMode(.defaultMode, 0.005, true)
        }
        if verbose { log("← " + (lastInput.map { hexdump($0.prefix(8)) } ?? "(нет ответа)")) }
        guard let ack = lastInput else { throw QuadCastError.noAck }
        return ack
    }

    /// Захват управления подсветкой у прошивки.
    public func initialize() throws {
        try send([0x10, 0x01])
        initialized = true
    }

    /// Отправляет один кадр. Вызывать регулярно (не реже раза в ~300 мс).
    public func send(frame: Frame) throws {
        do {
            if !initialized { try initialize() }
            try send([0x44, 0x01, UInt8(Frame.groupCount)])
            for (g, leds) in frame.groups.enumerated() {
                var p: [UInt8] = [0x44, 0x02, UInt8(g), 0x00]
                for c in leds.prefix(Frame.ledsPerGroup) { p += [c.r, c.g, c.b] }
                try send(p)
                if interGroupDelay > 0 { pump(interGroupDelay) }
            }
        } catch {
            initialized = false
            throw error
        }
    }

    /// Ждёт, обрабатывая события run loop (ответы, отключение).
    public func pump(_ seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, max(0.001, deadline.timeIntervalSinceNow), true)
        }
    }

    private func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
    private func hexdump<S: Sequence>(_ b: S) -> String where S.Element == UInt8 { b.map { String(format: "%02x", $0) }.joined(separator: " ") }
}
