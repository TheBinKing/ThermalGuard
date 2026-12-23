import QuartzCore
import SwiftUI

/// 掀开底盖看到的样子：两侧风扇、中间芯片、下面电池。颜色越浓越热，风扇按真实转速快慢转。
struct MachineView: View {
    @ObservedObject var m: Monitor
    private let unit = CGSize(width: 356, height: 248)

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / unit.width, g.size.height / unit.height)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in ctx.scaleBy(x: k, y: k); draw(&ctx) }
                fan(0, x: 62, k); fan(1, x: 294, k)
                tag(m.reading.map { "\(Int($0.hottest.rounded()))°" } ?? "--", "芯片", 178, 68, k, onFill: (m.reading?.hottest ?? 0) > 72)
                tag(m.reading?.battery.map { "\(Int($0.rounded()))°" } ?? "--", "电池", 60, 184, k)
                tag(m.reading?.ssd.map { "\(Int($0.rounded()))°" } ?? "--", "硬盘", 223, 92, k, small: true)
            }
            .frame(width: unit.width * k, height: unit.height * k)
        }
        .aspectRatio(unit.width / unit.height, contentMode: .fit)
        .accessibilityElement().accessibilityLabel("机身透视图，芯片 \(Int(m.reading?.hottest ?? 0)) 度，风扇 \(Int(m.meanRPM)) 转")
    }

    @ViewBuilder private func fan(_ i: Int, x: CGFloat, _ k: CGFloat) -> some View {
        let r = m.rpm.indices.contains(i) ? m.rpm[i] : 0, top = m.limits.indices.contains(i) ? m.limits[i].max : 5777
        FanView(rpm: r, max: top).frame(width: 84 * k, height: 84 * k).position(x: x * k, y: 66 * k)
        // 外圈弧线：当前转速占最高转速的比例
        Circle().trim(from: 0, to: min(1, r / max(1, top))).stroke(Ink.fan, style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
            .rotationEffect(.degrees(-90)).frame(width: 94 * k, height: 94 * k).position(x: x * k, y: 66 * k)
        Text(r < 100 ? "停转" : "\(Int(r.rounded())) 转").font(.system(size: 11 * k, weight: .medium)).monospacedDigit().position(x: x * k, y: 124 * k)
    }
    private func tag(_ v: String, _ name: String, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, small: Bool = false, onFill: Bool = false) -> some View {
        VStack(spacing: 0) {
            Text(v).font(.system(size: (small ? 10 : 15) * k, weight: .semibold)).monospacedDigit()
            Text(name).font(.system(size: (small ? 8 : 9) * k)).opacity(0.85)
        }.foregroundStyle(onFill ? Color.white : Color.primary).position(x: x * k, y: y * k)
    }

    private func draw(_ c: inout GraphicsContext) {
        func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r) }
        let chip = m.reading?.hottest ?? 40
        let body = rr(1, 1, 354, 246, 16)
        c.fill(body, with: .color(Ink.faint)); c.stroke(body, with: .color(Ink.line), lineWidth: 1.5)
        // 出风口
        var vents = Path()
        for x in stride(from: CGFloat(34), through: 322, by: 6) { vents.move(to: .init(x: x, y: 6)); vents.addLine(to: .init(x: x, y: 12)) }
        c.stroke(vents, with: .color(Ink.line), lineWidth: 1.5)
        // 主板
        let board = rr(116, 26, 124, 86, 6)
        c.fill(board, with: .color(Ink.faint)); c.stroke(board, with: .color(Ink.line), lineWidth: 1)
        // 热管：从芯片往两侧风扇，颜色由热到凉
        for side in [CGFloat(-1), 1] {
            var p = Path(); p.move(to: .init(x: 178 + side * 20, y: 52)); p.addCurve(to: .init(x: 178 + side * 78, y: 22), control1: .init(x: 178 + side * 48, y: 52), control2: .init(x: 178 + side * 44, y: 22))
            p.addLine(to: .init(x: 178 + side * 144, y: 19))
            let g = Gradient(colors: [Ink.level(chip), Ink.level(max(45, chip - 38))])
            c.stroke(p, with: .linearGradient(g, startPoint: .init(x: 178, y: 0), endPoint: .init(x: 178 + side * 144, y: 0)), style: .init(lineWidth: 7, lineCap: .round))
        }
        // 芯片
        let soc = rr(152, 42, 52, 52, 7)
        c.fill(soc, with: .color(Ink.level(chip))); c.stroke(soc, with: .color(Ink.line), lineWidth: 1)
        // 硬盘
        let ssd = rr(210, 78, 26, 28, 4)
        c.fill(ssd, with: .color(Ink.level(m.reading?.ssd ?? 38))); c.stroke(ssd, with: .color(Ink.line), lineWidth: 1)
        // 电池
        let bat = Ink.level(m.reading?.battery ?? 38)
        for r in [CGRect(x: 14, y: 138, width: 92, height: 96), CGRect(x: 250, y: 138, width: 92, height: 96), CGRect(x: 116, y: 138, width: 124, height: 26)] {
            let p = Path(roundedRect: r, cornerRadius: 6); c.fill(p, with: .color(bat)); c.stroke(p, with: .color(Ink.line), lineWidth: 1)
        }
        // 触控板
        c.stroke(rr(116, 172, 124, 62, 6), with: .color(Ink.line), lineWidth: 1)
    }
}

