// Draws the disk-image window background (arrow + hint) in code.
// Usage: swift scripts/make-dmg-background.swift assets/dmg-background.tiff
// Writes a TIFF holding 1x and 2x versions: Finder only scales the background
// correctly on Retina screens when given a multi-resolution TIFF.
// The window is 660×400 points; icons sit at (170,190) and (490,190) from the top-left.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/dmg-background.tiff"
let w = 660, h = 400

func render(scale: Int) -> Data {

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: w, height: h)   // AppKit maps points to pixels for us
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let c = NSGraphicsContext.current!.cgContext

// Soft light gradient.
let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 0.97, green: 0.98, blue: 1.00, alpha: 1),
    CGColor(red: 0.89, green: 0.92, blue: 0.97, alpha: 1),
] as CFArray, locations: [0, 1])!
c.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(h)), end: .zero, options: [])

// Arrow between the two icon positions (y = 190 from the top → 210 from the bottom).
let y: CGFloat = CGFloat(h) - 190
let blue = CGColor(red: 0.16, green: 0.40, blue: 0.90, alpha: 1)
c.setStrokeColor(blue); c.setFillColor(blue)
c.setLineWidth(8); c.setLineCap(.round)
c.move(to: CGPoint(x: 268, y: y)); c.addLine(to: CGPoint(x: 372, y: y)); c.strokePath()
c.move(to: CGPoint(x: 394, y: y))
c.addLine(to: CGPoint(x: 366, y: y + 20))
c.addLine(to: CGPoint(x: 366, y: y - 20))
c.closePath(); c.fillPath()

// Hint text.
let para = NSMutableParagraphStyle(); para.alignment = .center
let text = NSAttributedString(string: "Drag Webcam Control to Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 17, weight: .medium),
    .foregroundColor: NSColor(calibratedWhite: 0.30, alpha: 1),
    .paragraphStyle: para,
])
text.draw(in: NSRect(x: 0, y: 70, width: w, height: 26))

NSGraphicsContext.current = nil
return rep.representation(using: .png, properties: [:])!
}

let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
let one = tmp.appendingPathComponent("dmg-bg-\(getpid()).png")
let two = tmp.appendingPathComponent("dmg-bg-\(getpid())@2x.png")
try! render(scale: 1).write(to: one)
try! render(scale: 2).write(to: two)
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
p.arguments = ["-cathidpicheck", one.path, two.path, "-out", out]
try! p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: one); try? FileManager.default.removeItem(at: two)
if p.terminationStatus != 0 { exit(1) }
print("Wrote \(out)")
