import AppKit
import QuadCastCore
import ServiceManagement
import SwiftUI

let bundleID = Bundle.main.bundleIdentifier ?? "local.quadcastlight"

// MARK: - Модель

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: LightSettings {
        didSet {
            guard settings != oldValue else { return }
            engine.settings = settings
            save()
        }
    }
    /// Управляет ли приложение подсветкой (иначе — стандартная анимация прошивки).
    @Published var controlling: Bool {
        didSet {
            UserDefaults.standard.set(controlling, forKey: "controlling")
            controlling ? engine.start() : engine.stop()
        }
    }
    @Published var status: EngineStatus = .stopped
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?

    private let engine: LightEngine
    private var observers: [NSObjectProtocol] = []

    init() {
        let saved = UserDefaults.standard.string(forKey: "settings").flatMap(LightSettings.decode) ?? LightSettings()
        settings = saved
        engine = LightEngine(settings: saved)
        controlling = UserDefaults.standard.object(forKey: "controlling") as? Bool ?? true

        engine.onStatus = { [weak self] st in
            Task { @MainActor in self?.status = st }
        }
        if !LightEngine.hasPermission() { LightEngine.requestPermission() }
        if controlling { engine.start() }

        // команды от CLI qcrgb
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: .init("\(bundleID).set"), object: nil, queue: .main) { [weak self] n in
            guard let json = n.userInfo?["settings"] as? String, let s = LightSettings.decode(json) else { return }
            Task { @MainActor in
                self?.settings = s
                if self?.controlling == false { self?.controlling = true }
            }
        })
        observers.append(dnc.addObserver(forName: .init("\(bundleID).release"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.controlling = false }
        })
    }

    private func save() {
        UserDefaults.standard.set(settings.encoded(), forKey: "settings")
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Не удалось: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openPermissionSettings() {
        LightEngine.requestPermission()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    func shutdown() { engine.stop() }
}

// MARK: - Цвета

extension RGB {
    var color: Color { Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
    init(color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(UInt8(clamping: Int((ns.redComponent * 255).rounded())),
                  UInt8(clamping: Int((ns.greenComponent * 255).rounded())),
                  UInt8(clamping: Int((ns.blueComponent * 255).rounded())))
    }
}

let presetColors: [RGB] = [
    RGB(255, 0, 0), RGB(255, 80, 0), RGB(255, 200, 0), RGB(0, 255, 0),
    RGB(0, 255, 255), RGB(0, 80, 255), RGB(150, 0, 255), RGB(255, 0, 140), RGB(255, 255, 255),
]

struct ColorRow: View {
    let title: String
    @Binding var value: RGB
    @State private var hexText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                TextField("#rrggbb", text: $hexText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: 80)
                    .onSubmit { if let c = RGB(string: hexText) { value = c } else { hexText = value.hex } }
                ColorPicker("", selection: Binding(get: { value.color }, set: { value = RGB(color: $0) }), supportsOpacity: false)
                    .labelsHidden()
            }
            HStack(spacing: 6) {
                ForEach(presetColors, id: \.self) { c in
                    Button { value = c } label: {
                        Circle().fill(c.color)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(value == c ? Color.primary : Color.primary.opacity(0.15),
                                                           lineWidth: value == c ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help(c.hex)
                }
            }
        }
        .onAppear { hexText = value.hex }
        .onChange(of: value) { hexText = $0.hex }
    }
}

// MARK: - Интерфейс

struct ModeButton: View {
    let mode: LightMode
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: mode.symbol).font(.system(size: 15))
                Text(mode.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PaletteEditor: View {
    @Binding var palette: [RGB]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Цвета для смены").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(palette.indices, id: \.self) { i in
                    ColorPicker("", selection: Binding(
                        get: { palette.indices.contains(i) ? palette[i].color : .black },
                        set: { if palette.indices.contains(i) { palette[i] = RGB(color: $0) } }),
                        supportsOpacity: false)
                        .labelsHidden()
                        .contextMenu {
                            if palette.count > 2 { Button("Удалить") { palette.remove(at: i) } }
                        }
                }
                if palette.count < 8 {
                    Button { palette.append(RGB.hsv(Double(palette.count) / 8)) } label: { Image(systemName: "plus.circle") }
                        .buttonStyle(.borderless)
                        .help("Добавить цвет")
                }
                if palette.count > 2 {
                    Button { palette.removeLast() } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Убрать последний")
                }
            }
        }
    }
}

