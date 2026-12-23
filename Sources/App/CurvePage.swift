import SwiftUI

struct CurvePage: View {
    @ObservedObject var m: Monitor
    @State private var edit: [CurvePoint]?     // 拖动中的临时曲线，松手才生效
    private var curve: [CurvePoint] { edit ?? m.config.curve }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("拖动圆点调整曲线").font(.headline)
                Note(sentence)
                CurveEditor(curve: curve, live: live, rpm: { m.rpmAt($0) }, change: { edit = $0 }, commit: { m.setCustom($0); edit = nil }).frame(maxHeight: .infinity)
                Distribution(data: m.history.distribution(now: m.now), hot: m.hotLine).frame(height: 78)
            }.padding(20)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                Text("选一条曲线").font(.headline)
                ForEach(Preset.all) { preset($0.id, $0.name, $0.note, $0.curve) }
                preset(Preset.customID, "自定义", "你自己调的", m.custom)
                Divider()
                Text("精确调整").font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    ForEach(curve.indices, id: \.self) { i in
                        GridRow {
                            Text(["起点", "第 2 点", "第 3 点", "全速点"][min(i, 3)]).foregroundStyle(.secondary)
                            Stepper(value: bind(i, \.temp), step: 1) { Text("\(Int(curve[i].temp))°C").frame(width: 42, alignment: .trailing) }
                            Stepper(value: bind(i, \.pct), step: 5) { Text("\(Int(curve[i].pct))%").frame(width: 42, alignment: .trailing) }.disabled(i == curve.count - 1)
                        }
                    }
                }
                Note("最后一个点固定全速，最晚 95°C。0% 是最低转速 \(Int(m.rpmAt(0))) 转；曲线从 0% 起步时，凉下来一分钟后会交还系统，风扇可以停转。")
                Spacer(minLength: 0)
                if m.daemon == nil { Note("还没装控制组件，这里的选择会在安装后生效。") }
            }.padding(20).frame(width: 316)
        }
    }
    private var live: (temp: Double, pct: Double?)? { m.temp.map { ($0, m.fanPct) } }
    private var sentence: String {
        guard let t = m.temp else { return "正在读取温度…" }
        let p = curvePercent(curve, at: t)
        let now = m.fanPct == nil ? "停转" : "\(Int(m.meanRPM)) 转"
        return "现在 \(Int(t.rounded()))°C，这条曲线会给到 \(Int(p.rounded()))%（约 \(Int(m.rpmAt(p) / 10) * 10) 转）。风扇实际 \(now)。"
    }
    private func bind(_ i: Int, _ k: WritableKeyPath<CurvePoint, Double>) -> Binding<Double> {
        Binding(get: { curve[i][keyPath: k] }, set: { v in var c = curve; c[i][keyPath: k] = v; m.setCustom(fitCurve(c, i)) })
    }
    private func preset(_ id: String, _ name: String, _ note: String, _ c: [CurvePoint]) -> some View {
        let on = m.config.preset == id && m.config.mode == .curve
        return Button { m.setPreset(id) } label: {
            HStack(spacing: 12) {
                CurveShape(curve: c).stroke(on ? Ink.fan : Color.secondary, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round)).frame(width: 46, height: 24)
                VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(on ? .semibold : .regular); Note(note) }
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").foregroundStyle(Ink.fan) }
            }.contentShape(Rectangle())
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

struct CurveEditor: View {
    let curve: [CurvePoint], live: (temp: Double, pct: Double?)?
    let rpm: (Double) -> Double
    let change: ([CurvePoint]) -> Void, commit: ([CurvePoint]) -> Void
    @State private var active: Int?
    @State private var dragging = false
    private let left: CGFloat = 40, right: CGFloat = 52, top: CGFloat = 30, bottom: CGFloat = 28

