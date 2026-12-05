import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// All plugin artwork is drawn in code (no third-party or SF Symbol assets),
/// both for the static manifest PNGs and for live key images.
enum Glyph: CaseIterable {
    case closeUp, upperBody, group, aiOff, manual
    case up, down, left, right
    case zoomIn, zoomOut, zoomTapHold, center, camera
}

enum Icons {
    static let keyBackground = CGColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1)
    static let aiBackground = CGColor(red: 0.13, green: 0.36, blue: 0.85, alpha: 1)
    static let manualBackground = CGColor(red: 0.85, green: 0.45, blue: 0.10, alpha: 1)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let dim = CGColor(red: 1, green: 1, blue: 1, alpha: 0.45)

    /// Square PNG. `background` nil = transparent (action-list icons).
    static func png(_ glyph: Glyph, size: Int, background: CGColor?, foreground: CGColor = white) -> Data {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = CGFloat(size)
        if let bg = background {
            ctx.setFillColor(bg)
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
        }
        ctx.scaleBy(x: s, y: s) // draw in unit space, y up
        ctx.setFillColor(foreground)
        ctx.setStrokeColor(foreground)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        draw(glyph, ctx)

        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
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

    private static func draw(_ g: Glyph, _ c: CGContext) {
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
