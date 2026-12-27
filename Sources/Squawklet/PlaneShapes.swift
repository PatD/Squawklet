import SquawkletCore
import SwiftUI

/// Planes seen from above, nose up, centred on zero and about 18 points across.
enum PlaneShape {
    static let jet = path(nose: 9, [(1.4, -6.5), (1.4, -2.6), (9, 2.2), (9, 4), (1.4, 1.6), (1.1, 6), (3.4, 7.8), (3.4, 9), (0, 8)])
    static let small = path(nose: 7.5, [(1.3, -5.8), (1.3, -3.2), (9, -2.9), (9, -0.5), (1.2, 0.1), (0.8, 4.8), (3.4, 5.4), (3.4, 7), (0, 6.7)])

    private static func path(nose: CGFloat, _ right: [(CGFloat, CGFloat)]) -> Path {
        var p = Path()
        let first = right[0]
        p.move(to: CGPoint(x: 0, y: -nose))
        p.addQuadCurve(to: CGPoint(x: first.0, y: first.1), control: CGPoint(x: first.0, y: -nose))
        for (x, y) in right.dropFirst() { p.addLine(to: CGPoint(x: x, y: y)) }
        for (x, y) in right.dropLast().reversed() { p.addLine(to: CGPoint(x: -x, y: y)) }
        p.addQuadCurve(to: CGPoint(x: 0, y: -nose), control: CGPoint(x: -first.0, y: -nose))
        p.closeSubpath()
        return p
    }

    /// A hawk with flames for feathers, for the menu bar in Screaming Firehawks mode.
    static let hawk: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -7.6))
        // Down one side and back up the other: x, y, then the bend on the way there.
        let right: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (1.8, -4.2, 2.1, -7.2), (9.8, -8.2, 6, -4.4), (8.3, -3, 10, -4.6), (9.4, -2.8, 8.8, -2.9), (6.6, 0.2, 8.6, -0.6), (7.6, 0.8, 7.1, 0.5),
            (2, 2.2, 5.8, 2.6), (3.8, 5.4, 2, 4), (3.4, 9, 3.6, 7.2), (1.5, 6.6, 2, 7.4), (0, 9.8, 0.75, 8.2)]
        for (x, y, bx, by) in right { p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: bx, y: by)) }
        for i in right.indices.reversed() {
            let end = i == 0 ? (0, -7.6) : (-right[i - 1].0, right[i - 1].1)
            p.addQuadCurve(to: CGPoint(x: end.0, y: end.1), control: CGPoint(x: -right[i].2, y: right[i].3))
        }
        p.closeSubpath()
        return p
    }()

    /// A space station: a body between two pairs of solar panels.
    static func station(at center: CGPoint, scale: CGFloat = 1) -> Path {
        var p = Path()
        p.addRect(CGRect(x: -9, y: -0.8, width: 18, height: 1.6))
        p.addRect(CGRect(x: -2, y: -2.5, width: 4, height: 5))
        for x in [-8.5, -5.2, 2.8, 6.1] { p.addRect(CGRect(x: x, y: -6.5, width: 2.4, height: 13)) }
        return p.applying(CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: scale, y: scale))
    }

    static let jumbo: Path = {
        var p = PlaneShape.path(nose: 9.5, [(2, -6.5), (2, -2.8), (11, 3), (11, 5), (2, 2), (1.5, 6), (4.6, 8), (4.6, 9.6), (0, 8.6)])
        for x in [-7.6, -4.6, 3.4, 6.4] { p.addRect(CGRect(x: x, y: -0.8 + abs(x) * 0.25, width: 1.2, height: 2.8)) }
        return p
    }()
    static let fighter = path(nose: 10, [(1.3, -5), (2, -1.5), (7.5, 4.5), (7.5, 6), (2.2, 5), (2, 7), (4.5, 9), (0, 8)])
    static let glider = path(nose: 7, [(0.9, -5), (0.9, -2.4), (13, -1.8), (13, -0.6), (0.8, 0), (0.5, 6), (3.6, 6.6), (3.6, 7.8), (0, 7.6)])
    /// Body, tail boom and tail rotor under a four-bladed rotor.
    static let helicopter: Path = {
        var p = Path()
        p.addEllipse(in: CGRect(x: -2.8, y: -5.5, width: 5.6, height: 8.5))
        p.addRect(CGRect(x: -0.7, y: 2, width: 1.4, height: 7.5))
        p.addRect(CGRect(x: -2.8, y: 8, width: 5.6, height: 1.4))
        for turn in [45.0, -45.0] {
            p.addPath(Path(CGRect(x: -9.5, y: -0.6, width: 19, height: 1.2))
                .applying(CGAffineTransform(translationX: 0, y: -1.5).rotated(by: turn * .pi / 180)))
        }
        return p
    }()

    static func path(_ kind: PlaneKind, heading: Double, at center: CGPoint) -> Path {
        let shape: Path
        switch kind {
        case .jet: shape = jet
        case .small: shape = small
        case .jumbo: shape = jumbo
        case .helicopter: shape = helicopter
        case .military: shape = fighter
        case .glider: shape = glider
        }
        return shape.applying(CGAffineTransform(translationX: center.x, y: center.y).rotated(by: heading * .pi / 180))
    }

    static func path(small: Bool, heading: Double, at center: CGPoint, scale: CGFloat = 1) -> Path {
        (small ? Self.small : jet).applying(
            CGAffineTransform(translationX: center.x, y: center.y).rotated(by: heading * .pi / 180).scaledBy(x: scale, y: scale))
    }
}
