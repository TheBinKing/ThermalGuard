import Foundation

/// Interface language. The raw values are stored in the user's settings.
enum Lang: String, CaseIterable, Identifiable {
    case system, zh, en
    var id: String { rawValue }
    /// Languages are always listed under their own names, so a wrong choice is easy to undo.
    var title: String { [.system: L("跟随系统", "Match System"), .zh: "简体中文", .en: "English"][self]! }

    private(set) static var english = false
    private(set) static var locale = Locale.current

    func apply() {
        let en = self == .system ? !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh") : self == .en
        Self.english = en
        // Keep the region and 12/24-hour preference; change only the language of dates.
        if (Locale.current.language.languageCode?.identifier == "zh") != en { Self.locale = .current } else {
            var c = Locale.Components(locale: .current); c.languageComponents = .init(identifier: en ? "en" : "zh-Hans"); c.hourCycle = Locale.current.hourCycle; Self.locale = Locale(components: c)
        }
    }
}

/// Text for the current interface language. Both versions sit side by side, so neither can be forgotten.
func L(_ zh: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String { Lang.english ? en() : zh() }

extension Date {
    func text(_ f: Date.FormatStyle) -> String { formatted(f.locale(Lang.locale)) }
}

/// The fan control component reports errors in Chinese. Translating them here means it does not need to be reinstalled.
func componentError(_ s: String) -> String {
    guard Lang.english else { return s }
    let whole = ["无法写入状态目录": "The fan control component cannot write to its settings folder.", "交还风扇失败，会继续重试": "Could not return the fans to macOS. ThermalGuard will keep trying.",
                 "切换低功耗模式失败": "Could not change Low Power Mode.", "未知命令": "The fan control component does not support this action. Please reinstall it.",
                 "曲线要有 2 到 8 个点": "A curve needs 2 to 8 points.", "曲线点超出范围": "A curve point is out of range.", "温度必须递增，转速不能随温度下降": "Temperatures must increase, and fan speed cannot drop as temperature rises.",
                 "最迟 95°C 必须全速": "The curve must reach full speed by 95°C.", "预设名过长": "The preset name is too long."]
    if let t = whole[s] { return t }
    let number = s.split { !$0.isNumber }.first.map(String.init) ?? "", why: String
    if s.hasPrefix("等了 ") { why = "macOS did not release the fans within \(number) seconds" }
    else if s.hasPrefix("系统不肯让出风扇") { why = "macOS would not release the fans" }
    else if s.hasPrefix("写第 ") { why = "Setting the speed of fan \(number) was rejected" }
    else { return "The fan control component reported a problem: \(s)" }
    return "\(why), so macOS is controlling them for now. ThermalGuard will try again in a minute."
}

extension Preset {
    var title: String { L(name, ["quiet": "Quiet", "balanced": "Balanced", "cool": "Cool"][id] ?? name) }
    var summary: String { L(note, ["quiet": "Nearly silent below 80°C", "balanced": "Starts early. Best for daily work", "cool": "For heavy work. Clearly audible"][id] ?? note) }
}

extension Span {
    var title: String { L(rawValue, [.tenMin: "10 min", .hour: "1 h", .day: "24 h", .week: "7 days"][self]!) }
}