    var body: some View {
        GeometryReader { g in
            let plot = CGRect(x: left, y: top, width: g.size.width - left - right, height: g.size.height - top - bottom)
            let pt = { (t: Double, p: Double) in CGPoint(x: plot.minX + plot.width * (t - tRange.lowerBound) / (tRange.upperBound - tRange.lowerBound), y: plot.maxY - plot.height * p / 100) }
            ZStack(alignment: .topLeading) {
                grid(plot, pt)
                CurveShape(curve: curve).path(in: plot).strokedPath(.init(lineWidth: 3, lineCap: .round, lineJoin: .round)).fill(Ink.fan)
                if let l = live, tRange.contains(l.temp) {
                    Path { $0.move(to: pt(l.temp, 0)); $0.addLine(to: pt(l.temp, 100)) }.stroke(Ink.heat, style: .init(lineWidth: 1.5, dash: [4, 4]))
                    Circle().fill(Ink.heat).overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2)).frame(width: 12, height: 12).position(pt(l.temp, curvePercent(curve, at: l.temp)))
                    Text("现在 \(Int(l.temp.rounded()))°").font(.caption).padding(.horizontal, 4).background(Color(nsColor: .windowBackgroundColor)).position(x: pt(l.temp, 0).x, y: 8)
                }
                ForEach(curve.indices, id: \.self) { i in handle(i, plot, pt) }
            }
            // 整张画布统一接收拖动，抓离光标最近的圆点，不用精确点中。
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

    private func grid(_ r: CGRect, _ pt: @escaping (Double, Double) -> CGPoint) -> some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                for v in stride(from: 0.0, through: 100, by: 25) { p.move(to: pt(tRange.lowerBound, v)); p.addLine(to: pt(tRange.upperBound, v)) }
                for t in stride(from: 40.0, through: 100, by: 10) { p.move(to: pt(t, 0)); p.addLine(to: pt(t, 100)) }
            }.stroke(Ink.grid, lineWidth: 1)
            ForEach([0.0, 25, 50, 75, 100], id: \.self) { v in
                Text("\(Int(v))%").frame(width: left - 8, alignment: .trailing).position(x: (left - 8) / 2, y: pt(40, v).y)
                Text("\(Int(rpm(v) / 10) * 10)").frame(width: right - 8, alignment: .leading).position(x: r.maxX + 8 + (right - 8) / 2, y: pt(40, v).y)
            }
            ForEach(Array(stride(from: 40.0, through: 100, by: 10)), id: \.self) { t in Text("\(Int(t))°").position(x: pt(t, 0).x, y: r.maxY + 19) }
            Text("力度").position(x: 18, y: 8); Text("转速").position(x: r.maxX + 22, y: 8)
        }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }

    private func handle(_ i: Int, _ plot: CGRect, _ pt: (Double, Double) -> CGPoint) -> some View {
        let c = curve[i], p = pt(c.temp, c.pct), on = active == i
        return ZStack {
            Circle().fill(Color(nsColor: .controlBackgroundColor)).overlay(Circle().stroke(Ink.fan, lineWidth: 3)).frame(width: on ? 20 : 16, height: on ? 20 : 16)
            if on { Text("\(Int(c.temp))° → \(Int(c.pct))%").font(.caption).monospacedDigit().padding(.horizontal, 6).padding(.vertical, 2)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5)).fixedSize().offset(x: c.temp > 85 ? -56 : 0, y: c.pct > 88 ? 24 : -24) }
        }
        .frame(width: 32, height: 32)
        .position(p)
        .accessibilityLabel("第 \(i + 1) 个点，\(Int(c.temp)) 度时 \(Int(c.pct))%")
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

/// 和上面的曲线对齐同一条温度轴：看清平时待在哪个温度，就知道该调哪一段。
struct Distribution: View {
    let data: [(low: Double, share: Double)], hot: Double
    var body: some View {
        let top = max(0.05, data.map(\.share).max() ?? 0)
        VStack(alignment: .leading, spacing: 4) {
            Note(data.allSatisfy { $0.share == 0 } ? "再运行一会儿，这里会显示各温度停留的时间。" : "近 24 小时停在各温度的时间")
            GeometryReader { g in
                let w = (g.size.width - 92) / 12
                ForEach(data.prefix(12), id: \.low) { d in
                    let h = (g.size.height - 16) * d.share / top
                    VStack(spacing: 1) {
                        Spacer(minLength: 0)
                        if d.share >= 0.01 { Text("\(Int((d.share * 100).rounded()))%").font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit() }
                        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3).fill(d.low >= hot ? Ink.critical : Ink.heat.opacity(0.75)).frame(height: d.share > 0 ? max(1, h) : 0)
                    }.frame(width: w - 2, height: g.size.height).offset(x: 41 + w * (d.low - 40) / 5)
                }
            }
        }.accessibilityLabel("近 24 小时温度分布")
    }
}
