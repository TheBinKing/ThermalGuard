import ServiceManagement
import SwiftUI

// MARK: 发热程序

struct AppsPage: View {
    @ObservedObject var m: Monitor
    enum Sort: String, CaseIterable { case cpu = "当前占用", watts = "当前耗电", total = "累计用时" }
    @State private var sort: Sort = .cpu
    @State private var showSystem = true

    var body: some View {
        let shown = m.apps.filter { showSystem || !$0.system }.filter { $0.cpu >= 0.5 || $0.cpuSeconds > 600 || m.policies[$0.id] != nil }
            .sorted { a, b in
                switch sort {
                case .cpu: return a.cpu > b.cpu
                case .watts: return (a.watts ?? -1) > (b.watts ?? -1)
                case .total: return a.cpuSeconds > b.cpuSeconds
                }
            }.prefix(40)
        let missing = m.policies.keys.filter { k in !m.apps.contains { $0.id == k } }.sorted()
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Picker("排序", selection: $sort) { ForEach(Sort.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).fixedSize()
                Toggle("显示系统程序", isOn: $showSystem).toggleStyle(.checkbox)
                Spacer()
                Text(total).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 12) {
                Text("程序").frame(maxWidth: .infinity, alignment: .leading)
                Text("CPU 占用").frame(width: 190, alignment: .leading); Text("耗电").frame(width: 60, alignment: .trailing)
                Text("累计用时").frame(width: 80, alignment: .trailing); Text("处理方式").frame(width: 130, alignment: .leading)
            }.font(.caption).foregroundStyle(.secondary).padding(.bottom, -6)
            Divider().padding(.bottom, -12)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(shown)) { row($0, max(100, shown.map(\.cpu).max() ?? 100)); Divider() }
                    ForEach(missing, id: \.self) { k in
                        HStack(spacing: 12) {
                            AppIcon(path: k, size: 24); Text(Processes.displayName(k)); Text("没在运行").foregroundStyle(.secondary); Spacer()
                            menu(k)
                        }.padding(.vertical, 7); Divider()
                    }
                }
            }
            Note("降速是让程序主要跑在省电的能效核上，会变慢，但不会关掉它。“过热时降速”只在超过过热线时生效，凉下来自动恢复。退出散热管家后全部恢复。耗电只算你名下程序的 CPU 部分，系统程序读不到。")
        }.padding(20)
    }
    private var total: String {
        let w = m.apps.compactMap(\.watts).reduce(0, +)
        return "你的程序合计 \(String(format: "%.1f", w)) W，整机 \(Int((m.watts ?? 0).rounded())) W"
    }
    private func row(_ a: AppLoad, _ top: Double) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                AppIcon(path: a.id, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) { Text(a.name).lineLimit(1).truncationMode(.middle); if m.isSlowed(a.id) { Image(systemName: "tortoise.fill").font(.caption).foregroundStyle(.secondary).help("已降速") } }
                    if a.pids.count > 1 { Note("\(a.pids.count) 个进程") }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).help(a.id)
            HStack(spacing: 8) {
                Capsule().fill(Ink.faint).frame(width: 130, height: 6).overlay(alignment: .leading) { Capsule().fill(Ink.heat).frame(width: max(2, 130 * min(1, a.cpu / top)), height: 6) }
                Text("\(Int(a.cpu.rounded()))%")
            }.frame(width: 190, alignment: .leading)
            Text(a.watts.map { $0 < 0.05 ? "<0.1 W" : String(format: "%.1f W", $0) } ?? "--").frame(width: 60, alignment: .trailing)
            Text(duration(a.cpuSeconds)).frame(width: 80, alignment: .trailing)
            if a.system { Text("系统程序").foregroundStyle(.secondary).frame(width: 130, alignment: .leading) } else { menu(a.id) }
        }.monospacedDigit().padding(.vertical, 7)
    }
    private func menu(_ id: String) -> some View {
        Picker("处理方式", selection: Binding(get: { m.policy(id) }, set: { m.setPolicy(id, $0) })) { ForEach(Policy.allCases) { Text($0.title).tag($0) } }
            .labelsHidden().frame(width: 130)
    }
}

// MARK: 历史

