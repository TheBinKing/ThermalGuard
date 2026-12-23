import QuartzCore
import SwiftUI

/// The view with the bottom cover removed: fans on both sides, chip and heat pipes in the middle, batteries below. The glow grows and reddens with chip temperature, and the fans turn in step with their real speed.
struct MachineView: View {
    @ObservedObject var m: Monitor
    private let unit = CGSize(width: 356, height: 236)

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / unit.width, g.size.height / unit.height)
            ZStack(alignment: .topLeading) {
                Chassis(k: k).equatable()
                HeatLayer(k: k, temp: Int((m.temp ?? 40).rounded())).equatable()
                fan(0, 64, k); fan(1, 292, k)
                VStack(spacing: 0) {
                    Text(verbatim: m.temp.map { "\(Int($0.rounded()))°" } ?? "--").font(.figure(16 * k, .bold))
                    Text(L("芯片", "Chip")).font(.system(size: 7.5 * k, weight: .medium)).opacity(0.8)
                }.foregroundStyle(.white).position(x: 178 * k, y: 67 * k)
                label(m.reading?.ssd, L("硬盘", "SSD"), 230, 98, k)
                label(m.reading?.battery, L("电池", "Battery"), 60, 182, k, big: true)
            }
            .frame(width: unit.width * k, height: unit.height * k)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .accessibilityElement().accessibilityLabel(L("机身透视图，芯片 \(Int(m.reading?.hottest ?? 0)) 度，风扇 \(Int(m.meanRPM)) 转", "Internals view: chip at \(Int(m.reading?.hottest ?? 0)) degrees, fans at \(Int(m.meanRPM)) RPM"))
    }

    private func label(_ v: Double?, _ name: String, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, big: Bool = false) -> some View {
        VStack(spacing: 0) {
            Text(v.map { "\(Int($0.rounded()))°" } ?? "--").font(.figure((big ? 14 : 8.5) * k, .semibold))
            Text(name).font(.system(size: (big ? 8 : 6) * k)).opacity(0.65)
        }.foregroundStyle(.white.opacity(0.9)).position(x: x * k, y: y * k)
    }

    @ViewBuilder private func fan(_ i: Int, _ x: CGFloat, _ k: CGFloat) -> some View {
        let r = m.rpm.indices.contains(i) ? m.rpm[i] : 0, top = m.limits.indices.contains(i) ? m.limits[i].max : 5777
        ZStack {
            FanView(rpm: r, max: top).frame(width: 82 * k, height: 82 * k)
            SpeedRing(k: k, share: (min(1, r / max(1, top)) * 100).rounded() / 100).equatable().frame(width: 104 * k, height: 104 * k)
        }.position(x: x * k, y: 66 * k)
        HStack(alignment: .firstTextBaseline, spacing: 2 * k) {
            Text(verbatim: r < 100 ? L("停转", "Stopped") : "\(Int(r.rounded()))").font(.figure(11 * k, .semibold))
            if r >= 100 { Text(L("转/分", "RPM")).font(.system(size: 7 * k)).opacity(0.6) }
        }.foregroundStyle(.white.opacity(0.92)).position(x: x * k, y: 125 * k)
    }

}

private func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous) }
private func gray(_ v: Double, _ a: Double = 1) -> Color { Color(red: v * 0.96, green: v * 0.98, blue: v * 1.06).opacity(a) }

/// Case, logic board and batteries: independent of readings, so drawn only once.
private struct Chassis: View, Equatable {
    let k: CGFloat
    var body: some View {
        // Shadows are drawn into the image. With .shadow, the system would recompute them on every fan frame.
        Canvas { c, _ in
            c.scaleBy(x: k, y: k); c.translateBy(x: 30, y: 30)
            c.drawLayer { l in l.addFilter(.shadow(color: .black.opacity(0.4), radius: 13, y: 8)); l.fill(rr(0, 0, 356, 236, 17), with: .color(.black)) }
            draw(&c)
        }.padding(-30 * k)
    }

