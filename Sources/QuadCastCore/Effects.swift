import Foundation

public enum LightMode: String, Codable, CaseIterable, Sendable {
    case off, solid, dual, breathing, blink, cycle, rainbow, wave

    public var title: String {
        switch self {
        case .off: return "Выкл"
        case .solid: return "Цвет"
        case .dual: return "Верх/низ"
        case .breathing: return "Дыхание"
        case .blink: return "Мигание"
        case .cycle: return "Смена цветов"
        case .rainbow: return "Радуга"
        case .wave: return "Волна"
        }
    }

    public var symbol: String {
        switch self {
        case .off: return "lightbulb.slash"
        case .solid: return "circle.fill"
        case .dual: return "circle.lefthalf.filled"
        case .breathing: return "wind"
        case .blink: return "light.beacon.max"
        case .cycle: return "arrow.triangle.2.circlepath"
        case .rainbow: return "rainbow"
        case .wave: return "water.waves"
        }
    }
}

/// Все настройки подсветки. Сохраняются в UserDefaults и передаются из CLI в приложение.
public struct LightSettings: Codable, Equatable, Sendable {
    public var mode: LightMode = .solid
    /// Основной цвет (для «Верх/низ» — верхний).
    public var color: RGB = RGB(255, 0, 60)
    /// Второй цвет (для «Верх/низ» — нижний).
    public var color2: RGB = RGB(0, 90, 255)
    /// Палитра для режима «Смена цветов».
    public var palette: [RGB] = [RGB(255, 0, 0), RGB(0, 255, 0), RGB(0, 0, 255)]
    /// Яркость 0...1.
    public var brightness: Double = 1.0
    /// Скорость анимации, 0.1...3 (1 — обычная).
    public var speed: Double = 1.0

    public init() {}

    public func encoded() -> String {
        String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "{}"
    }

    public static func decode(_ s: String) -> LightSettings? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LightSettings.self, from: d)
    }
}

/// Строит кадр для момента времени t (секунды).
public enum FrameGenerator {
    public static func frame(_ s: LightSettings, at t: Double) -> Frame {
        let speed = max(0.05, s.speed)
        let f: Frame
        switch s.mode {
        case .off:
            return .off
        case .solid:
            f = Frame(all: s.color)
        case .dual:
            f = Frame(upper: s.color, lower: s.color2)
        case .breathing:
            // плавная синусоида, период ~4 с при скорости 1
            let phase = (sin(t * speed * .pi / 2) + 1) / 2
            f = Frame(all: s.color.scaled(0.05 + 0.95 * phase))
        case .blink:
            let on = Int(floor(t * speed * 2)) % 2 == 0
            f = Frame(all: on ? s.color : .black)
        case .cycle:
            let pal = s.palette.isEmpty ? [s.color] : s.palette
            let pos = t * speed / 2.5            // ~2.5 с на цвет
            let i = Int(floor(pos)) % pal.count
            let next = pal[(i + 1) % pal.count]
            // половину времени держим цвет, половину — плавный переход
            let frac = pos - floor(pos)
            let k = frac < 0.5 ? 0 : (frac - 0.5) * 2
            f = Frame(all: RGB.mix(pal[i], next, k))
        case .rainbow:
            f = Frame(all: RGB.hsv(t * speed / 8))
        case .wave:
            // разные оттенки по светодиодам; итоговый рисунок зависит от того,
            // как прошивка раскладывает индексы по кольцу
            let total = Double(Frame.groupCount * Frame.ledsPerGroup)
            let groups = (0..<Frame.groupCount).map { g in
                (0..<Frame.ledsPerGroup).map { i -> RGB in
                    let idx = Double(g * Frame.ledsPerGroup + i)
                    return RGB.hsv(idx / total + t * speed / 6)
                }
            }
            f = Frame(groups: groups)
        }
        return s.brightness >= 0.999 ? f : f.scaled(s.brightness)
    }

    /// Нужна ли анимация (или достаточно повторять один и тот же кадр).
    public static func isAnimated(_ m: LightMode) -> Bool {
        switch m {
        case .off, .solid, .dual: return false
        default: return true
        }
    }
}
