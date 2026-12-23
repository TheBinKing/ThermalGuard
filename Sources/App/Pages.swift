import ServiceManagement
import SwiftUI

// MARK: Apps

struct AppsPage: View {
    @ObservedObject var m: Monitor
    enum Sort { case cpu, watts, total }
    @State private var sort: Sort = .cpu
    @State private var showSystem = true
    @State private var hover: String?
    private var policyWidth: CGFloat { Lang.english ? 146 : 124 }

    var body: some View {
        let shown = m.apps.filter { showSystem || !$0.system }.filter { $0.cpu >= 0.5 || $0.cpuSeconds > 600 || m.policies[$0.id] != nil }
            .sorted { a, b in
                switch sort {
                case .cpu: return a.cpu > b.cpu
                case .watts: return (a.watts ?? -1) > (b.watts ?? -1)
                case .total: return a.cpuSeconds > b.cpuSeconds
                }
            }.prefix(40)
        let missing = m.policies.keys.filter { k in !m.apps.contains { $0.id == k } }.sorted(), top = max(100, shown.map(\.cpu).max() ?? 100)
        VStack(spacing: 0) {
            PowerBar(m: m).padding(20)
            Hair()
            HStack(spacing: 14) {
                Text(L("程序", "App")).frame(maxWidth: .infinity, alignment: .leading)
                head(L("CPU 占用", "CPU"), .cpu, 190, .leading); head(L("耗电", "Power"), .watts, 64, .trailing); head(L("累计用时", "CPU Time"), .total, 84, .trailing)
                Text(L("处理方式", "Policy")).frame(width: policyWidth, alignment: .leading)
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 20).frame(height: 30)
            Hair()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(shown)) { row($0, top) }
                    // IDs must differ from the rows above, or an app that launches later would keep showing as "not running".
                    ForEach(missing.map { (id: "missing " + $0, key: $0) }, id: \.id) { _, k in
                        HStack(spacing: 14) { AppIcon(path: k, size: 28); Text(Processes.displayName(k)); Text(L("没在运行", "Not running")).foregroundStyle(.secondary); Spacer(); menu(k) }.font(.system(size: 13)).padding(.horizontal, 20).frame(height: 46)
                    }
                }
            }
            Hair()
            HStack(alignment: .firstTextBaseline) {
                Text(L("降速让程序主要跑在省电的能效核上，会变慢，但不会关掉。“过热时降速”凉下来自动恢复；退出散热管家后全部恢复。", "Throttled apps run mainly on the efficiency cores: slower, but never closed. Throttle When Hot ends once the chip cools down. All limits are lifted when you quit ThermalGuard.")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 12)
                Toggle(L("显示系统程序", "Show system processes"), isOn: $showSystem).toggleStyle(.checkbox).font(.system(size: 11))
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
    }
    private func head(_ t: String, _ s: Sort, _ w: CGFloat, _ a: Alignment) -> some View {
        Button { sort = s } label: {
            HStack(spacing: 3) { Text(t); if sort == s { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) } }.foregroundStyle(sort == s ? Color.primary : Color.secondary).frame(width: w, alignment: a).contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("按\(t)排序", "Sort by \(t)"))
    }
    private func row(_ a: AppLoad, _ top: Double) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 11) {
                AppIcon(path: a.id, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) { Text(a.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle); if m.isSlowed(a.id) { Image(systemName: "tortoise.fill").font(.system(size: 10)).foregroundStyle(Ink.good).help(L("已降速", "Throttled")) } }
                    if a.pids.count > 1 { Text(L("\(a.pids.count) 个进程", "\(a.pids.count) processes")).font(.system(size: 10)).foregroundStyle(.secondary) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).help(a.id)
            HStack(spacing: 10) { LoadBar(share: a.cpu / top).frame(width: 130); Text(verbatim: "\(Int(a.cpu.rounded()))%").font(.figure(12)) }.frame(width: 190, alignment: .leading)
            Text(a.watts.map { $0 < 0.05 ? "<0.1 W" : String(format: "%.1f W", $0) } ?? "—").font(.figure(12)).foregroundStyle(a.watts == nil ? .secondary : .primary).frame(width: 64, alignment: .trailing)
            Text(duration(a.cpuSeconds)).font(.figure(12)).frame(width: 84, alignment: .trailing)
            if a.system { Text(L("系统程序", "System process")).font(.system(size: 12)).foregroundStyle(.tertiary).frame(width: policyWidth, alignment: .leading) } else { menu(a.id) }
        }.padding(.horizontal, 20).frame(height: 46).background(hover == a.id ? Ink.well : .clear).onHover { hover = $0 ? a.id : (hover == a.id ? nil : hover) }
        .overlay(alignment: .bottom) { Hair().padding(.leading, 59) }
    }
    private func menu(_ id: String) -> some View {
        let p = m.policy(id)
        return Menu { ForEach(Policy.allCases) { o in Button { m.setPolicy(id, o) } label: { if o == p { Label(o.title, systemImage: "checkmark") } else { Text(o.title) } } } } label: {
            HStack(spacing: 4) { Text(p.title); Spacer(minLength: 0); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary) }
                .font(.system(size: 12, weight: p == .none ? .regular : .semibold)).foregroundStyle(p == .none ? Color.primary : Ink.good)
                .padding(.horizontal, 10).frame(width: policyWidth, height: 24).background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p == .none ? Ink.well : Ink.good.opacity(0.14))).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).accessibilityLabel(L("处理方式：\(p.title)", "Policy: \(p.title)"))
    }
}

