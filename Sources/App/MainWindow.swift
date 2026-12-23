import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case overview = "总览", apps = "发热程序", history = "历史", curve = "风扇曲线", settings = "设置"
    var id: String { rawValue }
    var title: String { L(rawValue, [.overview: "Overview", .apps: "Apps", .history: "History", .curve: "Fan Curve", .settings: "Settings"][self]!) }
    var icon: String { [.overview: "gauge.with.dots.needle.50percent", .apps: "flame", .history: "clock.arrow.circlepath", .curve: "point.topleft.down.to.point.bottomright.curvepath", .settings: "gearshape"][self]! }
}

private struct SideRow: View {
    let tab: Tab, value: String?, valueColor: Color, on: Bool
    let pick: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Image(systemName: tab.icon).font(.system(size: 14)).foregroundStyle(Ink.fan).frame(width: 20)
                Text(tab.title).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 4)
                if let value { Text(verbatim: value).font(.figure(11)).foregroundStyle(valueColor).lineLimit(1).minimumScaleFactor(0.75) }
            }.padding(.horizontal, 8).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.primary.opacity(0.12) : hover ? Color.primary.opacity(0.05) : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, 10).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

final class Nav: ObservableObject { @Published var tab: Tab = .overview }

struct MainView: View {
    @ObservedObject var m: Monitor
    @ObservedObject var nav: Nav
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 2) {
                caption(L("监控", "Monitor"))
                item(.overview, m.temp.map { "\(Int($0.rounded()))°" }, m.hot ? Ink.critical : .secondary)
                item(.apps, m.apps.first.map { "\(Int($0.cpu.rounded()))%" })
                item(.history, week > 0 ? L("\(week) 次过热", "\(week) event\(week == 1 ? "" : "s")") : nil)
                caption(L("控制", "Control")).padding(.top, 12)
                item(.curve, m.daemon == nil ? L("未启用", "Off") : m.config.mode == .curve ? presetName(m.config.preset) : m.config.mode == .full ? L("全速", "Full Speed") : L("自动", "System"))
                item(.settings, nil)
                Spacer(minLength: 0)
                status
            }.padding(.top, 6).id(m.lang)   // Rebuild on a language change, so no text is left in the old language
            .navigationSplitViewColumnWidth(min: Lang.english ? 200 : 176, ideal: Lang.english ? 206 : 190, max: 230)
        } detail: {
            page.id(m.lang).frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .background(LinearGradient(colors: [Ink.stageTop, Ink.stageBottom], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
                .navigationTitle(nav.tab.title)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        ModeSegments(m: m)
                        if m.config.mode == .curve, m.daemon != nil {
                            Menu(presetName(m.config.preset)) { ForEach(Preset.all) { p in Button(p.title) { m.setPreset(p.id) } }; Button(L("自定义", "Custom")) { m.setPreset(Preset.customID) } }.fixedSize().help(L("换一条温控曲线", "Choose another curve"))
                        }
                    }
                }
        }
        .frame(minWidth: 1020, minHeight: 700)
    }
    private var week: Int { m.events.filter { m.now.timeIntervalSince($0.start) < 7 * 86400 }.count }
    private func caption(_ t: String) -> some View { Text(t).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 18).padding(.bottom, 3) }
    private func item(_ t: Tab, _ value: String?, _ color: Color = .secondary) -> some View { SideRow(tab: t, value: value, valueColor: color, on: nav.tab == t) { nav.tab = t } }
    @ViewBuilder private var page: some View {
        switch nav.tab {
        case .overview: Overview(m: m)
        case .curve: CurvePage(m: m)
        case .apps: AppsPage(m: m)
        case .history: HistoryPage(m: m)
        case .settings: SettingsPage(m: m)
        }
    }
    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            Hair()
            HStack(spacing: 8) {
                Circle().fill(m.controlState.color).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.whoControls).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text(L("控制组件\(m.controlState.text)", "Fan control: \(m.controlState.text)")).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 14).padding(.bottom, 12)
        }
    }
}

// MARK: Menu bar panel

struct PanelView: View {
    @ObservedObject var m: Monitor
    var open: () -> Void = {}
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                let t = m.temp ?? 30, top = m.limits.first?.max ?? 5777
                Ring(value: (t - 30) / 80, color: Ink.temp(t), figure: m.temp.map { "\(Int($0.rounded()))°" } ?? "--", unit: HeatLevel(t).word, name: L("芯片", "Chip"))
                Ring(value: m.meanRPM / top, color: Ink.fan, figure: m.meanRPM < 100 ? L("停", "Off") : "\(Int((m.meanRPM / top * 100).rounded()))%", unit: m.meanRPM < 100 ? L("停转", "Stopped") : "\(Int(m.meanRPM.rounded())) \(L("转", "RPM"))", name: L("风扇", "Fans"))
                Ring(value: (m.watts ?? 0) / 120, color: Color.primary.opacity(0.55), figure: m.watts.map { "\(Int($0.rounded()))" } ?? "--", unit: "W", name: L("整机功耗", "System Power"))
            }.padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 12)
            Bars(data: m.history.series(.tenMin, now: m.now).map(\.temp), range: 38...108, width: 3, gap: 1.6, color: Ink.temp).frame(height: 36).padding(.horizontal, 16)
            HStack { Text(L("近 10 分钟", "Last 10 minutes")); Spacer(); Text(L("现在", "Now")) }.font(.system(size: 9)).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.top, 3).padding(.bottom, 12)
            Hair()
            VStack(alignment: .leading, spacing: 8) {
                ModeSegments(m: m, fill: true)
                if m.config.mode == .curve, m.daemon != nil {
                    Segments(items: Preset.all.map(\.id) + [Preset.customID], title: presetName, selection: m.config.preset, fill: true) { m.setPreset($0) }
                }
                if let a = m.advice.first {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: "lightbulb.max.fill").foregroundStyle(Ink.warning)
                        Text(a.text).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 4)
                        if let b = a.button { Button(b) { m.perform(a.action) }.controlSize(.small).disabled(m.busy) }
                    }.font(.system(size: 11)).padding(.top, 2)
                } else { Note(m.whoControls) }
            }.padding(14)
            Hair()
            TopApps(m: m, count: 4).padding(14).fixedSize(horizontal: false, vertical: true)
            Hair()
            HStack {
                Button { open() } label: { Label(L("打开主窗口", "Open Main Window"), systemImage: "macwindow") }
                Spacer()
                Button { NSApp.terminate(nil) } label: { Label(L("退出", "Quit"), systemImage: "power") }.help(L("退出后，风扇仍按选好的模式工作", "The fans keep following the selected mode after you quit"))
            }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 11)
        }.frame(width: 320)
    }
}