    private func draw(_ c: inout GraphicsContext) {
        // Aluminum case: bright outer edge, darker interior
        c.fill(rr(0, 0, 356, 236, 17), with: .linearGradient(.init(colors: [gray(0.50), gray(0.27), gray(0.36)]), startPoint: .zero, endPoint: .init(x: 60, y: 236)))
        c.stroke(rr(0.5, 0.5, 355, 235, 16.5), with: .linearGradient(.init(colors: [.white.opacity(0.55), .white.opacity(0.08)]), startPoint: .zero, endPoint: .init(x: 0, y: 236)), lineWidth: 1)
        let inside = rr(6, 6, 344, 224, 12)
        c.fill(inside, with: .linearGradient(.init(colors: [gray(0.085), gray(0.125)]), startPoint: .zero, endPoint: .init(x: 0, y: 236)))
        c.stroke(inside, with: .linearGradient(.init(colors: [.black.opacity(0.8), .white.opacity(0.14)]), startPoint: .zero, endPoint: .init(x: 0, y: 236)), lineWidth: 1)
        // Exhaust fins
        for x0 in [CGFloat(22), 234] { for i in 0..<34 { c.fill(rr(x0 + CGFloat(i) * 3, 9.5, 1.4, 8, 0.6), with: .color(gray(0.42, 0.7))) } }
        // Logic board and small components
        let board = rr(118, 24, 120, 90, 5)
        c.fill(board, with: .linearGradient(.init(colors: [Color(red: 0.09, green: 0.13, blue: 0.14), Color(red: 0.06, green: 0.09, blue: 0.10)]), startPoint: .init(x: 118, y: 24), endPoint: .init(x: 238, y: 114)))
        c.stroke(board, with: .color(.white.opacity(0.10)), lineWidth: 0.7)
        for (x, y, w, h) in [(123, 30, 14, 9), (123, 43, 9, 9), (136, 44, 6, 7), (123, 56, 15, 6), (123, 66, 7, 12), (134, 66, 7, 5), (134, 75, 9, 4), (219, 30, 13, 8), (214, 43, 8, 8), (226, 43, 7, 11), (214, 56, 9, 5), (227, 59, 6, 6), (214, 66, 18, 5), (123, 84, 12, 8), (139, 86, 8, 5), (123, 97, 20, 5), (148, 100, 14, 7), (168, 102, 22, 5), (194, 100, 9, 7)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            c.fill(rr(x, y, w, h, 1), with: .color(gray(0.24))); c.stroke(rr(x, y, w, h, 1), with: .color(.white.opacity(0.10)), lineWidth: 0.4)
        }
        // SSD chips
        c.fill(rr(216, 84, 28, 27, 2.5), with: .linearGradient(.init(colors: [gray(0.22), gray(0.14)]), startPoint: .init(x: 216, y: 84), endPoint: .init(x: 244, y: 111)))
        c.stroke(rr(216, 84, 28, 27, 2.5), with: .color(.white.opacity(0.16)), lineWidth: 0.6)
        // Fan housings
        for x in [CGFloat(64), 292] {
            let r = CGRect(x: x - 50, y: 16, width: 100, height: 100)
            c.fill(Path(ellipseIn: r), with: .radialGradient(.init(colors: [gray(0.05), gray(0.17)]), center: .init(x: x, y: 66), startRadius: 20, endRadius: 50))
            c.stroke(Path(ellipseIn: r), with: .linearGradient(.init(colors: [.white.opacity(0.22), .white.opacity(0.03)]), startPoint: .init(x: x, y: 16), endPoint: .init(x: x, y: 116)), lineWidth: 0.8)
        }
        // Batteries
        for r in [CGRect(x: 14, y: 136, width: 92, height: 88), CGRect(x: 250, y: 136, width: 92, height: 88), CGRect(x: 114, y: 136, width: 128, height: 24)] {
            let p = Path(roundedRect: r, cornerRadius: 6, style: .continuous)
            c.fill(p, with: .linearGradient(.init(colors: [gray(0.21), gray(0.145)]), startPoint: r.origin, endPoint: .init(x: r.minX, y: r.maxY)))
            c.stroke(p, with: .linearGradient(.init(colors: [.white.opacity(0.2), .white.opacity(0.03)]), startPoint: r.origin, endPoint: .init(x: r.minX, y: r.maxY)), lineWidth: 0.8)
        }
        c.stroke(Path { $0.move(to: .init(x: 296, y: 142)); $0.addLine(to: .init(x: 296, y: 218)) }, with: .color(.black.opacity(0.5)), lineWidth: 1)
        // Trackpad
        let pad = rr(114, 168, 128, 56, 6)
        c.fill(pad, with: .color(gray(0.11))); c.stroke(pad, with: .color(.white.opacity(0.09)), lineWidth: 0.8)
    }

}