/// Where the power goes: the three most demanding apps, other apps, then the display, system and everything else.
struct PowerBar: View {
    @ObservedObject var m: Monitor
    var body: some View {
        let mine = m.apps.filter { ($0.watts ?? 0) > 0 }.sorted { $0.watts! > $1.watts! }
        let sum = mine.reduce(0) { $0 + $1.watts! }, total = max(m.watts ?? 0, sum, 1), top = Array(mine.prefix(3).filter { $0.watts! >= 0.1 })
        let rest = max(0, sum - top.reduce(0) { $0 + $1.watts! })
        let parts: [(name: String, w: Double, color: Color)] = top.enumerated().map { i, a in (a.name, a.watts!, Ink.heat.opacity([1, 0.68, 0.42][i])) }
            + [(L("其他程序", "Other apps"), rest, Color.primary.opacity(0.32)), (L("屏幕、系统和其他部件", "Display, system and other"), max(0, total - sum), Color.primary.opacity(0.13))]
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Heading(L("电都花在哪", "Where the Power Goes"), "bolt.fill"); Spacer()
                Text("\(Int((m.watts ?? 0).rounded()))").font(.figure(24, .semibold)); Text(L("W 整机功耗", "W system power")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                HStack(spacing: 2) { ForEach(parts.indices, id: \.self) { i in Rectangle().fill(parts[i].color).frame(width: max(2, (g.size.width - 2 * CGFloat(parts.count - 1)) * parts[i].w / total)) } }
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }.frame(height: 18)
            HStack(spacing: 18) {
                ForEach(parts.indices, id: \.self) { i in
                    HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(parts[i].color).frame(width: 9, height: 9); Text(parts[i].name).lineLimit(1); Text(String(format: "%.1f W", parts[i].w)).font(.figure(11)).foregroundStyle(.secondary) }
                }
            }.font(.system(size: 11))
        }.help(L("程序耗电只含 CPU 部分，读得到的只有你名下的程序", "App power covers the CPU part only and is available for your own apps"))
    }
}

// MARK: History

