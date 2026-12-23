import Charts
import SwiftUI

/// 上面温度、下面风扇，共用一条时间轴和一根十字线。两张图各有自己的刻度，不叠在一起。
struct HistoryCharts: View {
    @ObservedObject var m: Monitor
    @State var span: Span = .tenMin
    @State private var hover: Date?

    var body: some View {
        let data = m.history.series(span, now: m.now)
        let pick = hover.flatMap { h in data.min { abs($0.time.timeIntervalSince(h)) < abs($1.time.timeIntervalSince(h)) } }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("温度与风扇").font(.headline)
                Spacer()
                Picker("时间范围", selection: $span) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            readout(pick, data)
            temperature(data, pick).frame(minHeight: 110).padding(.bottom, 10)
            fan(data, pick).frame(height: 74)
        }
    }

    private func readout(_ p: Sample?, _ data: [Sample]) -> some View {
        HStack(spacing: 14) {
            if let p {
                Text(p.time.formatted(span == .week ? .dateTime.month().day().hour().minute() : span == .day ? .dateTime.hour().minute() : .dateTime.hour().minute().second())).foregroundStyle(.secondary)
                Text("\(Int(p.temp.rounded()))°C，瞬时最高 \(Int(p.peak.rounded()))°C"); Text("\(Int(p.rpm)) 转"); Text("\(Int(p.watts.rounded())) W")
            } else if let top = data.map(\.peak).max() {
                Text("深线是平滑温度，浅色到瞬时最高。这段时间最高 \(Int(top.rounded()))°C").foregroundStyle(.secondary)
            } else { Text("还没有这段时间的记录").foregroundStyle(.secondary) }
        }.font(.caption).monospacedDigit().frame(height: 14)
    }

    private func temperature(_ data: [Sample], _ pick: Sample?) -> some View {
        let hi = max(105, (data.map(\.peak).max() ?? 0) + 3), lo = min(40, (data.map(\.temp).min() ?? 40) - 2)
        return Chart {
            RectangleMark(yStart: .value("过热线", m.hotLine), yEnd: .value("顶", hi)).foregroundStyle(Ink.critical.opacity(0.08))
            ForEach(data) { AreaMark(x: .value("时间", $0.time), yStart: .value("温度", $0.temp), yEnd: .value("最高", $0.peak), series: .value("段", $0.seg)).foregroundStyle(Ink.heat.opacity(0.22)) }
            ForEach(data) { LineMark(x: .value("时间", $0.time), y: .value("温度", $0.temp), series: .value("段", $0.seg)).foregroundStyle(Ink.heat).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round)) }
            if let p = pick {
                RuleMark(x: .value("时间", p.time)).foregroundStyle(.secondary).lineStyle(.init(lineWidth: 1))
                PointMark(x: .value("时间", p.time), y: .value("温度", p.temp)).foregroundStyle(Ink.heat).symbolSize(60)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxis { AxisMarks(position: .leading, values: [40, 60, 80, 100]) { v in AxisGridLine().foregroundStyle(Ink.grid); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)°").frame(width: 34, alignment: .trailing) } } }
        .modifier(TimeAxis(span: span, now: m.now, labels: false, hover: $hover))
        .accessibilityLabel("芯片温度历史")
    }
    private func fan(_ data: [Sample], _ pick: Sample?) -> some View {
        let top = m.limits.first?.max ?? 5777
        return Chart {
            ForEach(data) { AreaMark(x: .value("时间", $0.time), y: .value("转速", $0.rpm), series: .value("段", $0.seg)).foregroundStyle(Ink.fan.opacity(0.15)) }
            ForEach(data) { LineMark(x: .value("时间", $0.time), y: .value("转速", $0.rpm), series: .value("段", $0.seg)).foregroundStyle(Ink.fan).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round)) }
            if let p = pick {
                RuleMark(x: .value("时间", p.time)).foregroundStyle(.secondary).lineStyle(.init(lineWidth: 1))
                PointMark(x: .value("时间", p.time), y: .value("转速", p.rpm)).foregroundStyle(Ink.fan).symbolSize(60)
            }
        }
        .chartYScale(domain: 0...top * 1.05)
        .chartYAxis { AxisMarks(position: .leading, values: [0, 3000, top]) { v in AxisGridLine().foregroundStyle(Ink.grid); AxisValueLabel { Text(v.index == 0 ? "停" : v.index == 2 ? "最高" : "3000").frame(width: 34, alignment: .trailing) } } }
        .modifier(TimeAxis(span: span, now: m.now, labels: true, hover: $hover))
        .accessibilityLabel("风扇转速历史")
    }
}

private struct TimeAxis: ViewModifier {
    let span: Span, now: Date, labels: Bool
    @Binding var hover: Date?
    func body(content: Content) -> some View {
        let from = now.addingTimeInterval(-span.seconds)
        let n = [.tenMin: 5, .hour: 4, .day: 4, .week: 7][span]!
        let marks = (0...n).map { from.addingTimeInterval(span.seconds * Double($0) / Double(n)) }
        content
            .chartXScale(domain: from...now)
            .chartXAxis {
                AxisMarks(values: marks) { v in
                    if labels { AxisValueLabel(anchor: v.index == 0 ? .topLeading : v.index == n ? .topTrailing : .top) { Text(v.index == n ? "现在" : text(marks[v.index])) } }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                        if case .active(let p) = phase, let f = proxy.plotFrame { hover = proxy.value(atX: p.x - g[f].origin.x) } else { hover = nil }
                    }
                }
            }
    }
    private func text(_ d: Date) -> String {
        switch span {
        case .week: return d.formatted(.dateTime.month(.defaultDigits).day())
        case .day: return d.formatted(.dateTime.hour().minute())
        default: return "\(Int((now.timeIntervalSince(d) / 60).rounded())) 分钟前"
        }
    }
}
