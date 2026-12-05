// Draws the app icon in code (no image assets, no dependencies) and writes
// an .icns via iconutil. Usage: swift scripts/make-icon.swift assets/AppIcon.icns
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/AppIcon.icns"

/// Draw the icon on a 1024-point canvas; `s` scales everything.
func draw(_ c: CGContext, _ px: CGFloat) {
    let s = px / 1024
    c.scaleBy(x: s, y: s)

    // macOS icon grid: 824×824 body centred on the 1024 canvas, continuous-ish corners.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Soft drop shadow under the tile.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
    c.addPath(shape); c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fillPath()
    c.restoreGState()

    // Blue gradient tile (same blue family as the Stream Deck AI key).
    c.saveGState()
    c.addPath(shape); c.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        CGColor(red: 0.30, green: 0.55, blue: 1.00, alpha: 1),
        CGColor(red: 0.10, green: 0.30, blue: 0.80, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()

    let white = CGColor(gray: 1, alpha: 1)
    let center = CGPoint(x: 512, y: 548)

    // Framing brackets (the AI-framing idea): four corners around the camera.
    c.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
    c.setLineWidth(30); c.setLineCap(.round); c.setLineJoin(.round)
    let f = CGRect(x: 230, y: 250, width: 564, height: 564), arm: CGFloat = 105
    for (x, y, dx, dy) in [(f.minX, f.minY, 1.0, 1.0), (f.maxX, f.minY, -1.0, 1.0),
                           (f.minX, f.maxY, 1.0, -1.0), (f.maxX, f.maxY, -1.0, -1.0)] {
        c.move(to: CGPoint(x: x, y: y + dy * arm))
        c.addLine(to: CGPoint(x: x, y: y))
        c.addLine(to: CGPoint(x: x + dx * arm, y: y))
    }
    c.strokePath()

    // Stand: neck and base.
    c.setFillColor(white)
    c.fill(CGRect(x: 492, y: 360, width: 40, height: 80))
    c.addPath(CGPath(roundedRect: CGRect(x: 412, y: 330, width: 200, height: 44), cornerWidth: 22, cornerHeight: 22, transform: nil))
    c.fillPath()

    // Camera head: white disc, dark lens ring, glassy lens.
    let r: CGFloat = 150
    c.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
    c.setFillColor(CGColor(red: 0.07, green: 0.10, blue: 0.20, alpha: 1))
    c.fillEllipse(in: CGRect(x: center.x - 86, y: center.y - 86, width: 172, height: 172))
    c.setFillColor(CGColor(red: 0.20, green: 0.45, blue: 0.95, alpha: 1))
    c.fillEllipse(in: CGRect(x: center.x - 46, y: center.y - 46, width: 92, height: 92))
    c.setFillColor(CGColor(gray: 1, alpha: 0.85))
    c.fillEllipse(in: CGRect(x: center.x + 8, y: center.y + 18, width: 30, height: 30))
}

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    draw(ctx.cgContext, CGFloat(px))
    ctx.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(getpid()).iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! png(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out]
try! p.run(); p.waitUntilExit()
try? fm.removeItem(at: iconset)
if p.terminationStatus != 0 { exit(1) }
// Also write a 1024 PNG next to it, for the README.
try! png(1024).write(to: URL(fileURLWithPath: out).deletingPathExtension().appendingPathExtension("png"))
print("Wrote \(out)")