private struct SpeedRing: View, Equatable {
    let k: CGFloat, share: Double
    var body: some View {
        Canvas { c, s in
            let mid = CGPoint(x: s.width / 2, y: s.height / 2), r = 46.5 * k
            func arc(_ v: Double) -> Path { Path { $0.addArc(center: mid, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * v), clockwise: false) } }
            c.stroke(arc(1), with: .color(.white.opacity(0.07)), lineWidth: 2.5 * k)
            c.addFilter(.shadow(color: Ink.fan.opacity(0.7), radius: 3 * k))
            c.stroke(arc(share), with: .color(Ink.fan), style: .init(lineWidth: 2.5 * k, lineCap: .round))
        }
    }
}

/// Chip, heat pipes and glow: redrawn only when the temperature changes.
private struct HeatLayer: View, Equatable {
    let k: CGFloat, temp: Int
    var body: some View { Canvas { c, _ in c.scaleBy(x: k, y: k); draw(&c, Double(temp)) } }

    private func draw(_ c: inout GraphicsContext, _ t: Double) {
        let hot = Ink.temp(t), k = max(0, min(1, (t - 42) / 55))
        // Glow, kept inside the case
        c.drawLayer { l in
            l.clip(to: rr(6, 6, 344, 224, 12)); l.blendMode = .plusLighter
            let r = 60 + 90 * k
            l.fill(Path(ellipseIn: .init(x: 178 - r, y: 67 - r * 0.8, width: r * 2, height: r * 1.6)), with: .radialGradient(.init(colors: [hot.opacity(0.18 + 0.34 * k), hot.opacity(0.10 * k), .clear]), center: .init(x: 178, y: 67), startRadius: 0, endRadius: r))
        }
        // Two copper heat pipes, warmer near the chip
        for side in [CGFloat(-1), 1] {
            for (dy, w) in [(CGFloat(0), CGFloat(7)), (10, 5)] {
                var p = Path(); p.move(to: .init(x: 178 + side * 14, y: 56 + dy))
                p.addCurve(to: .init(x: 178 + side * 84, y: 20 + dy * 0.75), control1: .init(x: 178 + side * 54, y: 56 + dy), control2: .init(x: 178 + side * 46, y: 20 + dy * 0.75))
                p.addLine(to: .init(x: 178 + side * 152, y: 20 + dy * 0.75))
                let s = CGPoint(x: 178, y: 0), e = CGPoint(x: 178 + side * 152, y: 0)
                c.stroke(p, with: .color(.black.opacity(0.45)), style: .init(lineWidth: w + 1.6, lineCap: .round))
                c.stroke(p, with: .linearGradient(.init(colors: [Color(red: 0.80, green: 0.52, blue: 0.36), Color(red: 0.46, green: 0.29, blue: 0.21)]), startPoint: s, endPoint: e), style: .init(lineWidth: w, lineCap: .round))
                c.stroke(p, with: .linearGradient(.init(stops: [.init(color: hot.opacity(0.95), location: 0), .init(color: hot.opacity(0.35 * k), location: 0.45), .init(color: .clear, location: 0.8)]), startPoint: s, endPoint: e), style: .init(lineWidth: w, lineCap: .round))
                c.stroke(p.offsetBy(dx: 0, dy: -w * 0.22), with: .color(.white.opacity(0.28)), style: .init(lineWidth: w * 0.16, lineCap: .round))
            }
        }
        // Chip: metal lid and heated core
        c.drawLayer { l in l.addFilter(.blur(radius: 7)); l.fill(rr(151, 40, 54, 54, 9), with: .color(hot.opacity(0.35 + 0.5 * k))) }
        c.fill(rr(152, 41, 52, 52, 7), with: .linearGradient(.init(colors: [gray(0.40), gray(0.20)]), startPoint: .init(x: 152, y: 41), endPoint: .init(x: 204, y: 93)))
        c.stroke(rr(152, 41, 52, 52, 7), with: .color(.white.opacity(0.3)), lineWidth: 0.7)
        c.fill(rr(156, 45, 44, 44, 4.5), with: .linearGradient(.init(colors: [hot.opacity(0.95), hot.opacity(0.62)]), startPoint: .init(x: 156, y: 45), endPoint: .init(x: 200, y: 89)))
        c.fill(rr(156, 45, 44, 44, 4.5), with: .color(.black.opacity(0.18)))
    }
}

/// Rotated by Core Animation, so the system compositor does the work and the app uses almost no CPU. Capped at 30 frames per second.
struct FanView: NSViewRepresentable {
    var rpm: Double, max: Double
    func makeNSView(context: Context) -> FanLayerView { FanLayerView() }
    func updateNSView(_ v: FanLayerView, context: Context) { v.setSpeed(rpm < 100 ? 0 : 0.15 + 1.1 * rpm / Swift.max(1, max)) }
}

