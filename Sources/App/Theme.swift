import SwiftUI

func adaptive(_ light: UInt32, _ dark: UInt32, _ alpha: CGFloat = 1) -> Color {
    func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha) }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark) : c(light) })
}

/// One rule for the whole app: temperature runs green → amber → red, fans are blue, everything else is neutral gray.
enum Ink {
    static let fan = adaptive(0x1F7AE6, 0x4DA3FF)
    static let critical = adaptive(0xD93030, 0xFF4545)
    static let warning = adaptive(0xE08A00, 0xFFB23E)
    static let good = adaptive(0x12A584, 0x35C9A5)
    static let heat = adaptive(0xE85D1F, 0xFF7A3C)

    static let stageTop = adaptive(0xFBFBFC, 0x1D2027), stageBottom = adaptive(0xF1F2F5, 0x15171C)
    static let hair = Color.primary.opacity(0.09)      // Hairline separators
    static let grid = Color.primary.opacity(0.07)
    static let well = Color.primary.opacity(0.06)      // Recessed background
    static let wellStrong = Color.primary.opacity(0.13)

    private static let stops: [(t: Double, light: UInt32, dark: UInt32)] = [
        (45, 0x12A584, 0x35C9A5), (62, 0x6BA63A, 0x9ACB5C), (76, 0xE08A00, 0xFFB23E), (88, 0xE85D1F, 0xFF7A3C), (97, 0xD93030, 0xFF4545),
    ]
    static func temp(_ t: Double) -> Color {
        guard let f = stops.first, let l = stops.last, t.isFinite else { return .secondary }
        if t <= f.t { return adaptive(f.light, f.dark) }
        if t >= l.t { return adaptive(l.light, l.dark) }
        for (a, b) in zip(stops, stops.dropFirst()) where t <= b.t {
            let k = (t - a.t) / (b.t - a.t)
            return adaptive(mix(a.light, b.light, k), mix(a.dark, b.dark, k))
        }
        return adaptive(l.light, l.dark)
    }
    private static func mix(_ a: UInt32, _ b: UInt32, _ k: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { r, s in
            let x = Double(a >> UInt32(s) & 255), y = Double(b >> UInt32(s) & 255)
            return r | UInt32((x + (y - x) * k).rounded()) << UInt32(s)
        }
    }
    /// Vertical gradient aligned with the temperature scale: the line takes the color of the temperature it has reached.
    static func tempGradient(_ lo: Double, _ hi: Double, opacity: (Double) -> Double = { _ in 1 }) -> LinearGradient {
        let g = (0...12).map { i -> Gradient.Stop in let k = Double(i) / 12, t = lo + (hi - lo) * k; return .init(color: temp(t).opacity(opacity(k)), location: k) }
        return LinearGradient(stops: g, startPoint: .bottom, endPoint: .top)
    }
}

struct HeatLevel {
    let word: String, icon: String
    init(_ t: Double) {
        switch t {
        case ..<70: (word, icon) = (L("正常", "Normal"), "thermometer.low")
        case ..<85: (word, icon) = (L("偏热", "Warm"), "thermometer.medium")
        case ..<95: (word, icon) = (L("很热", "Hot"), "thermometer.high")
        default: (word, icon) = (L("过热", "Overheating"), "exclamationmark.triangle.fill")
        }
    }
}

extension Font {
    /// All figures use rounded, monospaced digits so readings do not shift as they change.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .rounded).monospacedDigit() }
}

enum Look: String, CaseIterable, Identifiable {
    case dark = "深色", light = "浅色", system = "跟随系统"
    var id: String { rawValue }   // Raw values are saved in settings and must not change
    var title: String { L(rawValue, [.dark: "Dark", .light: "Light", .system: "Match System"][self]!) }
    var appearance: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .dark ? .darkAqua : .aqua) }
}