struct PolarPatternInfo: View {
    @State private var expanded = false
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                pattern("Кардиоида", "голос перед микрофоном: стримы, подкасты соло")
                pattern("Стерео", "запись инструментов и ASMR, левый/правый канал")
                pattern("Всенаправленная", "звук со всех сторон: конференции, группа людей")
                pattern("Двунаправленная (восьмёрка)", "два собеседника напротив друг друга")
                Divider()
                Text("Как переключить: зажмите ручку на ~2 секунды, затем поворачивайте её — кольцо подсветки покажет выбранную диаграмму. Нажмите, чтобы подтвердить.")
                    .font(.caption)
                Text("Программно диаграмму не переключить: прошивка QuadCast 2 S не даёт macOS такой команды, а протокол NGENUITY для неё не опубликован.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 4)
        } label: {
            Label("Диаграмма направленности", systemImage: "dot.radiowaves.left.and.right")
                .font(.subheadline)
        }
    }

    private func pattern(_ name: String, _ desc: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption).bold()
            Text(desc).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            Group {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(LightMode.allCases, id: \.self) { m in
                        ModeButton(mode: m, selected: model.settings.mode == m) { model.settings.mode = m }
                    }
                }
                modeControls
            }
            .disabled(!model.controlling)
            .opacity(model.controlling ? 1 : 0.45)
            Divider()
            PolarPatternInfo()
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    private var statusColor: Color {
        switch model.status {
        case .connected: return .green
        case .searching: return .orange
        case .stopped: return .gray
        default: return .red
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("QuadCast 2 S").font(.headline)
                Spacer()
                Toggle("", isOn: $model.controlling).toggleStyle(.switch).labelsHidden()
                    .help("Выключите, чтобы вернуть стандартную анимацию прошивки")
            }
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(model.status.title).font(.caption).foregroundStyle(.secondary)
            }
            if model.status == .needsPermission {
                Button("Открыть настройки «Мониторинг ввода»") { model.openPermissionSettings() }
                    .font(.caption)
                Text("Включите QuadCast Light в списке, затем перезапустите приложение.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var modeControls: some View {
        let mode = model.settings.mode
        switch mode {
        case .solid, .breathing, .blink:
            ColorRow(title: "Цвет", value: $model.settings.color)
        case .dual:
            ColorRow(title: "Верх", value: $model.settings.color)
            ColorRow(title: "Низ", value: $model.settings.color2)
        case .cycle:
            PaletteEditor(palette: $model.settings.palette)
        case .off, .rainbow, .wave:
            EmptyView()
        }

        if mode != .off {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: "sun.max").foregroundStyle(.secondary)
                    Slider(value: $model.settings.brightness, in: 0.05...1)
                    Text("\(Int(model.settings.brightness * 100))%").font(.caption.monospacedDigit()).frame(width: 36, alignment: .trailing)
                }
                if FrameGenerator.isAnimated(mode) {
                    HStack {
                        Image(systemName: "speedometer").foregroundStyle(.secondary)
                        Slider(value: $model.settings.speed, in: 0.1...3)
                        Text(String(format: "×%.1f", model.settings.speed)).font(.caption.monospacedDigit()).frame(width: 36, alignment: .trailing)
                    }
                }
            }
        } else {
            Text("Подсветка выключена, пока приложение запущено.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Запускать при входе в систему", isOn: Binding(
                get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                .font(.caption)
            if let e = model.loginError { Text(e).font(.caption2).foregroundStyle(.red) }
            HStack {
                Text("CLI: qcrgb --help").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("Выйти") { model.shutdown(); NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
    }
}

// MARK: - Приложение

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // даём потоку закрыть устройство
        Thread.sleep(forTimeInterval: 0.3)
        return .terminateNow
    }
}

struct QuadCastLightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(model)
        } label: {
            Image(systemName: model.controlling && model.settings.mode != .off ? "mic.circle.fill" : "mic.circle")
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Снимок окна для документации: QuadCastLight --snapshot out.png [--light]

@MainActor
func runSnapshot(path: String, dark: Bool) -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let model = AppModel()
    let root = ContentView()
        .environmentObject(model)
        .background(Color(nsColor: .windowBackgroundColor))
    let host = NSHostingView(rootView: root)
    let win = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    win.contentView = host
    win.setContentSize(host.fittingSize)
    win.setFrameOrigin(NSPoint(x: 40, y: 80))
    win.orderFrontRegardless()
    // ждём подключения к микрофону, чтобы статус был настоящим
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
        win.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        // всегда 2x, независимо от экрана
        let size = host.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let ok = (try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))) != nil
        model.shutdown()
        Thread.sleep(forTimeInterval: 0.3)
        exit(ok ? 0 : 1)
    }
    app.run()
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated {
        runSnapshot(path: CommandLine.arguments[i + 1], dark: !CommandLine.arguments.contains("--light"))
    }
}

QuadCastLightApp.main()
