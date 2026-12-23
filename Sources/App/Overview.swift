import SwiftUI

struct Overview: View {
    @ObservedObject var m: Monitor
    var body: some View {
        VStack(spacing: 0) {
            AdviceStrip(m: m)
            HStack(spacing: 12) {
                TempGauge(temp: m.temp, hot: m.hotLine).frame(width: 216, height: 216).padding(.leading, 30)
                MachineView(m: m).padding(.vertical, 16).padding(.horizontal, 14)
            }.frame(minHeight: 260, maxHeight: 340)
            Hair()
            metrics.frame(height: 88)
            Hair()
            HStack(spacing: 0) {
                HistoryCharts(m: m).padding(18)
                Hair(vertical: true)
                TopApps(m: m, count: 6).padding(18).frame(width: 288)
            }.frame(minHeight: 270)
        }
    }

    private var metrics: some View {
        let t = m.trail, l = m.limits.first
        return HStack(spacing: 0) {
            Metric(name: L("CPU 最热处", "CPU Hotspot"), value: m.reading.map { "\(Int($0.cpuHot.rounded()))" }, unit: "°C", data: t.map(\.cpu), range: 35...108, color: Ink.temp)
            Hair(vertical: true)
            Metric(name: L("GPU 最热处", "GPU Hotspot"), value: m.reading?.gpuHot.map { "\(Int($0.rounded()))" }, unit: "°C", data: t.map(\.gpu), range: 35...108, color: Ink.temp)
            Hair(vertical: true)
            Metric(name: L("硬盘", "SSD"), value: m.reading?.ssd.map { "\(Int($0.rounded()))" }, unit: "°C", data: t.map(\.ssd), range: 20...80, color: Ink.temp)
            Hair(vertical: true)
            Metric(name: L("整机功耗", "System Power"), value: m.watts.map { "\(Int($0.rounded()))" }, unit: "W", data: t.map(\.watts), range: 0...110, color: { _ in Color.primary.opacity(0.45) })
            Hair(vertical: true)
            Metric(name: L("风扇", "Fans"), value: m.meanRPM < 100 ? L("停转", "Stopped") : "\(Int(m.meanRPM.rounded()))", unit: m.meanRPM < 100 ? "" : L("转/分", "RPM"), data: t.map(\.rpm), range: 0...(l?.max ?? 5777), color: { _ in Ink.fan })
        }
    }
}

struct Metric: View {
    let name: String, value: String?, unit: String, data: [Double], range: ClosedRange<Double>
    let color: (Double) -> Color
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(value ?? "--").font(.figure(19, .semibold))
                Text(unit).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }.lineLimit(1)
            Bars(data: data, range: range, color: color).frame(height: 28)
        }.padding(.horizontal, 16).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

struct TopApps: View {
    @ObservedObject var m: Monitor
    let count: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Heading(L("谁在发热", "Top Heat Sources"), "flame"); Spacer(); Text("CPU").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary) }
            let list = Array(m.apps.prefix(count)), top = max(100, list.first?.cpu ?? 100)
            ForEach(list) { a in
                HStack(spacing: 9) {
                    AppIcon(path: a.id, size: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text(a.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                            if m.isSlowed(a.id) { Image(systemName: "tortoise.fill").font(.system(size: 9)).foregroundStyle(Ink.good).help(L("已降速", "Throttled")) }
                            Spacer(minLength: 4)
                            Text(verbatim: "\(Int(a.cpu.rounded()))%").font(.figure(12)).foregroundStyle(.secondary)
                        }
                        LoadBar(share: a.cpu / top)
                    }
                }.contentShape(Rectangle()).contextMenu {
                    if !a.system { ForEach(Policy.allCases) { p in Button(p.title) { m.setPolicy(a.id, p) } } }
                }.help(a.system ? L("系统程序", "System process") : L("右键可以设置降速", "Right-click to throttle"))
            }
            Spacer(minLength: 0)
        }
    }
}

struct LoadBar: View {
    let share: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Ink.well)
            Capsule().fill(LinearGradient(colors: [Ink.warning, Ink.heat], startPoint: .leading, endPoint: .trailing)).frame(width: max(4, g.size.width * min(1, share)))
        }.frame(height: 4)
    }
}