/// 用 Core Animation 转，动画由系统合成，程序自己几乎不耗 CPU；限制在每秒 30 帧以内。
struct FanView: NSViewRepresentable {
    var rpm: Double, max: Double
    func makeNSView(context: Context) -> FanLayerView { FanLayerView() }
    func updateNSView(_ v: FanLayerView, context: Context) { v.setSpeed(rpm < 100 ? 0 : 0.15 + 1.1 * rpm / Swift.max(1, max)) }
}

final class FanLayerView: NSView {
    private let blades = CAShapeLayer(), ring = CAShapeLayer(), hub = CAShapeLayer()
    private var speed = -1.0
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
        for l in [ring, blades, hub] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let s = min(bounds.width, bounds.height), r = s / 2, box = CGRect(x: -r, y: -r, width: s, height: s)
        for l in [ring, blades, hub] { l.bounds = box; l.position = CGPoint(x: bounds.midX, y: bounds.midY); l.contentsScale = window?.backingScaleFactor ?? 2 }
        ring.path = CGPath(ellipseIn: box.insetBy(dx: 1, dy: 1), transform: nil)
        hub.path = CGPath(ellipseIn: CGRect(x: -r * 0.3, y: -r * 0.3, width: r * 0.6, height: r * 0.6), transform: nil)
        let p = CGMutablePath()
        for i in 0..<27 {
            let a = CGFloat(i) * 2 * .pi / 27
            func pt(_ rr: CGFloat, _ d: CGFloat) -> CGPoint { CGPoint(x: cos(a + d) * r * rr, y: sin(a + d) * r * rr) }
            p.move(to: pt(0.36, 0)); p.addQuadCurve(to: pt(0.92, 0.42), control: pt(0.68, 0.06))
        }
        blades.path = p; blades.fillColor = nil; blades.lineWidth = Swift.max(1, r * 0.055); blades.lineCap = .round
        paint(); CATransaction.commit()
        if blades.animation(forKey: "spin") == nil { spin() }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { spin() } }
    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ring.fillColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor; ring.strokeColor = NSColor.labelColor.withAlphaComponent(0.2).cgColor; ring.lineWidth = 1
            blades.strokeColor = NSColor.labelColor.withAlphaComponent(0.55).cgColor
            hub.fillColor = NSColor.labelColor.withAlphaComponent(0.28).cgColor
        }
    }
    private func spin() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0; a.toValue = -2 * Double.pi; a.duration = 1; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        blades.add(a, forKey: "spin")
    }
    func setSpeed(_ v: Double) {
        guard abs(v - speed) > 0.02 else { return }
        speed = v
        // 改速度时接着当前角度走，不跳。
        blades.timeOffset = blades.convertTime(CACurrentMediaTime(), from: nil); blades.beginTime = CACurrentMediaTime(); blades.speed = Float(v)
    }
}
