import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// All plugin artwork is drawn in code (no third-party or SF Symbol assets),
/// both for the static manifest PNGs and for live key images.
enum Glyph {
    case closeUp, upperBody, group, desk, aiOff, manual
    case up, down, left, right
    case zoomIn, zoomOut, zoomTapHold, center, camera
    case hdr, awb, warmer, cooler, brightUp, brightDown, brightReset
}

enum Icons {
    static let keyBackground = CGColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1)
    static let aiBackground = CGColor(red: 0.13, green: 0.36, blue: 0.85, alpha: 1)
    static let manualBackground = CGColor(red: 0.85, green: 0.45, blue: 0.10, alpha: 1)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let dim = CGColor(red: 1, green: 1, blue: 1, alpha: 0.45)
    static let onBackground = CGColor(red: 0.12, green: 0.55, blue: 0.30, alpha: 1)
    static let amber = CGColor(red: 1.0, green: 0.70, blue: 0.30, alpha: 1)
    static let blue = CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 1)

    /// Square PNG. `background` nil = transparent (action-list icons).
    /// With `label`, the glyph is drawn smaller in the top part and the label is
    /// rendered below it, shrunk to fit (Stream Deck titles can't be sized).
    static func png(_ glyph: Glyph, size: Int, background: CGColor?, foreground: CGColor = white,
                    label: String? = nil) -> Data {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = CGFloat(size)
        if let bg = background {
            ctx.setFillColor(bg)
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
        }
        if let label {
            drawText(ctx, label, in: CGRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.22),
                     maxSize: s * 0.19, color: foreground)
        }
        ctx.saveGState()
        if label != nil {
            ctx.translateBy(x: s * 0.17, y: s * 0.27)
            ctx.scaleBy(x: s * 0.66, y: s * 0.66)
        } else {
            ctx.scaleBy(x: s, y: s) // draw in unit space, y up
        }
        ctx.setFillColor(foreground)
        ctx.setStrokeColor(foreground)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        // Transparent background = action-list/category icon: Elgato requires those white-only.
        draw(glyph, ctx, fg: foreground, mono: background == nil)
        ctx.restoreGState()

        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    /// Centered single line, bold system font, shrunk until it fits the rect.
    static func drawText(_ ctx: CGContext, _ text: String, in rect: CGRect, maxSize: CGFloat, color: CGColor) {
        var size = maxSize
        var line: CTLine
        repeat {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]
            line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            if CTLineGetBoundsWithOptions(line, []).width <= rect.width || size < 6 { break }
            size -= 1
        } while true
        let b = CTLineGetBoundsWithOptions(line, [])
        ctx.saveGState()
        ctx.textPosition = CGPoint(x: rect.midX - b.width / 2 - b.minX, y: rect.midY - b.height / 2 - b.minY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    static func dataURL(_ png: Data) -> String { "data:image/png;base64," + png.base64EncodedString() }

    // MARK: drawing (unit square, origin bottom-left)

    private static func person(_ c: CGContext, x: CGFloat, y: CGFloat, s: CGFloat) {
        c.fillEllipse(in: CGRect(x: x - 0.15 * s, y: y + 0.05 * s, width: 0.30 * s, height: 0.30 * s))
        c.beginPath()
        c.addArc(center: CGPoint(x: x, y: y - 0.32 * s), radius: 0.32 * s, startAngle: 0, endAngle: .pi, clockwise: false)
        c.closePath()
        c.fillPath()
    }

    private static func frame(_ c: CGContext, inset: CGFloat = 0.16) -> CGRect {
        let r = CGRect(x: inset, y: inset, width: 1 - 2 * inset, height: 1 - 2 * inset)
        c.setLineWidth(0.045)
        c.addPath(CGPath(roundedRect: r, cornerWidth: 0.06, cornerHeight: 0.06, transform: nil))
        c.strokePath()
        return r
    }

    private static func triangle(_ c: CGContext, center p: CGPoint, size s: CGFloat, angle: CGFloat) {
        let pts = [CGPoint(x: s, y: 0), CGPoint(x: -s * 0.6, y: s * 0.75), CGPoint(x: -s * 0.6, y: -s * 0.75)]
            .map { CGPoint(x: p.x + $0.x * cos(angle) - $0.y * sin(angle), y: p.y + $0.x * sin(angle) + $0.y * cos(angle)) }
        c.beginPath()
        c.addLines(between: pts)
        c.closePath()
        c.fillPath()
    }

    private static func magnifier(_ c: CGContext, sign: String) {
        c.setLineWidth(0.06)
        c.strokeEllipse(in: CGRect(x: 0.22, y: 0.34, width: 0.42, height: 0.42))
        c.move(to: CGPoint(x: 0.58, y: 0.40)); c.addLine(to: CGPoint(x: 0.78, y: 0.20)); c.strokePath()
        c.setLineWidth(0.05)
        let cx: CGFloat = 0.43, cy: CGFloat = 0.55
        if sign.contains("-") || sign == "±" {
            let dy: CGFloat = sign == "±" ? -0.06 : 0
            c.move(to: CGPoint(x: cx - 0.10, y: cy + dy)); c.addLine(to: CGPoint(x: cx + 0.10, y: cy + dy)); c.strokePath()
        }
        if sign.contains("+") || sign == "±" {
            let dy: CGFloat = sign == "±" ? 0.06 : 0
            c.move(to: CGPoint(x: cx - 0.10, y: cy + dy)); c.addLine(to: CGPoint(x: cx + 0.10, y: cy + dy)); c.strokePath()
            if sign != "±" { c.move(to: CGPoint(x: cx, y: cy - 0.10)); c.addLine(to: CGPoint(x: cx, y: cy + 0.10)); c.strokePath() }
            else { c.move(to: CGPoint(x: cx, y: cy + dy - 0.06)); c.addLine(to: CGPoint(x: cx, y: cy + dy + 0.06)); c.strokePath() }
        }
    }

    private static func draw(_ g: Glyph, _ c: CGContext, fg: CGColor, mono: Bool) {
        switch g {
        case .closeUp:
            let r = frame(c); c.saveGState(); c.clip(to: r.insetBy(dx: 0.03, dy: 0.03))
            person(c, x: 0.5, y: 0.36, s: 1.25); c.restoreGState()
        case .upperBody:
            let r = frame(c); c.saveGState(); c.clip(to: r.insetBy(dx: 0.03, dy: 0.03))
            person(c, x: 0.5, y: 0.40, s: 0.80); c.restoreGState()
        case .group:
            let r = frame(c); c.saveGState(); c.clip(to: r.insetBy(dx: 0.03, dy: 0.03))
            person(c, x: 0.31, y: 0.40, s: 0.42); person(c, x: 0.69, y: 0.40, s: 0.42)
            person(c, x: 0.5, y: 0.44, s: 0.50); c.restoreGState()
        case .desk: // laptop on a desk, seen from above-front
            _ = frame(c)
            c.setLineWidth(0.045)
            c.stroke(CGRect(x: 0.36, y: 0.46, width: 0.28, height: 0.18))
            c.move(to: CGPoint(x: 0.30, y: 0.40)); c.addLine(to: CGPoint(x: 0.70, y: 0.40)); c.strokePath()
            c.move(to: CGPoint(x: 0.22, y: 0.30)); c.addLine(to: CGPoint(x: 0.78, y: 0.30)); c.strokePath()
        case .aiOff:
            _ = frame(c)
            person(c, x: 0.5, y: 0.40, s: 0.80)
            c.setLineWidth(0.06); c.move(to: CGPoint(x: 0.2, y: 0.2)); c.addLine(to: CGPoint(x: 0.8, y: 0.8)); c.strokePath()
        case .manual:
            triangle(c, center: CGPoint(x: 0.5, y: 0.80), size: 0.10, angle: .pi / 2)
            triangle(c, center: CGPoint(x: 0.5, y: 0.20), size: 0.10, angle: -.pi / 2)
            triangle(c, center: CGPoint(x: 0.20, y: 0.5), size: 0.10, angle: .pi)
            triangle(c, center: CGPoint(x: 0.80, y: 0.5), size: 0.10, angle: 0)
            c.fillEllipse(in: CGRect(x: 0.42, y: 0.42, width: 0.16, height: 0.16))
        case .up: triangle(c, center: CGPoint(x: 0.5, y: 0.52), size: 0.26, angle: .pi / 2)
        case .down: triangle(c, center: CGPoint(x: 0.5, y: 0.48), size: 0.26, angle: -.pi / 2)
        case .left: triangle(c, center: CGPoint(x: 0.48, y: 0.5), size: 0.26, angle: .pi)
        case .right: triangle(c, center: CGPoint(x: 0.52, y: 0.5), size: 0.26, angle: 0)
        case .zoomIn: magnifier(c, sign: "+")
        case .zoomOut: magnifier(c, sign: "-")
        case .zoomTapHold: magnifier(c, sign: "±")
        case .center:
            c.setLineWidth(0.05)
            c.strokeEllipse(in: CGRect(x: 0.28, y: 0.28, width: 0.44, height: 0.44))
            for (a, b) in [((0.5, 0.12), (0.5, 0.36)), ((0.5, 0.64), (0.5, 0.88)), ((0.12, 0.5), (0.36, 0.5)), ((0.64, 0.5), (0.88, 0.5))] {
                c.move(to: CGPoint(x: a.0, y: a.1)); c.addLine(to: CGPoint(x: b.0, y: b.1)); c.strokePath()
            }
            c.fillEllipse(in: CGRect(x: 0.46, y: 0.46, width: 0.08, height: 0.08))
        case .hdr, .awb:
            // Text glyph in unit space: draw at a large size then scale down.
            c.saveGState(); c.scaleBy(x: 1.0 / 200, y: 1.0 / 200)
            drawText(c, g == .hdr ? "HDR" : "AWB", in: CGRect(x: 10, y: 50, width: 180, height: 100),
                     maxSize: 90, color: fg)
            c.restoreGState()
        case .warmer, .cooler:
            if mono {
                // Outlined dot with a solid arrow.
                c.setLineWidth(0.06)
                c.strokeEllipse(in: CGRect(x: 0.20, y: 0.20, width: 0.60, height: 0.60))
                triangle(c, center: CGPoint(x: 0.5, y: 0.5), size: 0.16, angle: g == .warmer ? .pi / 2 : -.pi / 2)
                return
            }
            c.setFillColor(g == .warmer ? amber : blue)
            c.fillEllipse(in: CGRect(x: 0.22, y: 0.22, width: 0.56, height: 0.56))
            c.setFillColor(fg)
            triangle(c, center: CGPoint(x: 0.5, y: 0.5), size: 0.16, angle: g == .warmer ? .pi / 2 : -.pi / 2)
        case .brightUp, .brightDown, .brightReset:
            c.fillEllipse(in: CGRect(x: 0.33, y: 0.33, width: 0.34, height: 0.34))
            c.setLineWidth(0.06)
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                c.move(to: CGPoint(x: 0.5 + 0.26 * cos(a), y: 0.5 + 0.26 * sin(a)))
                c.addLine(to: CGPoint(x: 0.5 + 0.38 * cos(a), y: 0.5 + 0.38 * sin(a)))
            }
            c.strokePath()
            if g != .brightReset {
                c.setBlendMode(.clear); c.setLineWidth(0.06)
                c.move(to: CGPoint(x: 0.42, y: 0.5)); c.addLine(to: CGPoint(x: 0.58, y: 0.5))
                if g == .brightUp { c.move(to: CGPoint(x: 0.5, y: 0.42)); c.addLine(to: CGPoint(x: 0.5, y: 0.58)) }
                c.strokePath(); c.setBlendMode(.normal)
            }
        case .camera:
            c.addPath(CGPath(roundedRect: CGRect(x: 0.12, y: 0.30, width: 0.76, height: 0.42), cornerWidth: 0.12, cornerHeight: 0.12, transform: nil))
            c.fillPath()
            c.setBlendMode(.clear)
            c.fillEllipse(in: CGRect(x: 0.36, y: 0.37, width: 0.28, height: 0.28))
            c.setBlendMode(.normal)
            c.fillEllipse(in: CGRect(x: 0.43, y: 0.44, width: 0.14, height: 0.14))
            c.fill(CGRect(x: 0.40, y: 0.16, width: 0.20, height: 0.14))
        }
    }
}