struct HistoryPage: View {
    @ObservedObject var m: Monitor
    var body: some View {
        VStack(spacing: 0) {
            HistoryCharts(m: m, span: .day).padding(20).frame(height: 270)
            Hair()
            HeatMap(data: m.history.hourly(), now: m.now).padding(20)
            Hair()
            eventList.padding([.horizontal, .top], 20)
        }
    }
    private var eventList: some View {
        let recent = m.events.filter { m.now.timeIntervalSince($0.start) < 7 * 86400 }
        let secs = recent.reduce(0.0) { $0 + ($1.end ?? m.now).timeIntervalSince($1.start) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Heading(L("过热记录", "Overheating Log"), "exclamationmark.triangle")
                Text(recent.isEmpty ? L("近 7 天没有超过 \(Int(m.hotLine))°C", "Never above \(Int(m.hotLine))°C in the last 7 days") : L("近 7 天 \(recent.count) 次，共 \(duration(secs))", "\(recent.count) in the last 7 days, \(duration(secs)) in total")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(recent.reversed()) { e in
                            HStack(spacing: 14) {
                                Text("\(Int(e.peak.rounded()))°").font(.figure(16, .semibold)).foregroundStyle(Ink.temp(e.peak)).frame(width: 44, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(e.culprits.isEmpty ? L("没查到主要程序", "No main app found") : e.culprits.map(Processes.displayName).joined(separator: L("、", ", "))).font(.system(size: 13)).lineLimit(1)
                                    Text("\(e.start.text(.dateTime.month().day().hour().minute()))　\(e.end.map { L("持续 \(duration($0.timeIntervalSince(e.start)))", "for \(duration($0.timeIntervalSince(e.start)))") } ?? L("进行中", "in progress"))").font(.system(size: 11)).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                HStack(spacing: 5) { Image(systemName: "fan.fill").foregroundStyle(Ink.fan); Text(verbatim: "\(Int(e.startRPM))"); Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(.secondary); Text(verbatim: "\(Int(e.maxRPM)) \(L("转", "RPM"))") }.frame(width: 150, alignment: .leading).help(L("过热开始时的转速和之后的最高转速", "Fan speed when overheating began, and the highest speed after that"))
                                HStack(spacing: 5) { Image(systemName: "bolt.fill").foregroundStyle(.secondary); Text("\(Int(e.maxWatts)) W") }.frame(width: 64, alignment: .leading)
                            }.font(.figure(12)).frame(height: 42).overlay(alignment: .bottom) { Hair() }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// 7 days × 24 hours; each cell is the highest temperature in that hour.
struct HeatMap: View {
    let data: [Date: Double], now: Date
    @State private var tip: String?
    var body: some View {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Heading(L("每小时最高温度", "Hourly Peak Temperature"), "square.grid.3x3.fill")
                Text(tip ?? L("空格是没有记录", "Empty cells have no record")).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                HStack(spacing: 6) {
                    Text("45°"); RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: stride(from: 45.0, through: 100, by: 5).map(Ink.temp), startPoint: .leading, endPoint: .trailing)).frame(width: 110, height: 7); Text("100°")
                }.font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(days, id: \.self) { d in
                    GridRow {
                        Text(d == today ? L("今天", "Today") : d.text(.dateTime.month(.defaultDigits).day())).font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                        ForEach(0..<24, id: \.self) { h in
                            let at = cal.date(byAdding: .hour, value: h, to: d) ?? d, v = data[at]
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(v.map { Ink.temp($0) } ?? Ink.well).frame(height: 15).frame(maxWidth: .infinity)
                                .onHover { tip = $0 ? d.text(.dateTime.month().day()) + L(" \(h) 点：", ", \(h):00: ") + (v.map { L("最高 \(Int($0.rounded()))°C", "peak \(Int($0.rounded()))°C") } ?? L("没有记录", "no record")) : nil }
                        }
                    }
                }
                GridRow {
                    Text("")
                    ForEach(0..<24, id: \.self) { h in Text(h % 3 == 0 ? "\(h)" : "").font(.system(size: 9)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                }
            }
        }
    }
}

// MARK: Settings

private struct Foot: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Note(text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
}

struct SettingsPage: View {
    @ObservedObject var m: Monitor
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var confirmClear = false
    var body: some View {
        Form {
            Section(L("外观", "Appearance")) {
                // The label shows both languages, so it can be found from either one.
                Picker("语言 / Language", selection: Binding(get: { m.lang }, set: { m.setLang($0) })) { ForEach(Lang.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                Picker(L("主题", "Theme"), selection: Binding(get: { m.look }, set: { m.setLook($0) })) { ForEach(Look.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                Picker(L("菜单栏显示", "Menu bar shows"), selection: Binding(get: { m.style }, set: { m.setStyle($0) })) { ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) } }
                Toggle(L("登录时启动", "Open at login"), isOn: Binding(get: { login }, set: { v in
                    do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { m.say(L("设置登录启动失败：", "Could not change the login setting: ") + error.localizedDescription) }
                    login = SMAppService.mainApp.status == .enabled
                }))
            }
            Section {
                Picker(L("过热线", "Overheating threshold"), selection: Binding(get: { m.hotLine }, set: { m.setHotLine($0) })) { ForEach([85.0, 90, 95, 100], id: \.self) { Text("\(Int($0))°C").tag($0) } }
                Toggle(L("过热时发通知", "Notify when overheating"), isOn: Binding(get: { m.notify }, set: { m.setNotify($0) }))
            } header: { Text(L("过热", "Overheating")) } footer: { Foot(L("超过过热线会记进历史，并触发“过热时降速”。风扇的强制全速固定在 97°C，不受这里影响。", "Going above the threshold adds an entry to the overheating log and activates Throttle When Hot. Forced full speed is fixed at 97°C and is not affected.")) }
            Section {
                Toggle(L("低功耗模式", "Low Power Mode"), isOn: Binding(get: { m.lowPower }, set: { m.setLowPower($0) })).disabled(m.daemon == nil)
            } header: { Text(L("功耗", "Power")) } footer: { Foot(L("和“系统设置 → 电池”里的是同一个开关。电脑会更凉更安静，但跑重活会变慢。", "The same switch as in System Settings → Battery. Your Mac runs cooler and quieter, but heavy work takes longer.")) }
            Section {
                LabeledContent(L("状态", "Status")) {
                    HStack(spacing: 6) {
                        Circle().fill(m.controlState.color).frame(width: 8, height: 8); Text(m.controlState.text)
                        if m.installed { Button(L("卸载…", "Uninstall…")) { m.helper("uninstall") }.padding(.leading, 8) }
                        Button(m.installed ? L("重新安装…", "Reinstall…") : L("安装…", "Install…")) { m.helper("install") }.padding(.leading, m.installed ? 0 : 8)
                    }.disabled(m.busy)
                }
            } header: { Text(L("风扇控制组件", "Fan Control Component")) } footer: { Foot(L("需要输入管理员密码，密码只交给 macOS。首次安装后会直接启用你在“风扇曲线”里选好的曲线。退出散热管家后，风扇仍按选好的模式工作。", "Requires an administrator password, which goes only to macOS. After the first installation, the curve selected on the Fan Curve page starts right away. The fans keep following the selected mode after you quit ThermalGuard.")) }
            Section {
                LabeledContent(L("温度历史", "Temperature history")) { Button(L("清空…", "Clear…")) { confirmClear = true } }
            } header: { Text(L("数据", "Data")) } footer: { Foot(L("只存在这台电脑上，保留 7 天。", "Stored only on this Mac and kept for 7 days.")) }
            if let s = m.message { Section { Text(s) } }
        }.formStyle(.grouped).scrollContentBackground(.hidden).frame(maxWidth: 680).frame(maxWidth: .infinity)
        .confirmationDialog(L("清空全部温度历史和过热记录？", "Clear all temperature history and the overheating log?"), isPresented: $confirmClear) { Button(L("清空", "Clear"), role: .destructive) { m.clearHistory() }; Button(L("取消", "Cancel"), role: .cancel) {} } message: { Text(L("清空后无法恢复。", "This cannot be undone.")) }
    }
}

extension Monitor {
    var controlState: (text: String, color: Color) {
        if let d = daemon {
            if outdated { return (L("需要更新", "Update needed"), Ink.warning) }
            if d.conflict || d.error != nil { return (L("控制受阻", "Blocked"), Ink.critical) }
            return d.taking == true ? (L("正在接管", "Taking over"), Ink.warning) : (L("运行中", "Running"), Ink.good)
        }
        return installed ? (L("没有响应", "Not responding"), Ink.critical) : (L("未安装", "Not installed"), .secondary)
    }
    /// The line at the bottom of the sidebar: who is controlling the fans right now.
    var whoControls: String {
        guard let d = daemon else { return otherControls ? (iFanRunning ? L("iFan 在控制风扇", "iFan controls the fans") : L("别的程序在控制风扇", "Another app controls the fans")) : L("系统在控制风扇", "macOS controls the fans") }
        if d.config.mode != .auto, d.error != nil { return L("没接管成功，系统在控制风扇", "Takeover failed") }
        if d.taking == true { return L("正在接管风扇，约需几秒", "Taking over the fans…") }
        switch d.config.mode {
        case .auto: return L("系统在控制风扇", "macOS controls the fans")
        case .full: return L("锁定全速", "Locked at full speed")
        case .curve: return d.resting ? L("够凉，风扇交给系统", "Cool, left to macOS") : L("按“\(presetName(d.config.preset))”曲线控制", "\(presetName(d.config.preset)) curve in use")
        }
    }
}
