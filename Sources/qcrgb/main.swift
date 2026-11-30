import AppKit
import Foundation
import IOKit.hid
import QuadCastCore

let appBundleID = "local.quadcastlight"
let usage = """
qcrgb — управление подсветкой HyperX QuadCast 2 S

Использование:
  qcrgb solid <цвет>                 один цвет
  qcrgb dual <верх> <низ>            разные цвета сверху и снизу
  qcrgb breathing <цвет>             «дыхание»
  qcrgb blink <цвет>                 мигание
  qcrgb cycle <цвет> <цвет> [...]    плавная смена цветов
  qcrgb rainbow                      радуга
  qcrgb wave                         радужная волна по светодиодам
  qcrgb off                          выключить подсветку
  qcrgb release                      вернуть стандартную анимацию прошивки (только для приложения)
  qcrgb status                       показать текущие настройки приложения
  qcrgb sniff                        показать входящие HID-события микрофона (для исследования)

Цвета: #ff0080, ff0080, f08 или имена: red green blue white yellow orange purple pink cyan magenta

Опции:
  -b, --brightness <0-100>   яркость (по умолчанию 100)
  -s, --speed <0.1-3>        скорость анимации (по умолчанию 1)
  -f, --foreground           работать самостоятельно, даже если запущено приложение
  -t, --time <сек>           (с -f) остановиться через N секунд
      --delay <мс>           пауза между пакетами групп (по умолчанию 0)
  -v, --verbose              показать обмен с устройством

Если запущено приложение QuadCast Light, команда передаётся ему.
Иначе qcrgb сам держит подсветку, пока не нажать Ctrl+C: прошивка
возвращает свою анимацию, если цвет не обновлять каждые ~300 мс.
"""

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(("Ошибка: " + msg + "\n").data(using: .utf8)!)
    exit(1)
}

func parseColor(_ s: String) -> RGB {
    guard let c = RGB(string: s) else { fail("не понимаю цвет «\(s)»") }
    return c
}

var args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args.contains("-h") || args.contains("--help") { print(usage); exit(0) }

var brightness: Double?
var speed: Double?
var foreground = false
var verbose = false
var duration: Double?
var delayMs: Double = 0
var positional: [String] = []

var i = 0
while i < args.count {
    let a = args[i]
    func value() -> String {
        i += 1
        guard i < args.count else { fail("у опции \(a) нет значения") }
        return args[i]
    }
    switch a {
    case "-b", "--brightness":
        guard let v = Double(value()), (0...100).contains(v) else { fail("яркость — число 0…100") }
        brightness = v / 100
    case "-s", "--speed":
        guard let v = Double(value()), v > 0 else { fail("скорость — положительное число") }
        speed = min(3, max(0.1, v))
    case "-f", "--foreground": foreground = true
    case "-v", "--verbose": verbose = true
    case "-t", "--time":
        guard let v = Double(value()), v > 0 else { fail("время — положительное число секунд") }
        duration = v
    case "--delay":
        guard let v = Double(value()), v >= 0 else { fail("задержка — число мс") }
        delayMs = v
    default: positional.append(a)
    }
    i += 1
}

let command = positional.first!.lowercased()
let params = Array(positional.dropFirst())

// MARK: служебные команды

if command == "sniff" {
    sniff()
}

func appRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).isEmpty
}
func savedSettings() -> LightSettings {
    // CFPreferences с явным id: UserDefaults(suiteName:) молча не работает,
    // когда qcrgb запущен изнутри бандла приложения (тот же bundle id).
    CFPreferencesAppSynchronize(appBundleID as CFString)
    let raw = CFPreferencesCopyAppValue("settings" as CFString, appBundleID as CFString) as? String
    return raw.flatMap(LightSettings.decode) ?? LightSettings()
}

if command == "status" {
    let s = savedSettings()
    print("Приложение: \(appRunning() ? "запущено" : "не запущено")")
    print("Режим: \(s.mode.rawValue) (\(s.mode.title))")
    print("Цвет: \(s.color.hex), второй: \(s.color2.hex), палитра: \(s.palette.map(\.hex).joined(separator: " "))")
    print("Яркость: \(Int(s.brightness * 100))%, скорость: \(s.speed)")
    exit(0)
}

