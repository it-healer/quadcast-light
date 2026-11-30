import Foundation
import IOKit.hid

public enum EngineStatus: Equatable, Sendable {
    case stopped
    case searching
    case connected
    case needsPermission
    case error(String)

    public var title: String {
        switch self {
        case .stopped: return "Остановлено — работает анимация прошивки"
        case .searching: return "Поиск микрофона…"
        case .connected: return "Подключено"
        case .needsPermission: return "Нужен доступ «Мониторинг ввода»"
        case .error(let e): return e
        }
    }
}

/// Держит связь с микрофоном в отдельном потоке и непрерывно отправляет кадры.
/// Прошивка требует обновления примерно раз в 300 мс, иначе возвращает свою анимацию.
public final class LightEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var _settings: LightSettings
    private var running = false
    private var thread: Thread?
    private let startTime = Date()

    public var onStatus: (@Sendable (EngineStatus) -> Void)?
    public var verbose = false
    public var interGroupDelay: TimeInterval = 0

    /// Максимальный интервал между кадрами.
    public var refreshInterval: TimeInterval = 0.25

    public init(settings: LightSettings) { _settings = settings }

    public var settings: LightSettings {
        get { lock.lock(); defer { lock.unlock() }; return _settings }
        set { lock.lock(); _settings = newValue; lock.unlock() }
    }

    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }

    public func start() {
        lock.lock()
        guard !running else { lock.unlock(); return }
        running = true
        lock.unlock()
        let t = Thread { [weak self] in self?.loop() }
        t.name = "QuadCast HID"
        t.qualityOfService = .userInitiated
        thread = t
        t.start()
    }

    public func stop() {
        lock.lock(); running = false; lock.unlock()
    }

    /// Проверка/запрос разрешения «Мониторинг ввода».
    public static func hasPermission() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public static func requestPermission() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    private func report(_ s: EngineStatus, _ last: inout EngineStatus?) {
        guard s != last else { return }
        last = s
        onStatus?(s)
    }

    private func loop() {
        let dev = QuadCastDevice()
        dev.verbose = verbose
        dev.interGroupDelay = interGroupDelay
        var last: EngineStatus?
        var failures = 0

        while isRunning {
            if !dev.isOpen {
                do {
                    try dev.open()
                    failures = 0
                } catch let e as QuadCastError {
                    dev.close()
                    failures += 1
                    if case .openFailed(let r) = e, r == kIOReturnNotPermitted || r == kIOReturnNotPrivileged {
                        report(.needsPermission, &last)
                    } else if case .notFound = e {
                        report(.searching, &last)
                    } else {
                        report(.error(e.description), &last)
                    }
                    dev.pump(min(3, 0.3 * Double(failures)))
                    continue
                } catch {
                    dev.pump(1); continue
                }
            }

            let began = Date()
            let s = settings
            let frame = FrameGenerator.frame(s, at: Date().timeIntervalSince(startTime))
            do {
                try dev.send(frame: frame)
                failures = 0
                report(.connected, &last)
            } catch {
                if verbose { FileHandle.standardError.write("Ошибка кадра: \(error)\n".data(using: .utf8)!) }
                dev.close()
                failures += 1
                report(.searching, &last)
                dev.pump(min(3, 0.3 * Double(failures)))
                continue
            }
            // для анимаций шлём кадры подряд, для статики — с интервалом
            let elapsed = Date().timeIntervalSince(began)
            let wait = FrameGenerator.isAnimated(s.mode) ? 0.0 : max(0, refreshInterval - elapsed)
            if wait > 0 { dev.pump(wait) }
        }
        dev.close()
        report(.stopped, &last)
    }
}
