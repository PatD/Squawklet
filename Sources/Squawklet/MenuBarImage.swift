import AppKit
import SwiftUI

/// Draws the whole menu bar item as one template image, so macOS tints it like its neighbours.
enum MenuBarImage {
    enum Content: Equatable {
        case setup, quiet, offline, paused
        case emergency(String)
        case plane(String, second: String?, more: Int, heading: Double, small: Bool)

        /// Headings in 15° steps, so the item isn't redrawn for every wobble.
        var settled: Content {
            guard case let .plane(a, b, more, heading, small) = self else { return self }
            return .plane(a, second: b, more: more, heading: (heading / 15).rounded() * 15, small: small)
        }
    }

    /// `hawk` puts a fire hawk in place of the plane. It stays upright, because turned it's hard to make out this small.
    static func draw(_ content: Content, hawk: Bool = false) -> NSImage {
        let height: CGFloat = 18
        var pieces: [(NSAttributedString, CGPoint)] = []
        var width: CGFloat = 18, alpha: CGFloat = 1, heading = 45.0, small = false, struck = false

        func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ alpha: CGFloat = 1) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                                                       .foregroundColor: NSColor.black.withAlphaComponent(alpha)])
        }
        func centered(_ s: NSAttributedString) {
            pieces.append((s, CGPoint(x: width + 4, y: (height - s.size().height) / 2)))
            width += 4 + ceil(s.size().width)
        }

        var trouble = false
        switch content {
        case let .emergency(code):
            trouble = true
            centered(text("! " + code, 13, .bold))
        case .setup: centered(text("Set up", 13, .medium))
        case .quiet: alpha = 0.55
        case .offline: alpha = 0.55; struck = true
        case .paused:
            alpha = 0.4
            // Two bars, so it can't be taken for a quiet sky.
            centered(text("❙❙", 9, .bold, 0.4))
        case let .plane(first, second, more, h, s):
            heading = h; small = s
            if let second {
                let a = text(first, 10, .semibold), b = text(second, 10, .medium, 0.85)
                pieces += [(a, CGPoint(x: width + 4, y: 8)), (b, CGPoint(x: width + 4, y: -1.6))]
                width += 4 + ceil(max(a.size().width, b.size().width))
            } else {
                centered(text(first, 13, .medium))
            }
            if more > 0 { centered(text("+\(more)", 10, .semibold, 0.75)) }
        }

        // Colour is the point of an emergency, so that one isn't a template image.
        if trouble {
            pieces = pieces.map { string, point in
                let red = NSMutableAttributedString(attributedString: string)
                red.addAttribute(.foregroundColor, value: NSColor.systemRed, range: NSRange(location: 0, length: red.length))
                return (red, point)
            }
        }
        let ink = trouble ? NSColor.systemRed : NSColor.black.withAlphaComponent(alpha)

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.saveGState()
            cg.translateBy(x: 0, y: height)
            cg.scaleBy(x: 1, y: -1)
            cg.setFillColor(ink.cgColor)
            let shape = hawk ? PlaneShape.hawk.applying(CGAffineTransform(translationX: 9, y: 8.2).scaledBy(x: 0.9, y: 0.9))
                : PlaneShape.path(small: small, heading: heading, at: CGPoint(x: 9, y: 9), scale: 0.88)
            cg.addPath(shape.cgPath)
            cg.fillPath()
            if struck {
                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineWidth(1.6)
                cg.setLineCap(.round)
                cg.move(to: CGPoint(x: 2.5, y: 2.5))
                cg.addLine(to: CGPoint(x: 15.5, y: 15.5))
                cg.strokePath()
            }
            cg.restoreGState()
            for (string, point) in pieces { string.draw(at: point) }
            return true
        }
        image.isTemplate = !trouble
        return image
    }
}