struct HistoryPage: View {
    @ObservedObject var m: Monitor
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HistoryCharts(m: m, span: .day).frame(height: 270)
            HeatMap(data: m.history.hourly(), now: m.now, hot: m.hotLine)
            Divider()
            eventList
        }.padding(20)
    }
    private var eventList: some View {
        let recent = m.events.filter { m.now.timeIntervalSince($0.start) < 7 * 86400 }
        let secs = recent.reduce(0.0) { $0 + ($1.end ?? m.now).timeIntervalSince($1.start) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("过热记录").font(.headline)
                Text(recent.isEmpty ? "近 7 天没有超过 \(Int(m.hotLine))°C" : "近 7 天 \(recent.count) 次，共 \(duration(secs))").font(.callout).foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                HStack(spacing: 12) {
                    Text("时间").frame(width: 130, alignment: .leading); Text("持续").frame(width: 70, alignment: .trailing); Text("最高").frame(width: 60, alignment: .trailing)
                    Text("风扇（开始 → 最高）").frame(width: 150, alignment: .trailing); Text("功耗").frame(width: 60, alignment: .trailing); Text("当时最耗 CPU 的程序").padding(.leading, 12); Spacer()
                }.font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(recent.reversed()) { e in
                            HStack(spacing: 12) {
                                Text(e.start.formatted(.dateTime.month().day().hour().minute())).frame(width: 130, alignment: .leading)
                                Text(e.end.map { duration($0.timeIntervalSince(e.start)) } ?? "进行中").frame(width: 70, alignment: .trailing)
                                Text("\(Int(e.peak.rounded()))°C").fontWeight(.semibold).frame(width: 60, alignment: .trailing)
                                Text("\(Int(e.startRPM)) → \(Int(e.maxRPM))").frame(width: 150, alignment: .trailing)
                                Text("\(Int(e.maxWatts)) W").frame(width: 60, alignment: .trailing)
                                Text(e.culprits.isEmpty ? "--" : e.culprits.joined(separator: "、")).lineLimit(1).padding(.leading, 12); Spacer(minLength: 0)
                            }.font(.callout).monospacedDigit()
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// 7 天 × 24 小时，每格是那一小时的最高温度。
struct HeatMap: View {
    let data: [Date: Double], now: Date, hot: Double
    @State private var tip: String?
    var body: some View {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("每小时最高温度").font(.headline)
                Text(tip ?? "空格是没有记录").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                HStack(spacing: 3) {
                    Text("50°"); ForEach([50.0, 62, 74, 86, 94], id: \.self) { RoundedRectangle(cornerRadius: 2).fill(Ink.level($0, hot: hot)).frame(width: 14, height: 10) }; Text("\(Int(hot))°")
                    RoundedRectangle(cornerRadius: 2).fill(Ink.critical).frame(width: 14, height: 10).padding(.leading, 8); Text("过热")
                }.font(.caption).foregroundStyle(.secondary)
            }
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                ForEach(days, id: \.self) { d in
                    GridRow {
                        Text(d == today ? "今天" : d.formatted(.dateTime.month(.defaultDigits).day())).font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.trailing).frame(width: 52, alignment: .trailing)
                        ForEach(0..<24, id: \.self) { h in
                            let at = cal.date(byAdding: .hour, value: h, to: d) ?? d, v = data[at]
                            RoundedRectangle(cornerRadius: 3).fill(v.map { Ink.level($0, hot: hot) } ?? Ink.faint).frame(height: 15).frame(maxWidth: .infinity)
                                .onHover { tip = $0 ? "\(d.formatted(.dateTime.month().day())) \(h) 点：" + (v.map { "最高 \(Int($0.rounded()))°C" } ?? "没有记录") : nil }
                        }
                    }
                }
                GridRow {
                    Text("")
                    ForEach(0..<24, id: \.self) { h in Text(h % 3 == 0 ? "\(h)" : "").font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
    }
}

// MARK: 设置

struct SettingsPage: View {
    @ObservedObject var m: Monitor
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var confirmClear = false
    var body: some View {
        Form {
            Section("菜单栏") {
                Picker("显示", selection: Binding(get: { m.style }, set: { m.setStyle($0) })) { ForEach(MenuBarStyle.allCases) { Text($0.rawValue).tag($0) } }
                Toggle("登录时启动", isOn: Binding(get: { login }, set: { v in
                    do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { m.say("设置登录启动失败：\(error.localizedDescription)") }
                    login = SMAppService.mainApp.status == .enabled
                }))
            }
            Section("过热") {
                Picker("过热线", selection: Binding(get: { m.hotLine }, set: { m.setHotLine($0) })) { ForEach([85.0, 90, 95, 100], id: \.self) { Text("\(Int($0))°C").tag($0) } }
                Toggle("过热时发通知", isOn: Binding(get: { m.notify }, set: { m.setNotify($0) }))
                Note("超过过热线会记进历史，并触发“过热时降速”。风扇的强制全速固定在 97°C，不受这里影响。")
            }
            Section("功耗") {
                Toggle("低功耗模式", isOn: Binding(get: { m.lowPower }, set: { m.setLowPower($0) })).disabled(m.daemon == nil)
                Note("和“系统设置 → 电池”里的是同一个开关。电脑会更凉更安静，但跑重活会变慢。")
            }
            Section("风扇控制组件") {
                LabeledContent("状态", value: m.daemon != nil ? (m.outdated ? "需要更新" : "运行中") : m.installed ? "没有响应" : "未安装")
                HStack {
                    Button(m.installed ? "重新安装…" : "安装…") { m.helper("install") }
                    if m.installed { Button("卸载…") { m.helper("uninstall") } }
                }.disabled(m.busy)
                Note("需要输入管理员密码，密码只交给 macOS。首次安装后会直接启用你在“风扇曲线”里选好的曲线。退出散热管家后，风扇仍按选好的模式工作。")
            }
            Section("数据") {
                Button("清空历史…") { confirmClear = true }
                Note("温度历史只存在这台电脑上，保留 7 天。")
            }
            if let s = m.message { Section { Text(s) } }
        }.formStyle(.grouped)
        .confirmationDialog("清空全部温度历史和过热记录？", isPresented: $confirmClear) { Button("清空", role: .destructive) { m.clearHistory() } } message: { Text("清空后无法恢复。") }
    }
}

// MARK: 主窗口

enum Tab: String, CaseIterable { case overview = "总览", curve = "风扇曲线", apps = "发热程序", history = "历史", settings = "设置" }

final class Nav: ObservableObject { @Published var tab: Tab = .overview }

struct MainView: View {
    @ObservedObject var m: Monitor
    @ObservedObject var nav: Nav
    var body: some View {
        Group {
            switch nav.tab {
            case .overview: Overview(m: m)
            case .curve: CurvePage(m: m)
            case .apps: AppsPage(m: m)
            case .history: HistoryPage(m: m)
            case .settings: SettingsPage(m: m)
            }
        }
        .frame(minWidth: 940, maxWidth: .infinity, minHeight: 620, maxHeight: .infinity, alignment: .topLeading)
        .toolbar { ToolbarItem(placement: .principal) { Picker("页面", selection: $nav.tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).labelsHidden() } }
    }
}

// MARK: 菜单栏弹窗

struct PanelView: View {
    @ObservedObject var m: Monitor
    var open: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let t = m.temp {
                    let l = HeatLevel(t)
                    Text("\(Int(t.rounded()))°C").font(.system(size: 34, weight: .semibold)).monospacedDigit()
                    Image(systemName: l.icon).foregroundStyle(l.color); Text(l.word)
                } else { Text(m.message ?? "读取中…").font(.title3) }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(m.meanRPM < 100 ? "风扇停转" : "\(Int(m.meanRPM.rounded())) 转"); Text("\(Int((m.watts ?? 0).rounded())) W").foregroundStyle(.secondary)
                }.font(.callout).monospacedDigit()
            }
            Spark(data: m.history.series(.tenMin, now: m.now), now: m.now).frame(height: 44)
            if let a = m.advice.first { AdviceRow(m: m, a: a) }
            FanControl(m: m)
            TopApps(m: m, count: 4)
            HStack { Button("打开主窗口", action: open); Spacer(); Button("退出") { NSApp.terminate(nil) }.help("退出后，风扇仍按选好的模式工作") }
        }.padding(16).frame(width: 330)
    }
}

/// 弹窗里的十分钟走势，只看形状；精确数值在主窗口。
struct Spark: View {
    let data: [Sample], now: Date
    var body: some View {
        GeometryReader { g in
            Path { p in
                var seg = -1
                for s in data {
                    let q = CGPoint(x: g.size.width * (1 - now.timeIntervalSince(s.time) / 600), y: g.size.height * (1 - (max(40, min(110, s.temp)) - 40) / 70))
                    if s.seg != seg { p.move(to: q); seg = s.seg } else { p.addLine(to: q) }
                }
            }.stroke(Ink.heat, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            Path { $0.move(to: .init(x: 0, y: g.size.height)); $0.addLine(to: .init(x: g.size.width, y: g.size.height)) }.stroke(Ink.grid)
        }.accessibilityLabel("近 10 分钟温度走势")
    }
}
