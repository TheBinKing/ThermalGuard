import Charts
import ServiceManagement
import SwiftUI

private func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
    func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark) : c(light) })
}
private let lineColor = adaptive(0x257DE0, 0x338CED)
private let gridColor = Color.primary.opacity(0.12)

struct HeatLevel {
    let word: String, icon: String, color: Color
    init(_ t: Double) {
        switch t {
        case ..<70: (word, icon, color) = ("正常", "checkmark.circle.fill", adaptive(0x0AAC23, 0x0AAC23))
        case ..<85: (word, icon, color) = ("偏热", "thermometer.medium", adaptive(0xFBB315, 0xFBB315))
        case ..<95: (word, icon, color) = ("很热", "thermometer.high", adaptive(0xF18A59, 0xF18A59))
        default: (word, icon, color) = ("过热", "exclamationmark.triangle.fill", adaptive(0xDC3C3D, 0xDC3C3D))
        }
    }
}

struct PanelView: View {
    @ObservedObject var m: Monitor
    @State private var loginItem = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            TempChart(history: m.history)
            Divider()
            fanControl
            Divider()
            heatSources
            Divider()
            footer
        }
        .padding(16).frame(width: 360)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            if let t = m.temp {
                Text("\(Int(t.rounded()))°C").font(.system(size: 34, weight: .semibold))
                let l = HeatLevel(t)
                Image(systemName: l.icon).foregroundStyle(l.color)
                Text(l.word)
            } else { Text("读取中…").font(.title2) }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(rpmText).monospacedDigit()
                if let w = m.watts { Text("整机 \(Int(w.rounded())) W").foregroundStyle(.secondary).monospacedDigit() }
            }.font(.callout)
        }
    }
    private var rpmText: String {
        if m.rpm.isEmpty { return "没有风扇" }
        if m.rpm.allSatisfy({ $0 < 100 }) { return "风扇停转" }
        return "风扇 " + m.rpm.map { String(Int($0.rounded())) }.joined(separator: " / ") + " 转"
    }

    @ViewBuilder private var fanControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("风扇").font(.headline)
            if let d = m.daemon {
                Picker("", selection: Binding(get: { d.config.mode }, set: { v in m.setFan { $0.mode = v } })) {
                    Text("系统自动").tag(FanMode.auto); Text("温控曲线").tag(FanMode.curve); Text("全速").tag(FanMode.full)
                }.pickerStyle(.segmented).labelsHidden()
                if d.config.mode == .curve {
                    Picker("", selection: Binding(get: { d.config.preset }, set: { id in
                        if let p = Preset.all.first(where: { $0.id == id }) { m.setFan { $0.preset = p.id; $0.curve = p.curve } }
                    })) { ForEach(Preset.all) { Text($0.name).tag($0.id) } }.pickerStyle(.segmented).labelsHidden()
                    if let p = Preset.all.first(where: { $0.id == d.config.preset }) { note(p.note) }
                }
                if d.emergency { warn("芯片过热，已强制全速，降到 88°C 以下恢复") }
                if let e = d.error { warn(e) }
                if d.conflict { warn("有别的程序正在改风扇转速\(m.iFanRunning ? "，多半是 iFan，请退出它" : "")") }
                else if m.iFanRunning && d.config.mode != .auto { warn("iFan 也开着，两边会抢风扇，建议退出 iFan") }
            } else if m.installed && !m.busy {
                note("控制组件已安装，正在等它响应…如果一直这样，可以重新安装。")
                Button("重新安装") { m.helper("install") }
            } else {
                note("现在只能看，不能调。装上控制组件后才能改转速，需要输入一次管理员密码。")
                Button(m.busy ? "正在安装…" : "安装风扇控制组件") { m.helper("install") }.disabled(m.busy)
            }
            if let s = m.message { warn(s) }
        }
    }

    private var heatSources: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text("谁在发热").font(.headline); Spacer(); Text("占用 / 累计").font(.caption).foregroundStyle(.secondary) }
            ForEach(m.sources) { s in
                HStack(spacing: 8) {
                    Text(s.name).lineLimit(1).truncationMode(.middle).help(s.path)
                    Spacer(minLength: 4)
                    Text("\(Int(s.cpu.rounded()))% / \(hours(s.cpuSeconds))").monospacedDigit().foregroundStyle(.secondary)
                    if s.mine {
                        let on = m.throttled.contains(s.path)
                        Button(on ? "恢复" : "降速") { m.setThrottle(s.path, !on) }.controlSize(.small).frame(width: 48)
                            .help(on ? "恢复正常速度" : "放到能效核上慢慢跑，程序不会退出")
                    } else { Text("系统").font(.caption).foregroundStyle(.secondary).frame(width: 48) }
                }.font(.callout)
            }
            ForEach(m.throttled.subtracting(m.sources.map(\.path)).sorted(), id: \.self) { p in
                HStack {
                    Text((p as NSString).lastPathComponent).lineLimit(1).help(p)
                    Spacer()
                    Text("没在运行").foregroundStyle(.secondary)
                    Button("恢复") { m.setThrottle(p, false) }.controlSize(.small).frame(width: 48)
                }.font(.callout)
            }
            note("降速只让程序跑慢点，不会关掉它。散热管家开着时一直有效，点恢复取消。")
        }
    }
    private func hours(_ s: Double) -> String { s >= 3600 ? String(format: "%.1f 小时", s / 3600) : "\(Int(s / 60)) 分钟" }

    private var footer: some View {
        HStack {
            Toggle("登录时启动", isOn: Binding(get: { loginItem }, set: { v in
                do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                catch { m.message = "设置登录启动失败：\(error.localizedDescription)" }
                loginItem = SMAppService.mainApp.status == .enabled
            })).toggleStyle(.checkbox)
            Spacer()
            if m.daemon != nil { Button("卸载组件") { m.helper("uninstall") }.disabled(m.busy) }
            Button("退出") { NSApp.terminate(nil) }.help("退出后，已选的风扇模式仍在后台生效")
        }.font(.callout)
    }
    private func note(_ s: String) -> some View { Text(s).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    private func warn(_ s: String) -> some View {
        Label(s, systemImage: "exclamationmark.triangle.fill").font(.caption).fixedSize(horizontal: false, vertical: true)
    }
}

