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

    /// A space station: a body between two pairs of solar panels.
    static func station(at center: CGPoint, scale: CGFloat = 1) -> Path {
        var p = Path()
        p.addRect(CGRect(x: -9, y: -0.8, width: 18, height: 1.6))
        p.addRect(CGRect(x: -2, y: -2.5, width: 4, height: 5))
        for x in [-8.5, -5.2, 2.8, 6.1] { p.addRect(CGRect(x: x, y: -6.5, width: 2.4, height: 13)) }
        return p.applying(CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: scale, y: scale))
    }

    static func path(small: Bool, heading: Double, at center: CGPoint, scale: CGFloat = 1) -> Path {
        (small ? Self.small : jet).applying(
            CGAffineTransform(translationX: center.x, y: center.y).rotated(by: heading * .pi / 180).scaledBy(x: scale, y: scale))
    }
}
