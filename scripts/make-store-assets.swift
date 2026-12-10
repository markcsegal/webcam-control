// Draws the Elgato Marketplace assets into store/:
//   app-icon.png (288×288), thumbnail.png and gallery-1…3.png (1920×960),
// from the app icon and the real Stream Deck screenshots in docs/images
// (cropped to the keys, so the app's header and account avatar aren't shown).
//
//   swift scripts/make-store-assets.swift .
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let out = root.appendingPathComponent("store")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let W = 1920, H = 960
let bg = NSColor(red: 0.075, green: 0.078, blue: 0.09, alpha: 1)
let textMain = NSColor.white
let textSub = NSColor(white: 1, alpha: 0.68)
let accent = NSColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 1)

func canvas(_ w: Int, _ h: Int, _ draw: (CGRect) -> Void) -> Data {
    let raw = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    // Tag as sRGB so screenshots (Display P3) are colour-converted, not reinterpreted.
    let rep = raw.retagging(with: .sRGB)!
    rep.size = NSSize(width: w, height: h) // 1 point = 1 pixel
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(CGRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func background(_ r: CGRect) {
    bg.setFill(); r.fill()
    let g = NSGradient(colors: [accent.withAlphaComponent(0.16), accent.withAlphaComponent(0)])!
    g.draw(fromCenter: CGPoint(x: r.maxX - 360, y: r.maxY - 160), radius: 0,
           toCenter: CGPoint(x: r.maxX - 360, y: r.maxY - 160), radius: 900, options: [])
}

func text(_ s: String, at p: CGPoint, size: CGFloat, weight: NSFont.Weight = .bold,
          color: NSColor = textMain, width: CGFloat = 820, align: NSTextAlignment = .left) -> CGFloat {
    let para = NSMutableParagraphStyle()
    para.lineSpacing = size >= 60 ? 0 : size * 0.22
    para.alignment = align
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: para,
    ]
    let str = NSAttributedString(string: s, attributes: attrs)
    let rect = str.boundingRect(with: NSSize(width: width, height: 2000), options: [.usesLineFragmentOrigin])
    str.draw(with: CGRect(x: p.x, y: p.y - rect.height, width: width, height: rect.height),
             options: [.usesLineFragmentOrigin])
    return rect.height
}

func leftColumn(kicker: String, title: String, body: String) {
    var y: CGFloat = CGFloat(H) - 170
    y -= text(kicker.uppercased(), at: CGPoint(x: 130, y: y), size: 30, weight: .semibold, color: accent) + 26
    y -= text(title, at: CGPoint(x: 130, y: y), size: 76, width: 760) + 40
    _ = text(body, at: CGPoint(x: 130, y: y), size: 34, weight: .regular, color: textSub, width: 700)
}

/// Load a Stream Deck app screenshot and crop it to the keys: skip the header
/// (top 22%, where the device name and account avatar are), then trim the
/// uniform background around the keys and keep a margin.
func deckKeys(_ path: String, margin: Int = 44) -> NSImage {
    guard let data = try? Data(contentsOf: root.appendingPathComponent(path)),
          let src = NSBitmapImageRep(data: data), let cg = src.cgImage else { fatalError("missing \(path)") }
    let w = src.pixelsWide, h = src.pixelsHigh
    func px(_ x: Int, _ y: Int) -> (Int, Int, Int) { // y from top
        let c = src.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
        return (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
    let ref = px(4, h - 4)
    var minX = w, minY = h, maxX = 0, maxY = 0
    for y in stride(from: Int(Double(h) * 0.22), to: h, by: 2) {
        for x in stride(from: 0, to: w, by: 2) {
            let p = px(x, y)
            if abs(p.0 - ref.0) + abs(p.1 - ref.1) + abs(p.2 - ref.2) > 24 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
    }
    let crop = CGRect(x: max(minX - margin, 0), y: max(minY - margin, 0),
                      width: min(maxX + margin, w) - max(minX - margin, 0),
                      height: min(maxY + margin, h) - max(minY - margin, 0))
    let cut = cg.cropping(to: crop)!
    return NSImage(cgImage: cut, size: NSSize(width: cut.width, height: cut.height))
}

func place(_ img: NSImage, in r: CGRect, radius: CGFloat = 28) {
    let size = img.size
    let scale = min(r.width / size.width, r.height / size.height)
    let w = size.width * scale, h = size.height * scale
    let dst = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow(); s.shadowBlurRadius = 40; s.shadowOffset = NSSize(width: 0, height: -12)
    s.shadowColor = NSColor.black.withAlphaComponent(0.55); s.set()
    NSColor.black.setFill(); NSBezierPath(roundedRect: dst, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: dst, xRadius: radius, yRadius: radius).addClip()
    img.draw(in: dst)
    NSGraphicsContext.restoreGraphicsState()
}

// MARK: app icon (from the app's own icon, drawn by scripts/make-icon.swift)

let icon = NSImage(contentsOf: root.appendingPathComponent("assets/AppIcon.png"))!
try! canvas(288, 288) { r in icon.draw(in: r) }.write(to: out.appendingPathComponent("app-icon.png"))

// MARK: thumbnail: the store card (icon, name, one line)

try! canvas(W, H) { r in
    background(r)
    let s: CGFloat = 340
    icon.draw(in: CGRect(x: (CGFloat(W) - s) / 2, y: 470, width: s, height: s))
    _ = text("Webcam Control", at: CGPoint(x: 0, y: 440), size: 120, width: CGFloat(W), align: .center)
    _ = text("AI framing for OBSBOT webcams, on your Stream Deck", at: CGPoint(x: 0, y: 270), size: 46,
             weight: .medium, color: textSub, width: CGFloat(W), align: .center)
}.write(to: out.appendingPathComponent("thumbnail.png"))

let deckRect = CGRect(x: 1000, y: 150, width: 800, height: 660)

try! canvas(W, H) { r in
    background(r)
    leftColumn(kicker: "Webcam Control for Stream Deck",
               title: "AI framing at the press of a key.",
               body: "For OBSBOT Meet 2 and Meet SE webcams. Switch between close-up, upper body and group, with no vendor app or account.")
    place(deckKeys("docs/images/deck-main.png"), in: deckRect)
}.write(to: out.appendingPathComponent("gallery-1.png"))

try! canvas(W, H) { r in
    background(r)
    leftColumn(kicker: "Manual framing",
               title: "Take over the shot.",
               body: "Turn tracking off, then aim and zoom yourself. Hold a key to keep moving; it speeds up the longer you hold.")
    place(deckKeys("docs/images/deck-manual.png"), in: deckRect)
}.write(to: out.appendingPathComponent("gallery-2.png"))

try! canvas(W, H) { r in
    background(r)
    leftColumn(kicker: "Image settings",
               title: "Fine-tune the picture.",
               body: "HDR, auto or manual white balance, and brightness, with the current value shown on every key.")
    place(deckKeys("docs/images/deck-image.png"), in: deckRect)
}.write(to: out.appendingPathComponent("gallery-3.png"))

print("store assets written to \(out.path)")