struct TempChart: View {
    let history: [HistoryPoint]
    @State private var hover: HistoryPoint?

    var body: some View {
        let temps = history.map(\.temp)
        let lo = min(40, ((temps.min() ?? 40) / 10).rounded(.down) * 10), hi = max(100, (temps.max() ?? 100) + 2)
        let end = history.last?.id ?? Date()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近 10 分钟的芯片热点温度").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let h = hover { Text("\(h.id.formatted(date: .omitted, time: .standard))  \(Int(h.temp.rounded()))°C").font(.caption).monospacedDigit() }
            }
            Chart {
                ForEach(history) { LineMark(x: .value("时间", $0.id), y: .value("温度", $0.temp)) }
                    .foregroundStyle(lineColor).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let h = hover {
                    RuleMark(x: .value("时间", h.id)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("时间", h.id), y: .value("温度", h.temp)).foregroundStyle(lineColor).symbolSize(64)
                }
            }
            .chartXScale(domain: end.addingTimeInterval(-600)...end)
            .chartYScale(domain: lo...hi)
            .chartXAxis {
                AxisMarks(values: [end.addingTimeInterval(-600), end.addingTimeInterval(-300), end]) { v in
                    AxisValueLabel(anchor: v.index == 0 ? .topLeading : v.index == 2 ? .topTrailing : .top) {
                        Text(["10 分钟前", "5 分钟前", "现在"][min(v.index, 2)])
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: [40, 60, 80, 100]) { v in
                    AxisGridLine().foregroundStyle(gridColor)
                    AxisValueLabel { if let n = v.as(Int.self) { Text("\(n)°") } }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                        guard case .active(let p) = phase, let f = proxy.plotFrame, let d: Date = proxy.value(atX: p.x - g[f].origin.x) else { hover = nil; return }
                        hover = history.min { abs($0.id.timeIntervalSince(d)) < abs($1.id.timeIntervalSince(d)) }
                    }
                }
            }
            .frame(height: 110)
            .accessibilityLabel("最近 10 分钟的芯片热点温度")
        }
    }
}
