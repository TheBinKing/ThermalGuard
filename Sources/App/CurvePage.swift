import SwiftUI

struct CurvePage: View {
    @ObservedObject var m: Monitor
    @State private var edit: [CurvePoint]?     // Temporary curve while dragging; applied on release
    private var curve: [CurvePoint] { edit ?? m.config.curve }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Preset.all) { preset($0.id, $0.title, $0.summary, $0.curve); Hair(vertical: true) }
                preset(Preset.customID, L("自定义", "Custom"), L("拖动圆点就会存到这里", "Drag a point to save your own"), m.custom)
            }.frame(height: 82)
            Hair()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    CurveEditor(curve: curve, live: m.temp, rpm: { m.rpmAt($0) }, change: { edit = $0 }, commit: { m.setCustom($0); edit = nil }).frame(maxHeight: .infinity)
                    Distribution(data: m.history.distribution(now: m.now)).frame(height: 84)
                }.padding(20)
                Hair(vertical: true)
                side.padding(20).frame(width: 248)
            }
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading(L("此刻", "Right Now"), "waveform.path.ecg")
            let t = m.temp ?? 0, p = curvePercent(curve, at: t)
            VStack(spacing: 9) {
                line(L("芯片温度", "Chip temperature"), "\(Int(t.rounded()))°C", Ink.temp(t))
                line(L("曲线要求", "Curve target"), "\(Int(p.rounded()))%　\(Int(m.rpmAt(p) / 10) * 10) \(L("转", "RPM"))", Ink.fan)
                line(L("实际转速", "Actual speed"), m.fanPct == nil ? L("停转", "Stopped") : "\(Int(m.meanRPM.rounded())) \(L("转", "RPM"))", .primary)
            }
            Hair()
            Heading(L("精确调整", "Fine-Tune"), "slider.horizontal.3")
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                ForEach(curve.indices, id: \.self) { i in
                    GridRow {
                        Text([L("起点", "Start"), L("第 2 点", "Point 2"), L("第 3 点", "Point 3"), L("全速点", "Full speed")][min(i, 3)]).font(.system(size: 12)).foregroundStyle(.secondary)
                        Stepper(value: bind(i, \.temp), step: 1) { Text("\(Int(curve[i].temp))°").font(.figure(13)).frame(width: 34, alignment: .trailing) }
                        Stepper(value: bind(i, \.pct), step: 5) { Text("\(Int(curve[i].pct))%").font(.figure(13)).frame(width: 38, alignment: .trailing) }.disabled(i == curve.count - 1)
                    }
                }
            }
            Note(L("0% 是最低转速 \(Int(m.rpmAt(0))) 转。从 0% 起步的曲线，凉下来一分钟后交还系统，风扇可以停转。最后一点固定全速，最晚 95°C。",
                   "0% is the minimum speed, \(Int(m.rpmAt(0))) RPM. With a curve that starts at 0%, macOS takes over after a minute of cool running and the fans can stop. The last point is always full speed, at 95°C or below."))
            Spacer(minLength: 0)
            if m.daemon == nil { Note(L("还没装控制组件，这里的选择会在安装后生效。", "Fan control is not installed yet. Your choice here applies once it is.")) }
        }
    }
    private func line(_ n: String, _ v: String, _ c: Color) -> some View {
        HStack { Text(n).font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Text(v).font(.figure(13, .semibold)).foregroundStyle(c) }
    }
    private func bind(_ i: Int, _ k: WritableKeyPath<CurvePoint, Double>) -> Binding<Double> {
        Binding(get: { curve[i][keyPath: k] }, set: { v in var c = curve; c[i][keyPath: k] = v; m.setCustom(fitCurve(c, i)) })
    }
    private func preset(_ id: String, _ name: String, _ note: String, _ c: [CurvePoint]) -> some View {
        let on = m.config.preset == id && m.config.mode == .curve
        return Button { m.setPreset(id) } label: {
            HStack(spacing: 12) {
                ZStack {
                    CurveArea(curve: c).fill(LinearGradient(colors: [Ink.fan.opacity(on ? 0.35 : 0.10), .clear], startPoint: .top, endPoint: .bottom))
                    CurveShape(curve: c).stroke(on ? Ink.fan : Color.secondary.opacity(0.7), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }.frame(width: 52, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? Ink.fan : Color.primary)
                    Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity).background(on ? Ink.fan.opacity(0.09) : .clear, ignoresSafeAreaEdges: [])
            .overlay(alignment: .bottom) { if on { Rectangle().fill(Ink.fan).frame(height: 2) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private let tRange = curveTempRange

struct CurveShape: Shape {
    let curve: [CurvePoint]
    func path(in r: CGRect) -> Path {
        func pt(_ t: Double, _ p: Double) -> CGPoint { .init(x: r.minX + r.width * (t - tRange.lowerBound) / (tRange.upperBound - tRange.lowerBound), y: r.maxY - r.height * p / 100) }
        var path = Path()
        path.move(to: pt(tRange.lowerBound, curvePercent(curve, at: tRange.lowerBound)))
        for c in curve where c.temp > tRange.lowerBound { path.addLine(to: pt(c.temp, c.pct)) }
        path.addLine(to: pt(tRange.upperBound, 100))
        return path
    }
}

struct CurveArea: Shape {
    let curve: [CurvePoint]
    func path(in r: CGRect) -> Path { var p = CurveShape(curve: curve).path(in: r); p.addLine(to: .init(x: r.maxX, y: r.maxY)); p.addLine(to: .init(x: r.minX, y: r.maxY)); p.closeSubpath(); return p }
}

struct CurveEditor: View {
    let curve: [CurvePoint], live: Double?
    let rpm: (Double) -> Double
    let change: ([CurvePoint]) -> Void, commit: ([CurvePoint]) -> Void
    @State private var active: Int?
    @State private var dragging = false
    /// For self-tests: where the plot area was last laid out in the window.
    static var lastPlot = CGRect.zero
    static let left: CGFloat = 44, right: CGFloat = 48
    private let top: CGFloat = 30, bottom: CGFloat = 34

    var body: some View {
        GeometryReader { g in
            let plot = CGRect(x: Self.left, y: top, width: g.size.width - Self.left - Self.right, height: g.size.height - top - bottom)
            let _ = Self.lastPlot = plot.offsetBy(dx: g.frame(in: .global).minX, dy: g.frame(in: .global).minY)
            let pt = { (t: Double, p: Double) in CGPoint(x: plot.minX + plot.width * (t - tRange.lowerBound) / (tRange.upperBound - tRange.lowerBound), y: plot.maxY - plot.height * p / 100) }
            ZStack(alignment: .topLeading) {
                grid(plot, pt)
                CurveArea(curve: curve).path(in: plot).fill(LinearGradient(colors: [Ink.fan.opacity(0.30), Ink.fan.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                CurveShape(curve: curve).path(in: plot).strokedPath(.init(lineWidth: 3, lineCap: .round, lineJoin: .round)).fill(Ink.fan).shadow(color: Ink.fan.opacity(0.5), radius: 7)
                // The horizontal axis doubles as a temperature color scale
                RoundedRectangle(cornerRadius: 2).fill(LinearGradient(stops: (0...10).map { .init(color: Ink.temp(40 + 6 * Double($0)), location: Double($0) / 10) }, startPoint: .leading, endPoint: .trailing))
                    .frame(width: plot.width, height: 4).position(x: plot.midX, y: plot.maxY + 8)
                if let t = live { marker(max(tRange.lowerBound, min(tRange.upperBound, t)), t, plot, pt) }
                ForEach(curve.indices, id: \.self) { i in handle(i, pt) }
            }
            // The whole canvas handles dragging and grabs the point nearest the cursor, so clicks need not be exact.
            .frame(width: g.size.width, height: g.size.height).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { v in
                if !dragging { active = nearest(v.startLocation, pt); dragging = true }
                if let i = active, hypot(v.translation.width, v.translation.height) > 1 { change(moved(i, v.location, plot)) }
            }.onEnded { v in
                if let i = active, hypot(v.translation.width, v.translation.height) > 1 { commit(moved(i, v.location, plot)) }
                dragging = false
            })
            .onContinuousHover(coordinateSpace: .local) { ph in
                guard !dragging else { return }
                if case .active(let l) = ph { active = nearest(l, pt) } else { active = nil }
            }
        }
    }

    private func marker(_ x: Double, _ t: Double, _ plot: CGRect, _ pt: (Double, Double) -> CGPoint) -> some View {
        let p = pt(x, curvePercent(curve, at: x)), c = Ink.temp(t)
        return ZStack(alignment: .topLeading) {
            Path { $0.move(to: .init(x: p.x, y: plot.minY)); $0.addLine(to: .init(x: p.x, y: plot.maxY)) }.stroke(c.opacity(0.8), style: .init(lineWidth: 1.5, dash: [3, 4]))
            Circle().fill(c).frame(width: 11, height: 11).shadow(color: c, radius: 6).position(p)
            Text(L("现在 \(Int(t.rounded()))°", "Now \(Int(t.rounded()))°")).font(.figure(11, .semibold)).foregroundStyle(c).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(c.opacity(0.15))).fixedSize().position(x: min(p.x, plot.maxX - 30), y: 12)
        }
    }

    private func grid(_ r: CGRect, _ pt: @escaping (Double, Double) -> CGPoint) -> some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                for v in stride(from: 0.0, through: 100, by: 25) { p.move(to: pt(tRange.lowerBound, v)); p.addLine(to: pt(tRange.upperBound, v)) }
                for t in stride(from: 50.0, through: 90, by: 10) { p.move(to: pt(t, 0)); p.addLine(to: pt(t, 100)) }
            }.stroke(Ink.grid, lineWidth: 1)
            ForEach([0.0, 25, 50, 75, 100], id: \.self) { v in
                Text("\(Int(v))%").frame(width: Self.left - 10, alignment: .trailing).position(x: (Self.left - 10) / 2, y: pt(40, v).y)
                Text(String(Int(rpm(v) / 10) * 10)).frame(width: Self.right - 8, alignment: .leading).position(x: r.maxX + 8 + (Self.right - 8) / 2, y: pt(40, v).y)
            }
            ForEach(Array(stride(from: 40.0, through: 100, by: 10)), id: \.self) { t in Text("\(Int(t))°").position(x: pt(t, 0).x, y: r.maxY + 24) }
            Text(L("力度", "Speed")).position(x: 21, y: 10); Text(L("转/分", "RPM")).position(x: r.maxX + 24, y: 10)
        }.font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
    }

    private func handle(_ i: Int, _ pt: (Double, Double) -> CGPoint) -> some View {
        let c = curve[i], on = active == i
        return ZStack {
            Circle().fill(Ink.fan.opacity(on ? 0.25 : 0)).frame(width: 32, height: 32)
            Circle().fill(.white).overlay(Circle().strokeBorder(Ink.fan, lineWidth: 3.5)).frame(width: on ? 18 : 15, height: on ? 18 : 15).shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            if on {
                Text("\(Int(c.temp))°  \(Int(c.pct))%").font(.figure(11, .semibold)).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.regularMaterial, in: Capsule()).fixedSize().offset(x: c.temp > 85 ? -58 : 0, y: c.pct > 88 ? 26 : -28)
            }
        }
        .frame(width: 32, height: 32).animation(.snappy(duration: 0.18), value: on)
        .position(pt(c.temp, c.pct))
        .accessibilityLabel(L("第 \(i + 1) 个点，\(Int(c.temp)) 度时 \(Int(c.pct))%", "Point \(i + 1): \(Int(c.pct))% at \(Int(c.temp)) degrees"))
    }
    private func nearest(_ l: CGPoint, _ pt: (Double, Double) -> CGPoint) -> Int? {
        curve.indices.map { i -> (Int, CGFloat) in let p = pt(curve[i].temp, curve[i].pct); return (i, hypot(p.x - l.x, p.y - l.y)) }.filter { $0.1 < 28 }.min { $0.1 < $1.1 }?.0
    }
    private func moved(_ i: Int, _ l: CGPoint, _ plot: CGRect) -> [CurvePoint] {
        var c = curve
        c[i].temp = tRange.lowerBound + (tRange.upperBound - tRange.lowerBound) * (l.x - plot.minX) / plot.width
        c[i].pct = 100 * (plot.maxY - l.y) / plot.height
        return fitCurve(c, i)
    }
}

/// Shares the temperature axis with the curve above: seeing where the chip usually sits shows which part to adjust.
struct Distribution: View {
    let data: [(low: Double, share: Double)]
    var body: some View {
        let top = max(0.05, data.map(\.share).max() ?? 0)
        VStack(alignment: .leading, spacing: 4) {
            Note(data.allSatisfy { $0.share == 0 } ? L("再运行一会儿，这里会显示各温度停留的时间。", "Time spent at each temperature will appear here after a while.") : L("近 24 小时停在各温度的时间", "Time at each temperature, last 24 hours")).padding(.leading, CurveEditor.left)
            GeometryReader { g in
                let w = (g.size.width - CurveEditor.left - CurveEditor.right) / 12
                ForEach(data.prefix(12), id: \.low) { d in
                    VStack(spacing: 2) {
                        Spacer(minLength: 0)
                        if d.share >= 0.01 { Text("\(Int((d.share * 100).rounded()))%").font(.figure(9)).foregroundStyle(.secondary) }
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(Ink.temp(d.low + 2.5).gradient).frame(height: d.share > 0 ? max(1.5, (g.size.height - 16) * d.share / top) : 0)
                    }.frame(width: w - 3, height: g.size.height).offset(x: CurveEditor.left + 1.5 + w * (d.low - 40) / 5)
                }
            }
        }.accessibilityLabel(L("近 24 小时温度分布", "Temperature distribution, last 24 hours"))
    }
}