final class FanLayerView: NSView {
    // Blades and hub are rendered to two images in advance. The system only rotates them, with no masks or gradients to recompute per frame.
    private let spinner = CALayer(), hub = CALayer()
    private var speed = 0.0, drawn = CGSize.zero
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.addSublayer(spinner); layer?.addSublayer(hub) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let s = min(bounds.width, bounds.height), scale = window?.backingScaleFactor ?? 2
        for l in [spinner, hub] { l.bounds = CGRect(x: 0, y: 0, width: s, height: s); l.position = CGPoint(x: bounds.midX, y: bounds.midY); l.contentsScale = scale }
        let px = CGSize(width: (s * scale).rounded(), height: scale)
        if px != drawn, s > 0 { drawn = px; spinner.contents = Self.image(px.width, Self.blades); hub.contents = Self.image(px.width, Self.cap) }
        CATransaction.commit()
    }
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static func gray(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v * 0.96, green: v * 0.98, blue: min(1, v * 1.05), alpha: a) }
    private static func image(_ px: CGFloat, _ draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(px), height: Int(px), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(c, px / 2); return c.makeImage()
    }
    private static func blades(_ c: CGContext, _ r: CGFloat) {
        let n = 31
        for i in 0..<n {
            let a = CGFloat(i) * 2 * .pi / CGFloat(n)
            func pt(_ rr: CGFloat, _ d: CGFloat) -> CGPoint { CGPoint(x: r + cos(a + d) * r * rr, y: r + sin(a + d) * r * rr) }
            c.move(to: pt(0.36, 0)); c.addQuadCurve(to: pt(0.97, 0.40), control: pt(0.70, 0.05))
            c.addLine(to: pt(0.97, 0.47)); c.addQuadCurve(to: pt(0.36, 0.10), control: pt(0.68, 0.17)); c.closePath()
            // Four light-dark cycles around the ring mimic metal reflections and make the speed visible
            c.setFillColor(gray(0.56 + 0.21 * cos(4 * a) + 0.04 * cos(a))); c.fillPath()
        }
    }
    private static func cap(_ c: CGContext, _ r: CGFloat) {
        let box = CGRect(x: r * 0.61, y: r * 0.61, width: r * 0.78, height: r * 0.78)
        c.saveGState(); c.addEllipse(in: box); c.clip()
        if let g = CGGradient(colorsSpace: space, colors: [gray(0.48), gray(0.15)] as CFArray, locations: [0, 1]) {
            c.drawRadialGradient(g, startCenter: .init(x: r * 0.92, y: r * 1.12), startRadius: 0, endCenter: .init(x: r, y: r), endRadius: r * 0.42, options: .drawsAfterEndLocation)
        }
        c.restoreGState()
        c.setStrokeColor(CGColor(gray: 1, alpha: 0.18)); c.setLineWidth(max(1, r * 0.015)); c.strokeEllipse(in: box)
    }
    // Animation costs the window server nearly 10% of a core, so the fans turn only while the window is in front.
    // In the background, in Low Power Mode or with Reduce Motion on, they stop at the current angle while the RPM figures keep updating.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let c = NotificationCenter.default; c.removeObserver(self)
        guard let w = window else { return }
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] { c.addObserver(self, selector: #selector(refresh), name: n, object: w) }
        c.addObserver(self, selector: #selector(refresh), name: .NSProcessInfoPowerStateDidChange, object: nil)
        refresh()
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func refresh() { DispatchQueue.main.async { [weak self] in self?.spin() } }
    private func spin() {
        let go = speed > 0 && window?.isKeyWindow == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let angle = (spinner.presentation() ?? spinner).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
        CATransaction.begin(); CATransaction.setDisableActions(true)
        spinner.removeAnimation(forKey: "spin")
        spinner.setValue(angle, forKeyPath: "transform.rotation.z")   // Continue or stop from the current angle, without a jump
        if go {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = angle; a.toValue = angle - 2 * Double.pi; a.duration = 1 / speed; a.repeatCount = .infinity
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            spinner.add(a, forKey: "spin")
        }
        CATransaction.commit()
    }
    func setSpeed(_ v: Double) {
        guard abs(v - speed) > 0.05 || (v == 0) != (speed == 0) else { return }
        speed = v; spin()
    }
}
