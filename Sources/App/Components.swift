import SwiftUI

struct Hair: View {
    var vertical = false
    var body: some View { Rectangle().fill(Ink.hair).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1) }
}

struct Note: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

struct Heading: View {
    let text: String, icon: String
    init(_ t: String, _ i: String) { text = t; icon = i }
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(width: 14)
            Text(text).font(.system(size: 13, weight: .semibold))
        }
    }
}

/// Capsule segmented control with a sliding selection.
struct Segments<T: Hashable>: View {
    let items: [T]
    let title: (T) -> String
    let selection: T
    var tinted = false, fill = false
    let pick: (T) -> Void
    @Namespace private var space
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { v in
                let on = v == selection
                Button { pick(v) } label: {
                    Text(title(v)).font(.system(size: 12, weight: on ? .semibold : .medium)).lineLimit(1)
                        .foregroundStyle(on && tinted && enabled ? Color.white : on ? Color.primary : Color.secondary)
                        .padding(.horizontal, fill ? 4 : 11).frame(height: 23).frame(maxWidth: fill ? .infinity : nil)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(tinted && enabled ? AnyShapeStyle(Ink.fan.gradient) : AnyShapeStyle(Ink.wellStrong))
                                    .matchedGeometryEffect(id: "on", in: space)
                            }
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2.5).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.well))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Ink.hair))
        .opacity(enabled ? 1 : 0.5)
        .animation(.snappy(duration: 0.25), value: selection)
    }
}

/// Dial gauge: a ring of short ticks lit up to the current temperature. The long tick marks the overheating threshold.
struct TempGauge: View {
    let temp: Double?, hot: Double
    private let lo = 30.0, hi = 110.0, count = 61
    var body: some View {
        let t = temp ?? lo
        ZStack {
            Ticks(lit: Int(((t - lo) / (hi - lo) * Double(count - 1)).rounded()), mark: (hot - lo) / (hi - lo), count: count, lo: lo, hi: hi).equatable()
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 1) {
                    Text(temp.map { "\(Int($0.rounded()))" } ?? "--").font(.figure(62, .semibold))
                    Text("°C").font(.figure(18, .medium)).foregroundStyle(.secondary).padding(.top, 12)
                }.offset(x: 9)
                if let temp {
                    let l = HeatLevel(temp)
                    HStack(spacing: 5) { Image(systemName: l.icon).foregroundStyle(Ink.temp(temp)); Text(l.word) }.font(.system(size: 13, weight: .medium))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement().accessibilityLabel(L("芯片温度 \(Int(t)) 度，\(HeatLevel(t).word)", "Chip temperature \(Int(t)) degrees, \(HeatLevel(t).word)"))
    }
    private struct Ticks: View, Equatable {
        let lit: Int, mark: Double, count: Int, lo: Double, hi: Double
        var body: some View {
            Canvas { c, s in
                let r: CGFloat = min(s.width, s.height) / 2
                let hotIndex = Int((mark * Double(count - 1)).rounded())
                for i in 0..<count {
                    let k = Double(i) / Double(count - 1)
                    let long = i == hotIndex
                    let angle = CGFloat((135 + 270 * k) * Double.pi / 180)
                    let outer = r - 2, inner = r - 2 - r * (long ? 0.17 : 0.115)
                    let dx = cos(angle), dy = sin(angle)
                    var p = Path()
                    p.move(to: CGPoint(x: s.width / 2 + dx * outer, y: s.height / 2 + dy * outer))
                    p.addLine(to: CGPoint(x: s.width / 2 + dx * inner, y: s.height / 2 + dy * inner))
                    let off: Color = long ? Ink.critical.opacity(0.75) : Color.primary.opacity(0.13)
                    let color: Color = i <= lit ? Ink.temp(lo + (hi - lo) * k) : off
                    c.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
        }
    }
}

/// Small ring gauge used in the menu bar panel.
struct Ring: View {
    let value: Double, color: Color, figure: String, unit: String, name: String
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 6)
                Circle().trim(from: 0, to: max(0.004, min(1, value))).stroke(color, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: -1) { Text(figure).font(.figure(19, .semibold)); Text(unit).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary) }
            }.frame(width: 72, height: 72)
            Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

/// Thin bar trend, newest on the right.
struct Bars: View {
    let data: [Double], range: ClosedRange<Double>
    var width: CGFloat = 3, gap: CGFloat = 1.5
    let color: (Double) -> Color
    var body: some View {
        Canvas { c, s in
            let n = Int((s.width + gap) / (width + gap)), step = width + gap
            for i in 0..<n {
                let x = s.width - CGFloat(i + 1) * step + gap
                let j = data.count - 1 - i
                let v = j >= 0 ? data[j] : nil
                let k = v.map { max(0.05, min(1, ($0 - range.lowerBound) / (range.upperBound - range.lowerBound))) } ?? 0.05
                let h = max(1.5, s.height * k)
                c.fill(Path(roundedRect: .init(x: x, y: s.height - h, width: width, height: h), cornerRadius: 1), with: .color(v.map { color($0) } ?? Color.primary.opacity(0.08)))
            }
        }.accessibilityHidden(true)
    }
}

struct AdviceStrip: View {
    @ObservedObject var m: Monitor
    @State private var index = 0
    var body: some View {
        let list = m.advice
        if let a = list.isEmpty ? nil : list[min(index, list.count - 1)] {
            HStack(spacing: 10) {
                Image(systemName: "lightbulb.max.fill").foregroundStyle(Ink.warning)
                Text(a.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let b = a.button { Button(b) { m.perform(a.action) }.controlSize(.small).disabled(m.busy) }
                if list.count > 1 {
                    Button { index = (min(index, list.count - 1) + 1) % list.count } label: { HStack(spacing: 3) { Text("\(min(index, list.count - 1) + 1)/\(list.count)").font(.figure(11)); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)) } }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help(L("下一条建议", "Next suggestion"))
                }
            }.font(.system(size: 12)).padding(.horizontal, 20).padding(.vertical, 9).background(Ink.warning.opacity(0.09), ignoresSafeAreaEdges: []).overlay(alignment: .bottom) { Hair() }
        }
    }
}

/// Fan mode and curve picker, shared by the toolbar and the panel.
struct ModeSegments: View {
    @ObservedObject var m: Monitor
    var fill = false
    var body: some View {
        Segments(items: [FanMode.auto, .curve, .full], title: { [.auto: L("系统自动", "System"), .curve: L("温控曲线", "Curve"), .full: L("全速", "Full Speed")][$0]! }, selection: m.config.mode, tinted: true, fill: fill) { m.setMode($0) }
            .disabled(m.daemon == nil).help(m.daemon == nil ? L("装上控制组件后才能切换", "Install fan control to switch modes") : L("风扇模式", "Fan mode"))
    }
}
func presetName(_ id: String) -> String { Preset.all.first { $0.id == id }?.title ?? L("自定义", "Custom") }

struct AppIcon: View {
    let path: String, size: CGFloat
    var body: some View {
        Group {
            if path.contains(".app/") || path.hasSuffix(".app") { Image(nsImage: Processes.icon(path)).resizable().interpolation(.high) } else {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(LinearGradient(colors: [adaptive(0xA9AEB8, 0x5A606B), adaptive(0x868C97, 0x3D424B)], startPoint: .top, endPoint: .bottom))
                    .overlay { Image(systemName: path.hasPrefix("/System") || path.hasPrefix("/usr/libexec") || path.hasPrefix("/usr/sbin") ? "gearshape.fill" : "terminal.fill").font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(.white) }
                    .padding(size * 0.07)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}
