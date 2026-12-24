import SquawkletCore
import SwiftUI

enum Phosphor {
    static let bright = Color(red: 0.84, green: 1.0, blue: 0.89)
    static let green = Color(red: 0.30, green: 1.0, blue: 0.53)
    static let soft = Color(red: 0.52, green: 0.79, blue: 0.61)
    static let line = Color(red: 0.30, green: 1.0, blue: 0.53).opacity(0.22)
    static let tile = Color(red: 0.30, green: 1.0, blue: 0.53).opacity(0.13)
    static let amber = Color(red: 1.0, green: 0.78, blue: 0.33)
    static let red = Color(red: 1.0, green: 0.36, blue: 0.32)
    static let screen = Color(red: 0.016, green: 0.055, blue: 0.035)
}

/// A radar scope: a sweep goes round every few seconds, and each plane flares as it passes, then fades.
struct RadarView: View {
    @ObservedObject var model: AppModel
    var running: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let size = CGSize(width: 340, height: 244)
    private static let reach: CGFloat = 104
    private static let turn = 5.0

    var body: some View {
        Group {
            if reduceMotion {
                TimelineView(.periodic(from: .now, by: 1)) { scope(at: $0.date, still: true) }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { scope(at: $0.date, still: false) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .contentShape(Rectangle())
        .onTapGesture { point in pick(point) }
        .accessibilityElement()
        .accessibilityLabel("Radar: \(model.sky.overhead.count) planes within \(Int(model.radius)) miles")
    }

    private var center: CGPoint { CGPoint(x: Self.size.width / 2, y: Self.size.height / 2) }

    private func point(miles: Double, bearing: Double) -> CGPoint {
        let r = CGFloat(miles / model.radius) * Self.reach, a = CGFloat(bearing * .pi / 180)
        return CGPoint(x: center.x + r * sin(a), y: center.y - r * cos(a))
    }

    private func pick(_ tap: CGPoint) {
        let near = model.sky.overhead.map { c -> (String, CGFloat) in
            let p = point(miles: c.miles, bearing: c.bearing)
            return (c.id, hypot(p.x - tap.x, p.y - tap.y))
        }.min { $0.1 < $1.1 }
        if let near, near.1 < 26 { model.selected = near.0 }
    }

    private func scope(at time: Date, still: Bool) -> some View {
        Canvas { context, _ in
            let sweep = Geo.wrap(time.timeIntervalSinceReferenceDate / Self.turn * 360)
            drawDial(context, sweep: still ? nil : sweep)
            drawPlanes(context, time: time, sweep: still ? nil : sweep)
            drawTroubleAndStations(context, time: time, still: still)
            drawSanta(context, time: time)
            // Scan lines, very faint.
            var lines = Path()
            for y in stride(from: 0.5, to: Self.size.height, by: 3) {
                lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: Self.size.width, y: y))
            }
            context.stroke(lines, with: .color(.black.opacity(0.22)), lineWidth: 1)
        }
    }

    private func circle(_ r: CGFloat, at c: CGPoint? = nil) -> Path {
        let c = c ?? center
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private func drawDial(_ context: GraphicsContext, sweep: Double?) {
        context.fill(circle(Self.reach), with: .radialGradient(
            Gradient(colors: [Phosphor.green.opacity(0.13), Phosphor.green.opacity(0.03)]), center: center, startRadius: 0, endRadius: Self.reach))
        if let sweep {
            context.fill(circle(Self.reach), with: .conicGradient(
                Gradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.7),
                                 .init(color: Phosphor.green.opacity(0.10), location: 0.88), .init(color: Phosphor.green.opacity(0.42), location: 1)]),
                center: center, angle: .degrees(sweep - 90)))
            var hand = Path()
            hand.move(to: center)
            hand.addLine(to: point(miles: model.radius, bearing: sweep))
            context.stroke(hand, with: .color(Phosphor.green.opacity(0.9)), lineWidth: 1.2)
        }
        for i in 1...3 { context.stroke(circle(Self.reach * CGFloat(i) / 3), with: .color(Phosphor.line.opacity(i == 3 ? 2 : 1)), lineWidth: 1) }
        var cross = Path(), ticks = Path()
        for b in stride(from: 0.0, to: 360, by: 90) { cross.move(to: center); cross.addLine(to: point(miles: model.radius, bearing: b)) }
        for b in stride(from: 0.0, to: 360, by: 10) {
            let long = b.truncatingRemainder(dividingBy: 30) == 0
            ticks.move(to: point(miles: model.radius, bearing: b))
            ticks.addLine(to: point(miles: model.radius * (long ? 1.05 : 1.025), bearing: b))
        }
        context.stroke(cross, with: .color(Phosphor.line.opacity(0.6)), lineWidth: 0.5)
        context.stroke(ticks, with: .color(Phosphor.green.opacity(0.5)), lineWidth: 1)
        for (letter, b) in [("N", 0.0), ("E", 90), ("S", 180), ("W", 270)] {
            write(context, letter, at: point(miles: model.radius * 1.115, bearing: b), color: Phosphor.soft)
        }
        write(context, "\(Int(model.radius)) mi", at: CGPoint(x: center.x + 98, y: center.y + 92), color: Phosphor.soft)
        context.fill(circle(2.5), with: .color(Phosphor.bright))
    }

    private func drawPlanes(_ context: GraphicsContext, time: Date, sweep: Double?) {
        guard let home = model.home else { return }
        let chosen = model.chosen?.id
        var clipped = context
        clipped.clip(to: circle(Self.reach))
        for old in model.sky.overhead {
            let contact = Contact(old.aircraft, home: home, at: time)
            let at = point(miles: min(contact.miles, model.radius), bearing: contact.bearing)
            let isChosen = contact.id == chosen
            let color = contact.aircraft.alert != nil ? Phosphor.red : isChosen ? Phosphor.amber : Phosphor.green
            // Seconds since the sweep last crossed this plane.
            let age = sweep.map { Geo.wrap($0 - contact.bearing) / 360 * Self.turn }
            let glow = age.map { 0.62 + 0.38 * exp(-$0 * 1.2) } ?? 1

            let trail = (model.trails[contact.id] ?? []).map { point(miles: Geo.miles(home, $0), bearing: Geo.bearing(home, $0)) }
            for (i, dot) in trail.enumerated() where hypot(dot.x - at.x, dot.y - at.y) > 11 {
                clipped.fill(circle(1.1, at: dot), with: .color(color.opacity(0.15 + 0.55 * Double(i + 1) / Double(trail.count))))
            }
            if let age, age < 1.3 {
                context.stroke(circle(9 + age * 13, at: at), with: .color(color.opacity(0.6 * (1 - age / 1.3))), lineWidth: 1)
            }
            var lit = context
            lit.addFilter(.shadow(color: color.opacity(0.9 * glow), radius: 2 + 4 * glow))
            lit.fill(PlaneShape.path(small: Flight.isSmall(contact.aircraft), heading: contact.aircraft.track ?? 0, at: at),
                     with: .color(color.opacity(glow)))
            if isChosen { context.stroke(brackets(at), with: .color(color), lineWidth: 1.2) }

            let left = at.x > center.x + 50
            let level = contact.aircraft.altitudeFeet.map { String(format: "%03d", Int(max(0, $0) / 100)) }
            let anchor: UnitPoint = left ? .trailing : .leading, x = at.x + (left ? -16 : 16)
            write(context, model.flight(contact).code, at: CGPoint(x: x, y: at.y - 6), color: color.opacity(max(glow, 0.85)), anchor: anchor, bold: true)
            if let level { write(context, level, at: CGPoint(x: x, y: at.y + 6), color: Phosphor.soft, anchor: anchor) }
        }
        // Planes on their way sit just inside the rim, pointing in.
        for next in model.sky.approaching.prefix(3) {
            let contact = Contact(next.contact.aircraft, home: home, at: time)
            let at = point(miles: model.radius * 0.9, bearing: contact.bearing)
            let blink = sweep == nil || time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) < 0.8
            var arrow = Path()
            arrow.move(to: CGPoint(x: 0, y: -5)); arrow.addLine(to: CGPoint(x: 4, y: 4)); arrow.addLine(to: CGPoint(x: -4, y: 4)); arrow.closeSubpath()
            let turned = arrow.applying(CGAffineTransform(translationX: at.x, y: at.y).rotated(by: (contact.aircraft.track ?? 0) * .pi / 180))
            context.fill(turned, with: .color(Phosphor.green.opacity(blink ? 0.9 : 0.3)))
        }
    }

    private func drawTroubleAndStations(_ context: GraphicsContext, time: Date, still: Bool) {
        let pulse = still ? 0.5 : time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
        for contact in model.sky.emergencies {
            // Beyond the radius it sits on the rim, in the right direction.
            let at = point(miles: min(contact.miles, model.radius), bearing: contact.bearing)
            context.stroke(circle(10 + 10 * pulse, at: at), with: .color(Phosphor.red.opacity(1 - pulse * 0.8)), lineWidth: 1.5)
            if contact.miles > model.radius {
                context.fill(PlaneShape.path(small: Flight.isSmall(contact.aircraft), heading: contact.aircraft.track ?? 0, at: at), with: .color(Phosphor.red))
            }
        }
        // Stations are hundreds of miles up, so they're placed by height in the sky: straight up is the middle.
        for (station, sat) in model.stationsAbove {
            let at = point(miles: model.radius * (90 - sat.elevation) / 90, bearing: sat.bearing)
            context.fill(PlaneShape.station(at: at, scale: 0.9), with: .color(Phosphor.bright.opacity(sat.visible ? 1 : 0.55)))
            write(context, station.name, at: CGPoint(x: at.x, y: at.y - 13), color: Phosphor.bright, bold: true)
        }
    }

    /// Side view: a sleigh behind four pairs of reindeer, the leader with a red nose.
    private func drawSanta(_ context: GraphicsContext, time: Date) {
        guard let spot = Santa.position(at: time) else { return }
        var c = context
        c.clip(to: circle(Self.reach))
        c.translateBy(x: center.x + CGFloat(spot.x) * Self.reach, y: center.y + CGFloat(spot.y) * Self.reach)
        c.addFilter(.shadow(color: Phosphor.bright.opacity(0.8), radius: 3))

        var sleigh = Path()
        sleigh.move(to: CGPoint(x: -30, y: -5))
        sleigh.addQuadCurve(to: CGPoint(x: -15, y: 1), control: CGPoint(x: -28, y: 3))
        sleigh.addLine(to: CGPoint(x: -15, y: -3))
        sleigh.addLine(to: CGPoint(x: -21, y: -2))
        sleigh.closeSubpath()
        sleigh.addEllipse(in: CGRect(x: -24, y: -9, width: 6, height: 6))
        sleigh.addEllipse(in: CGRect(x: -29, y: -10, width: 7, height: 7))
        c.fill(sleigh, with: .color(Phosphor.bright))

        var lines = Path()
        lines.move(to: CGPoint(x: -31, y: 4))
        lines.addLine(to: CGPoint(x: -16, y: 4))
        lines.addQuadCurve(to: CGPoint(x: -13, y: 1), control: CGPoint(x: -13, y: 4))
        lines.move(to: CGPoint(x: -15, y: -1))
        lines.addLine(to: CGPoint(x: 24, y: -1))
        c.stroke(lines, with: .color(Phosphor.bright), lineWidth: 0.8)

        let step = CGFloat(sin(time.timeIntervalSinceReferenceDate * 9))
        for i in 0..<4 {
            let x = CGFloat(i) * 10 - 9, lift: CGFloat = i % 2 == 0 ? step : -step
            var deer = Path()
            deer.addEllipse(in: CGRect(x: x, y: -3 + lift, width: 6, height: 3.4))
            deer.addEllipse(in: CGRect(x: x + 4.6, y: -6 + lift, width: 3, height: 2.6))
            c.fill(deer, with: .color(Phosphor.bright))
            var limbs = Path()
            limbs.move(to: CGPoint(x: x + 1.5, y: lift)); limbs.addLine(to: CGPoint(x: x - 0.5 * step, y: 3 + lift))
            limbs.move(to: CGPoint(x: x + 4.5, y: lift)); limbs.addLine(to: CGPoint(x: x + 6 + 0.5 * step, y: 3 + lift))
            limbs.move(to: CGPoint(x: x + 5.5, y: -5.5 + lift)); limbs.addLine(to: CGPoint(x: x + 4.5, y: -9 + lift))
            limbs.move(to: CGPoint(x: x + 5, y: -7.5 + lift)); limbs.addLine(to: CGPoint(x: x + 7, y: -8.5 + lift))
            c.stroke(limbs, with: .color(Phosphor.bright), lineWidth: 0.8)
            if i == 3 { c.fill(circle(1.6, at: CGPoint(x: x + 8, y: -4.6 + lift)), with: .color(Phosphor.red)) }
        }
        write(c, "SANTA", at: CGPoint(x: -4, y: 11), color: Phosphor.bright, bold: true)
    }

    private func brackets(_ c: CGPoint) -> Path {
        var p = Path()
        let r: CGFloat = 13, arm: CGFloat = 5
        for sx in [-1.0, 1.0] {
            for sy in [-1.0, 1.0] {
                p.move(to: CGPoint(x: c.x + sx * (r - arm), y: c.y + sy * r))
                p.addLine(to: CGPoint(x: c.x + sx * r, y: c.y + sy * r))
                p.addLine(to: CGPoint(x: c.x + sx * r, y: c.y + sy * (r - arm)))
            }
        }
        return p
    }

    private func write(_ context: GraphicsContext, _ s: String, at p: CGPoint, color: Color, anchor: UnitPoint = .center, bold: Bool = false) {
        context.draw(Text(s).font(.system(size: 10.5, weight: bold ? .bold : .medium, design: .monospaced)).foregroundColor(color), at: p, anchor: anchor)
    }
}
