// Draws the app icon into an .iconset folder. Usage: swift make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024

    // Body (macOS icon grid: 824pt rounded square, inset 100pt)
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = c(0, 0, 0, 0.28); shadow.shadowBlurRadius = 24 * s; shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    c(16, 120, 76).setFill(); shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: c(36, 170, 104), ending: c(8, 96, 62))!.draw(in: shape, angle: -90)

    // Subtle highlight on the top half
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(starting: c(255, 255, 255, 0), ending: c(255, 255, 255, 0.14))!
        .draw(in: NSRect(x: body.minX, y: body.midY, width: body.width, height: body.height / 2), angle: 90)
    NSGraphicsContext.restoreGraphicsState()

    // Euro sign
    let font = NSFont.systemFont(ofSize: 440 * s, weight: .heavy)
    let euro = NSAttributedString(string: "€", attributes: [.font: font, .foregroundColor: NSColor.white])
    let size = euro.size()
    euro.draw(at: NSPoint(x: (1024 * s - size.width) / 2 - 10 * s, y: 590 * s - size.height / 2))

    // Rising gold chart line with arrow head
    let gold = c(255, 205, 70)
    let pts: [NSPoint] = [NSPoint(x: 235, y: 225), NSPoint(x: 405, y: 300), NSPoint(x: 525, y: 255), NSPoint(x: 735, y: 355)]
        .map { NSPoint(x: $0.x * s, y: $0.y * s) }
    let line = NSBezierPath()
    line.move(to: pts[0]); pts.dropFirst().forEach { line.line(to: $0) }
    line.lineWidth = 46 * s; line.lineCapStyle = .round; line.lineJoinStyle = .round
    gold.setStroke(); line.stroke()
    let tip = NSPoint(x: 795 * s, y: 385 * s)
    let head = NSBezierPath()
    head.move(to: tip)
    head.line(to: NSPoint(x: 688 * s, y: 398 * s))
    head.line(to: NSPoint(x: 748 * s, y: 288 * s))
    head.close()
    gold.setFill(); head.fill()
    head.lineWidth = 16 * s; head.lineJoinStyle = .round; gold.setStroke(); head.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (pt, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for sc in scales {
        let name = sc == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
        let data = render(pt * sc).representation(using: .png, properties: [:])!
        try! data.write(to: out.appendingPathComponent(name))
    }
}
