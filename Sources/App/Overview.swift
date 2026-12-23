import SwiftUI

struct Overview: View {
    @ObservedObject var m: Monitor
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 24) { MachineView(m: m).frame(height: 236); readings }
                HistoryCharts(m: m)
            }.padding(20)
            Divider()
            VStack(alignment: .leading, spacing: 18) {
                if !m.advice.isEmpty { VStack(alignment: .leading, spacing: 10) { ForEach(m.advice.prefix(3)) { AdviceRow(m: m, a: $0) } } }
                if let s = m.message { Note(s) }
                VStack(alignment: .leading, spacing: 8) { Text("风扇").font(.headline); FanControl(m: m) }
                TopApps(m: m, count: 8)
                Spacer(minLength: 0)
                Toggle("低功耗模式", isOn: Binding(get: { m.lowPower }, set: { m.setLowPower($0) })).toggleStyle(.switch).controlSize(.small).disabled(m.daemon == nil)
                    .help("和“系统设置 → 电池”里的低功耗模式是同一个开关。限制芯片功耗，更凉，但跑得慢")
            }.padding(20).frame(width: 316)
        }
    }

    private var readings: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let t = m.temp {
                let l = HeatLevel(t)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(t.rounded()))°C").font(.system(size: 40, weight: .semibold)).monospacedDigit()
                    HStack(spacing: 5) { Image(systemName: l.icon).foregroundStyle(l.color); Text(l.word) }
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                row("CPU 最热处", m.reading.map { deg($0.cpuHot) })
                row("GPU 最热处", m.reading?.gpuHot.map(deg))
                row("硬盘", m.reading?.ssd.map(deg)); row("电池", m.reading?.battery.map(deg))
                row("整机功耗", m.watts.map { "\(Int($0.rounded())) W" })
                row("风扇", m.fanPct.map { "\(Int(m.meanRPM.rounded())) 转\($0 > 97 ? "，全速" : "")" } ?? "停转")
            }.font(.callout)
        }.fixedSize()
    }
    private func deg(_ v: Double) -> String { "\(Int(v.rounded()))°C" }
    private func row(_ n: String, _ v: String?) -> some View { GridRow { Text(n).foregroundStyle(.secondary); Text(v ?? "--").monospacedDigit() } }
}

struct TopApps: View {
    @ObservedObject var m: Monitor
    let count: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("谁在发热").font(.headline); Spacer(); Text("CPU 占用").font(.caption).foregroundStyle(.secondary) }
            let list = Array(m.apps.prefix(count)), top = max(100, list.first?.cpu ?? 100)
            ForEach(list) { a in
                HStack(spacing: 8) {
                    AppIcon(path: a.id, size: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(a.name).lineLimit(1).truncationMode(.middle)
                            if m.isSlowed(a.id) { Image(systemName: "tortoise.fill").font(.caption2).foregroundStyle(.secondary).help("已降速") }
                            Spacer(minLength: 4)
                            Text("\(Int(a.cpu.rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                        }.font(.callout)
                        GeometryReader { g in
                            Capsule().fill(Ink.faint)
                            Capsule().fill(Ink.heat).frame(width: max(2, g.size.width * min(1, a.cpu / top)))
                        }.frame(height: 4)
                    }
                }.contextMenu {
                    if !a.system { ForEach(Policy.allCases) { p in Button(p.title) { m.setPolicy(a.id, p) } } }
                }
            }
        }
    }
}
