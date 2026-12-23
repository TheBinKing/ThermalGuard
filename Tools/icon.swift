// Generates the app icon. Compile with swift and run with the output .iconset folder as the argument.
import AppKit
let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext, s = CGFloat(px) / 1024; c.scaleBy(x: s, y: s)
    let body = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.addPath(body); c.clip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(red: 0.20, green: 0.23, blue: 0.28, alpha: 1), CGColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.translateBy(x: 512, y: 512)
    c.setStrokeColor(CGColor(gray: 1, alpha: 0.16)); c.setLineWidth(20); c.strokeEllipse(in: CGRect(x: -330, y: -330, width: 660, height: 660))
    c.setFillColor(CGColor(gray: 0.95, alpha: 1))
    for i in 0..<9 {
        c.saveGState(); c.rotate(by: CGFloat(i) * 2 * .pi / 9)
        c.move(to: CGPoint(x: 100, y: -20)); c.addQuadCurve(to: CGPoint(x: 290, y: 96), control: CGPoint(x: 230, y: -20))
        c.addLine(to: CGPoint(x: 262, y: 158)); c.addQuadCurve(to: CGPoint(x: 92, y: 60), control: CGPoint(x: 200, y: 70)); c.closePath(); c.fillPath()
        c.restoreGState()
    }
    c.setFillColor(CGColor(red: 0.957, green: 0.447, blue: 0.188, alpha: 1)); c.fillEllipse(in: CGRect(x: -86, y: -86, width: 172, height: 172))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for b in [16, 32, 128, 256, 512] {
    try! draw(b).write(to: URL(fileURLWithPath: "\(out)/icon_\(b)x\(b).png"))
    try! draw(b * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(b)x\(b)@2x.png"))
}
