import SquawkletCore
import SwiftUI

/// The radar in Screaming Firehawks mode: seen from the side, with each plane standing over its spot on the ground.
extension RadarView {
    /// The row above the scope.
    var bar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5 * labelScale) {
                Text(model.sky.overhead.isEmpty ? "Squawklet" : "\(model.sky.overhead.count) overhead")
                    .font(face(18 * labelScale, .semibold)).foregroundStyle(Phosphor.bright).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if model.up != 0 { key("location.north.line.fill", "Put north on top") { model.up = 0 } }
                key(model.mapOn ? "map.fill" : "map", model.mapOn ? "Hide map lines" : "Show map lines", on: model.mapOn) { model.toggleMap() }
                key("airplane.departure", model.airportsOn ? "Hide airports" : "Show airports", on: model.airportsOn) { model.airportsOn.toggle() }
                key("minus.magnifyingglass", "Zoom out") { model.zoomBy(0.8) }
                key("plus.magnifyingglass", "Zoom in") { model.zoomBy(1.25) }
                if let popOut { key("arrow.up.left.and.arrow.down.right", "Open the radar in its own window", popOut) }
            }
            .padding(.horizontal, 12 * labelScale)
            .frame(height: (Self.header - 6) * labelScale)
            Phosphor.line.frame(height: 1)
            Spacer(minLength: 0)
        }
    }

    /// Where something `feet` up would be drawn, straight above a point on the ground.
    private func raised(_ p: CGPoint, _ feet: Double?) -> CGPoint { CGPoint(x: p.x, y: p.y - CGFloat(Tilt.lift(feet))) }

    func drawTiltedDial(_ context: GraphicsContext, sweep: Double?) {
        // The front edge of the disc.
        let thick: CGFloat = 7
        var edge = Path()
        let front = stride(from: 0.0, through: 180, by: 4).map { d -> CGPoint in
            let a = CGFloat(d * .pi / 180)
            return CGPoint(x: center.x + reach * cos(a), y: center.y + reach * squash * sin(a))
        }
        edge.addLines(front + front.reversed().map { CGPoint(x: $0.x, y: $0.y + thick) })
        edge.closeSubpath()
        context.fill(edge, with: .color(Phosphor.green.opacity(0.28)))

        // Drawn as a flat circle and then squashed, so the shading lies on the ground too.
        var flat = context
        flat.translateBy(x: center.x, y: center.y)
        flat.scaleBy(x: 1, y: squash)
        let whole = circle(reach, at: .zero)
        flat.fill(whole, with: .radialGradient(Gradient(colors: [Phosphor.green.opacity(palette.glow), Phosphor.green.opacity(palette.glow * 0.25)]),
                                               center: .zero, startRadius: 0, endRadius: reach))
        if let sweep {
            flat.fill(whole, with: .conicGradient(
                Gradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.8), .init(color: Phosphor.green.opacity(palette.sweep), location: 1)]),
                center: .zero, angle: .degrees(sweep - 90)))
            var hand = Path()
            hand.move(to: center)
            hand.addLine(to: point(miles: model.scale, bearing: sweep + model.up))
            context.stroke(hand, with: .color(Phosphor.green.opacity(0.9)), lineWidth: 1.4)
        }

        var spokes = Path()
        for b in stride(from: 0.0, to: 360, by: 30) { spokes.move(to: center); spokes.addLine(to: point(miles: model.scale, bearing: b)) }
        context.stroke(spokes, with: .color(Phosphor.line), lineWidth: 0.7)
        for i in 1...2 { context.stroke(ground(reach * CGFloat(i) / 3), with: .color(Phosphor.line.opacity(1.8)), lineWidth: 1) }
        if model.scale > model.radius + 0.5 {
            context.stroke(ground(reach * CGFloat(model.radius / model.scale)), with: .color(Phosphor.green.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        context.stroke(ground(reach), with: .color(Phosphor.green), lineWidth: 1.5)
        for (letter, b) in [("N", 0.0), ("E", 90), ("S", 180), ("W", 270)] {
            outlined(context, letter, at: point(miles: model.scale * 0.9, bearing: b), color: Phosphor.bright)
        }
        write(context, "\(Int(model.scale.rounded())) mi", at: CGPoint(x: size.width - 10, y: size.height - 12), color: Phosphor.soft, anchor: .trailing)
        if picture != nil { write(context, "approximate", at: CGPoint(x: 10, y: size.height - 12), color: Phosphor.soft, anchor: .leading) }
        var here = Path()
        here.move(to: CGPoint(x: center.x - 6, y: center.y)); here.addLine(to: CGPoint(x: center.x + 6, y: center.y))
        here.move(to: CGPoint(x: center.x, y: center.y - 3.5)); here.addLine(to: CGPoint(x: center.x, y: center.y + 3.5))
        context.stroke(here, with: .color(Phosphor.bright), lineWidth: 1.8)
    }

    func drawTiltedPlanes(_ context: GraphicsContext, time: Date, sweep: Double?) {
        guard let home = picture?.home ?? model.home else { return }
        let sky = picture?.sky ?? model.sky, chosen = picture == nil ? model.chosen?.id : picture?.chosen
        // The far side first, so nearer planes are drawn over it.
        let list = sky.onScope(model.scale).map { Contact($0.aircraft, home: home, at: time) }
            .sorted { point(miles: $0.miles, bearing: $0.bearing).y < point(miles: $1.miles, bearing: $1.bearing).y }
        var names: [(contact: Contact, at: CGPoint, color: Color, chosen: Bool, left: Bool)] = []

        for contact in list {
            let feet = contact.aircraft.altitudeFeet, isChosen = contact.id == chosen, overhead = contact.miles <= model.radius
            let base = point(miles: min(contact.miles, model.scale), bearing: contact.bearing), at = raised(base, feet)
            let color = contact.aircraft.alert != nil ? Phosphor.red : isChosen ? Phosphor.pick : Phosphor.plane.opacity(overhead ? 1 : palette.distant)
            // Seconds since the sweep last crossed this plane.
            let age = sweep.map { Geo.wrap($0 - (contact.bearing - model.up)) / 360 * Self.turn }
            let glow = age.map { palette.faded + (1 - palette.faded) * exp(-$0 * 1.2) } ?? 1

            let trail = (model.trails[contact.id] ?? []).filter { Geo.miles(home, $0) <= model.scale * 1.05 }
            for (i, old) in trail.enumerated() {
                let dot = raised(point(miles: Geo.miles(home, old), bearing: Geo.bearing(home, old)), feet)
                guard hypot(dot.x - at.x, dot.y - at.y) > 11 else { continue }
                context.fill(circle(1.1, at: dot), with: .color(color.opacity(0.15 + 0.55 * Double(i + 1) / Double(trail.count))))
            }
            if let age, age < 1.3 {
                let r = CGFloat(7 + age * 13)
                context.stroke(Path(ellipseIn: CGRect(x: base.x - r, y: base.y - r * squash, width: 2 * r, height: 2 * r * squash)),
                               with: .color(color.opacity(0.7 * (1 - age / 1.3))), lineWidth: 1)
            }
            if isChosen, base.y - at.y > 12 {
                var beam = Path()
                beam.addLines([CGPoint(x: base.x - 9, y: base.y), CGPoint(x: at.x, y: at.y), CGPoint(x: base.x + 9, y: base.y)])
                beam.closeSubpath()
                context.fill(beam, with: .color(color.opacity(0.22)))
            }
            let foot = Path(ellipseIn: CGRect(x: base.x - 7, y: base.y - 2.8, width: 14, height: 5.6))
            context.fill(foot, with: .color(color.opacity(0.25)))
            context.stroke(foot, with: .color(color), lineWidth: 1)
            // A line up to it, with a mark every 10,000 feet.
            var stem = Path(), marks = Path()
            if base.y - at.y > 5 { stem.move(to: base); stem.addLine(to: CGPoint(x: at.x, y: at.y + 5)) }
            for mark in stride(from: 10_000.0, to: min(feet ?? 0, Tilt.ceiling) - 1500, by: 10_000) {
                let p = raised(base, mark)
                marks.move(to: CGPoint(x: p.x - 3, y: p.y)); marks.addLine(to: CGPoint(x: p.x + 3, y: p.y))
            }
            context.stroke(stem, with: .color(color.opacity(isChosen ? 1 : 0.8)), style: StrokeStyle(lineWidth: isChosen ? 1.6 : 1.1, dash: isChosen ? [] : [3, 3]))
            context.stroke(marks, with: .color(color), lineWidth: 1.3)

            var lit = context
            lit.addFilter(.shadow(color: color.opacity(0.9 * glow), radius: 2 + 4 * glow))
            let heading = (contact.aircraft.track ?? 0) - model.up, grow: CGFloat = isChosen ? 1.35 : 1.2
            lit.fill(PlaneShape.path(PlaneKind(contact.aircraft), heading: heading, at: .zero)
                .applying(CGAffineTransform(translationX: at.x, y: at.y).scaledBy(x: grow, y: grow * 0.63)), with: .color(color.opacity(glow)))

            // A crowded, zoomed-out scope only names what's overhead or chosen.
            guard overhead || isChosen || list.count <= 8 else { continue }
            // Ahead of the plane, so its trail doesn't run through the name.
            let east = sin(heading * .pi / 180), left = abs(east) > 0.3 ? east < 0 : at.x > center.x + 50
            names.append((contact, at, color.opacity(max(glow, 0.85)), isChosen, left))
        }

        // The chosen plane gets the first pick of a free place for its name.
        var taken: [CGRect] = list.map { let p = spot($0); return CGRect(x: p.x - 10, y: p.y - 7, width: 20, height: 14) }
        for (_, sat) in picture?.stations ?? model.stationsAbove {
            let p = place(sat)
            taken.append(CGRect(x: p.x - 14, y: p.y - 20, width: 28, height: 28))
        }
        for name in names.sorted(by: { $0.chosen && !$1.chosen }) {
            let height = name.contact.aircraft.altitudeFeet.map { Int(($0 / 100).rounded() * 100).formatted() + (name.chosen ? " ft" : "") }
            let code = model.flight(name.contact).number, wide = CGFloat(max(code.count, height?.count ?? 0)) * 5.6 + 4
            let places: [(CGPoint, UnitPoint, CGRect)] = [
                (CGPoint(x: name.at.x + 15, y: name.at.y), .leading, CGRect(x: name.at.x + 14, y: name.at.y - 13, width: wide, height: 26)),
                (CGPoint(x: name.at.x - 15, y: name.at.y), .trailing, CGRect(x: name.at.x - 14 - wide, y: name.at.y - 13, width: wide, height: 26)),
                (CGPoint(x: name.at.x, y: name.at.y - 22), .center, CGRect(x: name.at.x - wide / 2, y: name.at.y - 35, width: wide, height: 26)),
            ]
            let field = CGRect(x: 2, y: top + 2, width: size.width - 4, height: size.height - top - 4)
            let inOrder = name.left ? [places[1], places[0], places[2]] : places
            guard let free = inOrder.first(where: { p in field.contains(p.2) && !taken.contains { $0.intersects(p.2) } }) ?? (name.chosen ? places[name.at.x > center.x ? 1 : 0] : nil) else { continue }
            taken.append(free.2)
            outlined(context, code, at: CGPoint(x: free.0.x, y: free.0.y - 6), color: name.color, anchor: free.1, bold: true)
            if let height { outlined(context, height, at: CGPoint(x: free.0.x, y: free.0.y + 6), color: Phosphor.bright, anchor: free.1) }
        }
    }

    /// Text over lines, with the screen colour behind it so it stays readable.
    private func outlined(_ context: GraphicsContext, _ s: String, at p: CGPoint, color: Color, anchor: UnitPoint = .center, bold: Bool = false) {
        var c = context
        c.addFilter(.shadow(color: Phosphor.screen, radius: 1.5))
        c.addFilter(.shadow(color: Phosphor.screen, radius: 1.5))
        write(c, s, at: p, color: color, anchor: anchor, bold: bold)
    }
}