if command == "release" {
    guard appRunning() else { print("Приложение не запущено — прошивка и так управляет подсветкой."); exit(0) }
    DistributedNotificationCenter.default().postNotificationName(
        .init("\(appBundleID).release"), object: nil, userInfo: nil, deliverImmediately: true)
    print("Управление возвращено прошивке.")
    exit(0)
}

// MARK: команды подсветки

var settings = savedSettings()
if let b = brightness { settings.brightness = b }
if let s = speed { settings.speed = s }

switch command {
case "solid", "color":
    guard params.count == 1 else { fail("укажите один цвет: qcrgb solid red") }
    settings.mode = .solid; settings.color = parseColor(params[0])
case "dual":
    guard params.count == 2 else { fail("укажите два цвета: qcrgb dual red blue") }
    settings.mode = .dual; settings.color = parseColor(params[0]); settings.color2 = parseColor(params[1])
case "breathing", "breathe":
    settings.mode = .breathing
    if let c = params.first { settings.color = parseColor(c) }
case "blink":
    settings.mode = .blink
    if let c = params.first { settings.color = parseColor(c) }
case "cycle":
    settings.mode = .cycle
    if !params.isEmpty {
        guard params.count >= 2 else { fail("для смены нужно минимум два цвета") }
        settings.palette = params.map(parseColor)
    }
case "rainbow": settings.mode = .rainbow
case "wave": settings.mode = .wave
case "off": settings.mode = .off
default: fail("неизвестная команда «\(command)». Справка: qcrgb --help")
}

if !foreground && appRunning() {
    DistributedNotificationCenter.default().postNotificationName(
        .init("\(appBundleID).set"), object: nil,
        userInfo: ["settings": settings.encoded()], deliverImmediately: true)
    print("Отправлено в QuadCast Light: \(settings.mode.title)")
    exit(0)
}

// Самостоятельная работа
if !LightEngine.hasPermission() {
    LightEngine.requestPermission()
}
let engine = LightEngine(settings: settings)
engine.verbose = verbose
engine.interGroupDelay = delayMs / 1000
engine.onStatus = { st in
    FileHandle.standardError.write("[\(st.title)]\n".data(using: .utf8)!)
    if st == .needsPermission {
        FileHandle.standardError.write("Разрешите доступ приложению Терминал: Системные настройки → Конфиденциальность и безопасность → Мониторинг ввода.\n".data(using: .utf8)!)
    }
}
signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
let sigSources = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { engine.stop() }
    src.resume()
    return src
}
print("\(settings.mode.title). Ctrl+C — остановить (вернётся анимация прошивки).")
engine.start()
let started = Date()
while engine.isRunning {
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    if let d = duration, Date().timeIntervalSince(started) > d { engine.stop() }
}
Thread.sleep(forTimeInterval: 0.4) // даём потоку закрыть устройство
_ = sigSources

// MARK: sniff

func sniff() -> Never {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: QuadCastDevice.vendorID] as CFDictionary)
    IOHIDManagerRegisterInputReportCallback(manager, { _, _, sender, _, reportID, report, length in
        let dev = Unmanaged<IOHIDDevice>.fromOpaque(sender!).takeUnretainedValue()
        let pid = IOHIDDeviceGetProperty(dev, kIOHIDProductIDKey as CFString) as? Int ?? 0
        let page = IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
        let bytes = UnsafeBufferPointer(start: report, count: length)
        let last = bytes.lastIndex(where: { $0 != 0 }).map { $0 + 1 } ?? 1
        let hex = bytes.prefix(max(4, last)).map { String(format: "%02x", $0) }.joined(separator: " ")
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        print("\(ts)  pid=\(String(format: "%04x", pid)) page=\(String(format: "%04x", page)) id=\(String(format: "%02x", reportID))  \(hex)")
        fflush(stdout)
    }, nil)
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    let r = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    let devs = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.count ?? 0
    print("Слушаю \(devs) HID-интерфейсов HyperX (код открытия 0x\(String(UInt32(bitPattern: r), radix: 16))). Покрутите/нажмите ручку, коснитесь сенсора mute. Ctrl+C — выход.")
    CFRunLoopRun()
    exit(0)
}
