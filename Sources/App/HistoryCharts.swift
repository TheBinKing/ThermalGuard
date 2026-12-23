import Charts
import SwiftUI

/// Temperature above and fan speed below, sharing one time axis and one crosshair. Each chart keeps its own scale; they are never overlaid.
struct HistoryCharts: View {
    @ObservedObject var m: Monitor
    @State var span: Span = .tenMin
    var body: some View {
        let step = [.tenMin: 6.0, .hour: 20, .day: 60, .week: 300][span]!
        ChartPair(m: m, span: span, now: m.now, hotLine: m.hotLine, beat: Int(m.now.timeIntervalSince1970 / step), empty: m.history.isEmpty) { span = $0 }.equatable()
    }
}

/// Redraws every 6 seconds (less often for longer spans) to save power. The crosshair still follows the pointer immediately.
private struct ChartPair: View, Equatable {
    let m: Monitor, span: Span, now: Date, hotLine: Double, beat: Int, empty: Bool
    let pickSpan: (Span) -> Void
    @State private var hover: Date?
    nonisolated static func == (a: ChartPair, b: ChartPair) -> Bool { a.span == b.span && a.beat == b.beat && a.hotLine == b.hotLine && a.empty == b.empty }

    var body: some View {
        let data = m.history.series(span, now: now)
        let pick = hover.flatMap { h in data.min { abs($0.time.timeIntervalSince(h)) < abs($1.time.timeIntervalSince(h)) } }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                // In a narrow window the reading under the pointer takes the place of the title.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { Heading(L("温度与风扇", "Temperature & Fans"), "chart.xyaxis.line"); readout(pick, data) }
                    readout(pick, data)
                }
                Spacer(minLength: 0)
                Segments(items: Span.allCases, title: \.title, selection: span, pick: pickSpan).fixedSize()
            }
            temperature(data, pick).frame(minHeight: 90)
            fan(data, pick).frame(height: 58)
        }
    }

    private func readout(_ p: Sample?, _ data: [Sample]) -> some View {
        Group {
            if let p {
                Text("\(p.time.text(span == .week ? .dateTime.month().day().hour().minute() : span == .day ? .dateTime.hour().minute() : .dateTime.hour().minute().second()))　\(Int(p.temp.rounded()))°C\(L("（瞬时 \(Int(p.peak.rounded()))°C）", " (peak \(Int(p.peak.rounded()))°C)"))　\(p.rpm < 100 ? L("停转", "Stopped") : "\(Int(p.rpm)) \(L("转", "RPM"))")　\(Int(p.watts.rounded())) W").foregroundStyle(.primary)
            } else if let top = data.map(\.peak).max() { Text(L("最高 \(Int(top.rounded()))°C", "Peak \(Int(top.rounded()))°C")) } else { Text(L("还没有这段时间的记录", "No records for this period yet")) }
        }.font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func temperature(_ data: [Sample], _ pick: Sample?) -> some View {
        let hi = max(108, (data.map(\.peak).max() ?? 0) + 2), lo = min(40, (data.map(\.temp).min() ?? 40) - 2)
        return Chart {
            ForEach(data) { AreaMark(x: .value(L("时间", "Time"), $0.time), yStart: .value(L("底", "Base"), lo), yEnd: .value(L("温度", "Temperature"), $0.temp), series: .value(L("段", "Segment"), $0.seg)).interpolationMethod(.monotone) }
                .foregroundStyle(Ink.tempGradient(lo, hi) { 0.02 + 0.30 * $0 }).alignsMarkStylesWithPlotArea()
            ForEach(data) { AreaMark(x: .value(L("时间", "Time"), $0.time), yStart: .value(L("温度", "Temperature"), $0.temp), yEnd: .value(L("最高", "Peak"), $0.peak), series: .value(L("段", "Segment"), "peak\($0.seg)")).interpolationMethod(.monotone) }
                .foregroundStyle(Ink.tempGradient(lo, hi) { _ in 0.20 }).alignsMarkStylesWithPlotArea()
            ForEach(data) { LineMark(x: .value(L("时间", "Time"), $0.time), y: .value(L("温度", "Temperature"), $0.temp), series: .value(L("段", "Segment"), $0.seg)).interpolationMethod(.monotone) }
                .foregroundStyle(Ink.tempGradient(lo, hi)).alignsMarkStylesWithPlotArea().lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            RuleMark(y: .value(L("过热线", "Threshold"), hotLine)).foregroundStyle(Ink.critical.opacity(0.55)).lineStyle(.init(lineWidth: 1, dash: [3, 4]))
                .annotation(position: .top, alignment: .leading, spacing: 1) { Text(L("过热线 \(Int(hotLine))°", "Overheating \(Int(hotLine))°")).font(.system(size: 9)).foregroundStyle(Ink.critical).padding(.horizontal, 3).background(Ink.stageTop.opacity(0.85), in: RoundedRectangle(cornerRadius: 3)) }
            if let p = pick {
                RuleMark(x: .value(L("时间", "Time"), p.time)).foregroundStyle(Color.primary.opacity(0.35)).lineStyle(.init(lineWidth: 1))
                PointMark(x: .value(L("时间", "Time"), p.time), y: .value(L("温度", "Temperature"), p.temp)).foregroundStyle(Ink.temp(p.temp)).symbolSize(70)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxis { AxisMarks(position: .leading, values: [40, 60, 80, 100]) { v in AxisGridLine().foregroundStyle(Ink.grid); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)°").font(.system(size: 10)).frame(width: 30, alignment: .trailing) } } }
        .modifier(TimeAxis(span: span, now: now, labels: false, hover: $hover))
        .accessibilityLabel(L("芯片温度历史", "Chip temperature history"))
    }
    private func fan(_ data: [Sample], _ pick: Sample?) -> some View {
        let top = m.limits.first?.max ?? 5777
        return Chart {
            ForEach(data) { AreaMark(x: .value(L("时间", "Time"), $0.time), y: .value(L("转速", "Fan speed"), $0.rpm), series: .value(L("段", "Segment"), $0.seg)).interpolationMethod(.monotone) }
                .foregroundStyle(LinearGradient(colors: [Ink.fan.opacity(0.32), Ink.fan.opacity(0.02)], startPoint: .top, endPoint: .bottom)).alignsMarkStylesWithPlotArea()
            ForEach(data) { LineMark(x: .value(L("时间", "Time"), $0.time), y: .value(L("转速", "Fan speed"), $0.rpm), series: .value(L("段", "Segment"), $0.seg)).interpolationMethod(.monotone) }
                .foregroundStyle(Ink.fan).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let p = pick {
                RuleMark(x: .value(L("时间", "Time"), p.time)).foregroundStyle(Color.primary.opacity(0.35)).lineStyle(.init(lineWidth: 1))
                PointMark(x: .value(L("时间", "Time"), p.time), y: .value(L("转速", "Fan speed"), p.rpm)).foregroundStyle(Ink.fan).symbolSize(70)
            }
        }
        .chartYScale(domain: 0...top * 1.08)
        .chartYAxis { AxisMarks(position: .leading, values: [0, top]) { v in AxisGridLine().foregroundStyle(Ink.grid); AxisValueLabel { Text(v.index == 0 ? L("停", "Off") : L("满转", "Max")).font(.system(size: 10)).frame(width: 30, alignment: .trailing) } } }
        .modifier(TimeAxis(span: span, now: now, labels: true, hover: $hover))
        .accessibilityLabel(L("风扇转速历史", "Fan speed history"))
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
                    if labels { AxisValueLabel(anchor: v.index == 0 ? .topLeading : v.index == n ? .topTrailing : .top) { Text(v.index == n ? L("现在", "Now") : text(marks[v.index])).font(.system(size: 10)) } }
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
        case .week: return d.text(.dateTime.month(.defaultDigits).day())
        case .day: return d.text(.dateTime.hour().minute())
        default: return L("\(Int((now.timeIntervalSince(d) / 60).rounded())) 分钟前", "\(Int((now.timeIntervalSince(d) / 60).rounded())) min ago")
        }
    }
}
