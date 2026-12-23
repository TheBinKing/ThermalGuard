import SwiftUI

func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
    func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark) : c(light) })
}

/// 全程序统一：温度是橙色，风扇是蓝色，过热是红色。
enum Ink {
    static let heat = adaptive(0xF47230, 0xE76624)
    static let fan = adaptive(0x257DE0, 0x338CED)
    static let critical = adaptive(0xDC3C3D, 0xDC3C3D)
    static let good = adaptive(0x0AAC23, 0x0AAC23)
    static let warning = adaptive(0xFBB315, 0xFBB315)
    static let grid = Color.primary.opacity(0.10)
    static let line = Color.primary.opacity(0.22)
    static let faint = Color.primary.opacity(0.05)
    /// 越热越浓的单色色阶；过热线以上换成红色。
    static func level(_ t: Double, hot: Double = 95) -> Color {
        t >= hot ? critical : heat.opacity(max(0.08, min(1, (t - 38) / 52)))
    }
}

struct HeatLevel {
    let word: String, icon: String, color: Color
    init(_ t: Double) {
        switch t {
        case ..<70: (word, icon, color) = ("正常", "checkmark.circle.fill", Ink.good)
        case ..<85: (word, icon, color) = ("偏热", "thermometer.medium", Ink.warning)
        case ..<95: (word, icon, color) = ("很热", "thermometer.high", Ink.heat)
        default: (word, icon, color) = ("过热", "exclamationmark.triangle.fill", Ink.critical)
        }
    }
}

struct Note: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

struct AdviceRow: View {
    @ObservedObject var m: Monitor
    let a: Advice
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "lightbulb.fill").foregroundStyle(Ink.warning)
            Text(a.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let b = a.button { Button(b) { m.perform(a.action) }.controlSize(.small).disabled(m.busy) }
        }.font(.callout)
    }
}

/// 风扇控制，弹窗和主窗口共用。
struct FanControl: View {
    @ObservedObject var m: Monitor
    var body: some View {
        let c = m.config
        VStack(alignment: .leading, spacing: 8) {
            Picker("风扇模式", selection: Binding(get: { c.mode }, set: { m.setMode($0) })) {
                Text("系统自动").tag(FanMode.auto); Text("温控曲线").tag(FanMode.curve); Text("全速").tag(FanMode.full)
            }.pickerStyle(.segmented).labelsHidden()
            if c.mode == .curve {
                Picker("曲线", selection: Binding(get: { c.preset }, set: { m.setPreset($0) })) {
                    ForEach(Preset.all) { Text($0.name).tag($0.id) }
                    Text("自定义").tag(Preset.customID)
                }.pickerStyle(.segmented).labelsHidden()
            }
            Note(status(c))
        }.disabled(m.daemon == nil)
    }
    private func status(_ c: FanConfig) -> String {
        guard let d = m.daemon else { return m.busy ? "正在处理，请在系统弹窗里输入密码…" : "装上控制组件后可用。" }
        switch c.mode {
        case .auto: return "由 macOS 自己决定，一般要热起来才加速。"
        case .full: return "一直最高转速，风声明显。"
        case .curve:
            if d.resting { return "现在够凉，已交给系统，风扇可以停转；热起来会自动接管。" }
            return Preset.all.first { $0.id == c.preset }?.note ?? "按你自己调的曲线走。"
        }
    }
}

struct AppIcon: View {
    let path: String, size: CGFloat
    var body: some View { Image(nsImage: Processes.icon(path)).resizable().frame(width: size, height: size).accessibilityHidden(true) }
}
