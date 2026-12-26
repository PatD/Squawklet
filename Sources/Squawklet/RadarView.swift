import SquawkletCore
import SwiftUI

/// A radar scope: a sweep goes round every few seconds, and each plane flares as it passes, then fades.
struct RadarView: View {
    @ObservedObject var model: AppModel
    var running: Bool
    /// 1 in the panel; larger in the radar window.
    var magnify: CGFloat = 1
    /// Set for a picture to share: no buttons, no map or airports, and everything placed from the middle
    /// of the area home is in, because the map or real planes at true distances would show where home is.
    var picture: SharedRadar?
    var popOut: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var pinchStart: Double?
    @ViewState private var dragStart: Double?
    /// Where the pointer is on the scope, and the button it's on, so each can say what it is.
    @ViewState private var pointer: CGPoint?
    @ViewState private var button: String?
    static var size: CGSize { CGSize(width: 340, height: Phosphor.palette.firehawks ? header + 262 : 244) }
    static let turn = 5.0
    /// Screaming Firehawks mode has a row above the scope for its buttons. A picture to share has none.
    static let header: CGFloat = 44
    var tilted: Bool { Phosphor.palette.firehawks }
    var top: CGFloat { tilted && picture == nil ? Self.header : 0 }
    var size: CGSize { CGSize(width: Self.size.width, height: Self.size.height - (tilted ? Self.header - top : 0)) }
    var reach: CGFloat { tilted ? CGFloat(Tilt.reach) : 104 }
    var squash: CGFloat { tilted ? CGFloat(Tilt.squash) : 1 }

    var body: some View {
        Group {
            if picture != nil {
                scope(at: Date(), still: true)
            } else if reduceMotion {
                TimelineView(.periodic(from: .now, by: 1)) { scope(at: $0.date, still: true) }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { scope(at: $0.date, still: false) }
            }
        }
        .frame(width: size.width * magnify, height: size.height * magnify)
        .contentShape(Rectangle())
        .onTapGesture { point in pick(CGPoint(x: point.x / magnify, y: point.y / magnify)) }
        .gesture(DragGesture(minimumDistance: 8)
            .onChanged { drag in
                // Dragging around the middle turns the scope to match the view from your window.
                let start = dragStart ?? model.up
                dragStart = start
                func angle(_ p: CGPoint) -> Double { atan2(Double(p.x / magnify - center.x), Double((center.y - p.y / magnify) / squash)) * 180 / .pi }
                model.up = Geo.wrap(start - (angle(drag.location) - angle(drag.startLocation))).rounded()
            }
            .onEnded { _ in dragStart = nil })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { pinch in
                let start = pinchStart ?? model.scale
                pinchStart = start
                model.zoom = Zoom.apply(start, factor: Double(pinch.magnification))
            }
            .onEnded { _ in pinchStart = nil })
        .accessibilityHidden(true)
        .overlay { if picture == nil, !model.drawingSnapshot { spokenSymbols } }
        .background { if picture == nil, !model.drawingSnapshot { InputCatcher(zoom: { model.zoomBy($0) }, step: { model.step($0) }, clear: { model.clearSelection() }) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Radar: \(model.sky.overhead.count) planes within \(Int(model.radius)) miles, showing \(Int(model.scale)) miles")
        .overlay { if picture == nil { controls } }
        .onContinuousHover { phase in
            if case .active(let at) = phase, picture == nil { pointer = CGPoint(x: at.x / magnify, y: at.y / magnify) } else { pointer = nil }
        }
        .overlay { hint }
    }

    // MARK: What's under the pointer

    /// Buttons and labels grow with the text size, and a little with the radar window.
    var labelScale: CGFloat { max(pt(1), min(sqrt(magnify), 2)) }

    /// Our own labels, because system tooltips don't reliably appear in a menu bar panel.
    @ViewBuilder private var hint: some View {
        let width = size.width * magnify, height = size.height * magnify, s = labelScale
        if let button {
            // Just inside the row of buttons it belongs to, on the same side.
            label(button).padding(.horizontal, 8).padding(.vertical, 12 + 22 * s)
                .frame(width: width, height: height, alignment: Self.corner(button))
        } else if let pointer, let found = thing(at: pointer) {
            // Above the symbol, or below it near the top, and kept inside the sides.
            let x = min(max(found.at.x * magnify, 110 * s), width - 110 * s)
            let gap = 12 * magnify + 18 * s, y = found.at.y * magnify + (found.at.y < top + 50 ? gap : -gap)
            label(found.text).frame(width: 220 * s).position(x: x, y: y).frame(width: width, height: height)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(face(11 * labelScale, .medium)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Phosphor.bright)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Phosphor.screen.opacity(0.94), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Phosphor.green.opacity(0.5)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private static func corner(_ button: String) -> Alignment {
        if Phosphor.palette.firehawks { return .topTrailing }
        if button.hasPrefix("Zoom") { return .bottomLeading }
        return button.hasPrefix("Open") ? .topTrailing : .topLeading
    }

    /// Something on the scope that can be pointed at, or read out by VoiceOver.
    private struct Symbol: Identifiable {
        var id: String, at: CGPoint, text: String, spoken: String
        /// How close the pointer has to be.
        var within: CGFloat
        var chosen = false
        var choose: (() -> Void)?
    }

    /// Planes first, so they win a tie with an airport underneath and are read out before it.
    private var symbols: [Symbol] {
        guard let home = model.home else { return [] }
        var found: [Symbol] = []
        func add(_ contact: Contact, at: CGPoint, before: String = "", text: String, within: CGFloat = 14) {
            found.append(Symbol(id: "plane " + contact.id, at: at, text: text, spoken: before + Spoken.plane(contact, title: model.flight(contact).title), within: within,
                                chosen: contact.id == model.chosen?.id, choose: { model.selected = contact.id }))
        }
        for contact in model.onScope {
            add(contact, at: spot(contact),
                text: "\(model.flight(contact).title)\n\(PlaneKind(contact.aircraft).title) · \(Self.away(contact))")
        }
        // Emergencies too far for the scope sit on its rim.
        for contact in model.sky.emergencies where contact.miles > model.scale && !found.contains(where: { $0.id == "plane " + contact.id }) {
            add(contact, at: spot(contact), text: "Emergency: \(model.flight(contact).title)\n\(Self.away(contact))")
        }
        for next in model.sky.approaching.filter({ $0.contact.miles > model.scale }).prefix(3) where !found.contains(where: { $0.id == "plane " + next.contact.id }) {
            add(next.contact, at: point(miles: model.scale * 0.9, bearing: next.contact.bearing), before: "Heading your way: ",
                text: "Heading your way: \(model.flight(next.contact).title)\n\(Self.away(next.contact))", within: 10)
        }
        for (station, sat) in model.stationsAbove {
            let up = Int(sat.elevation.rounded())
            found.append(Symbol(id: "station " + station.name, at: place(sat),
                                text: "\(station.name) space station\n\(up)° up",
                                spoken: "\(station.name) space station, \(Spoken.direction(sat.bearing)), \(up) degrees up", within: 12))
        }
        if model.airportsOn {
            // The same thirty that are drawn.
            let fields = model.airfields.lazy.compactMap { field in fieldSpot(field).map { (field, $0) } }.prefix(30)
            for (field, at) in fields {
                let miles = Geo.miles(home, field.position), bearing = Geo.bearing(home, field.position), kind = field.rank == 2 ? "Airfield" : "Airport"
                found.append(Symbol(id: "field " + field.id, at: at, text: "\(field.name) (\(field.code))\n\(kind) · \(String(format: "%.1f", miles)) mi \(Geo.compass(bearing))",
                                    spoken: "\(field.name), \(kind.lowercased()), \(Spoken.away(miles: miles, bearing: bearing))", within: 9,
                                    chosen: field.id == model.chosenAirfield,
                                    choose: { model.chosenAirfield = model.chosenAirfield == field.id ? nil : field.id }))
            }
        }
        return found
    }

    private func thing(at p: CGPoint) -> (at: CGPoint, text: String)? {
        guard model.home != nil else { return nil }
        var found = symbols.map { (at: $0.at, text: $0.text, within: $0.within) }
        found.append((center, "You are here", 8))
        func gap(_ at: CGPoint) -> CGFloat { hypot(at.x - p.x, at.y - p.y) }
        guard let nearest = found.filter({ gap($0.at) <= $0.within }).min(by: { gap($0.at) < gap($1.at) }) else { return nil }
        return (nearest.at, nearest.text)
    }

    /// The scope is one drawing, so VoiceOver, Voice Control and the keyboard get an invisible element over each symbol.
    private var spokenSymbols: some View {
        ForEach(symbols) { symbol in
            Group {
                let spot = Color.clear.frame(width: 28 * magnify, height: 28 * magnify).accessibilityElement().accessibilityLabel(symbol.spoken)
                if let choose = symbol.choose {
                    spot.accessibilityAddTraits(symbol.chosen ? [.isButton, .isSelected] : .isButton).accessibilityAction { choose() }
                } else {
                    spot.accessibilityAddTraits(.isStaticText)
                }
            }
            .position(x: symbol.at.x * magnify, y: symbol.at.y * magnify)
        }
        .allowsHitTesting(false)
    }

    private static func away(_ contact: Contact) -> String {
        String(format: "%.1f mi ", contact.miles) + Geo.compass(contact.bearing)
    }

    @ViewBuilder private var controls: some View {
        if tilted { bar } else { corners }
    }

    private var corners: some View {
        VStack {
            HStack {
                key(model.mapOn ? "map.fill" : "map", model.mapOn ? "Hide map lines" : "Show map lines") { model.toggleMap() }
                key("airplane.departure", model.airportsOn ? "Hide airports" : "Show airports", on: model.airportsOn) { model.airportsOn.toggle() }
                if model.up != 0 { key("location.north.line.fill", "Put north on top") { model.up = 0 } }
                Spacer()
                if let popOut { key("arrow.up.left.and.arrow.down.right", "Open the radar in its own window", popOut) }
            }
            Spacer()
            HStack {
                key("minus.magnifyingglass", "Zoom out") { model.zoomBy(0.8) }
                key("plus.magnifyingglass", "Zoom in") { model.zoomBy(1.25) }
                Spacer()
            }
        }
        .padding(8)
    }

    func key(_ symbol: String, _ name: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11 * labelScale)).foregroundStyle(on ? Phosphor.bright : Phosphor.soft)
                .frame(width: 22 * labelScale, height: 22 * labelScale).background(Phosphor.tile, in: Phosphor.round)
                .overlay { if button == name { Phosphor.round.stroke(Phosphor.bright, lineWidth: 1) } else if tilted { Phosphor.round.stroke(Phosphor.green.opacity(0.6), lineWidth: 1) } }
        }
        .buttonStyle(.plain).accessibilityLabel(name)
        .onHover { over in
            if over { button = name } else if button == name { button = nil }
        }
        .onChange(of: name) { old, new in if button == old { button = new } }
        // A button that goes away while hovered never says the pointer left.
        .onDisappear { if button == name { button = nil } }
    }

    var palette: Palette { Phosphor.palette }

    var center: CGPoint { CGPoint(x: size.width / 2, y: tilted ? top + 190 : size.height / 2) }

    func point(miles: Double, bearing: Double, feet: Double? = nil) -> CGPoint {
        if tilted {
            let off = Tilt.offset(miles: miles, bearing: bearing, up: model.up, scale: model.scale, feet: feet)
            return CGPoint(x: center.x + CGFloat(off.x), y: center.y + CGFloat(off.y))
        }
        let r = CGFloat(miles / model.scale) * reach, a = CGFloat((bearing - model.up) * .pi / 180)
        return CGPoint(x: center.x + r * sin(a), y: center.y - r * cos(a))
    }

    /// Where a plane is drawn. Beyond the scope it sits on the rim.
    func spot(_ contact: Contact) -> CGPoint {
        point(miles: min(contact.miles, model.scale), bearing: contact.bearing, feet: contact.aircraft.altitudeFeet)
    }

    /// Stations are hundreds of miles up, so they're placed by height in the sky: straight up is the middle.
    func place(_ sat: SkyPoint) -> CGPoint {
        point(miles: model.scale * (90 - sat.elevation) / 90, bearing: sat.bearing, feet: Tilt.ceiling)
    }

    private func pick(_ tap: CGPoint) {
        let near = model.onScope.map { c -> (String, CGFloat) in
            let p = spot(c)
            return (c.id, hypot(p.x - tap.x, p.y - tap.y))
        }.min { $0.1 < $1.1 }
        if let near, near.1 < 26 { model.selected = near.0; return }
        // Otherwise a tap on an airport shows its name, and a tap elsewhere puts it away.
        // A tap on empty sky lets go of the chosen plane, even one that's now off the scope.
        guard model.airportsOn else { model.selected = nil; return }
        let field = model.airfields.compactMap { f in fieldSpot(f).map { (f.id, hypot($0.x - tap.x, $0.y - tap.y)) } }
            .min { $0.1 < $1.1 }
        if (field?.1 ?? .infinity) >= 14 { model.selected = nil }
        model.chosenAirfield = field.flatMap { $0.1 < 14 && $0.0 != model.chosenAirfield ? $0.0 : nil }
    }

    private func scope(at time: Date, still: Bool) -> some View {
        Canvas { base, _ in
            var context = base
            context.scaleBy(x: magnify, y: magnify)
            let sweep = Geo.wrap(time.timeIntervalSinceReferenceDate / Self.turn * 360)
            if tilted { drawTiltedDial(context, sweep: still ? nil : sweep) } else { drawDial(context, sweep: still ? nil : sweep) }
            if model.mapOn, picture == nil { drawMap(context) }
            if model.airportsOn, picture == nil { drawAirfields(context) }
            if tilted { drawTiltedPlanes(context, time: time, sweep: still ? nil : sweep) } else { drawPlanes(context, time: time, sweep: still ? nil : sweep) }
            drawInbound(context, time: time, still: still)
            drawTroubleAndStations(context, time: time, still: still)
            drawSanta(context, time: time)
            // Scan lines, very faint. They darken everything a little, so not with Increase Contrast.
            guard !palette.strong, !tilted else { return }
            var lines = Path()
            for y in stride(from: 0.5, to: size.height, by: 3) {
                lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(.black.opacity(0.22)), lineWidth: 1)
        }
    }

    /// Where an airport sits on the scope, or nil if it's off the edge.
    private func fieldSpot(_ field: Airfield) -> CGPoint? {
        guard let home = model.home else { return nil }
        let miles = Geo.miles(home, field.position)
        return miles <= model.scale ? point(miles: miles, bearing: Geo.bearing(home, field.position)) : nil
    }

    private func drawAirfields(_ context: GraphicsContext) {
        var shown = 0
        var labelled: [CGPoint] = []
        var chosen: (Airfield, CGPoint)?
        // The list is biggest first, so those win the space.
        for field in model.airfields where shown < 30 {
            guard let at = fieldSpot(field) else { continue }
            shown += 1
            if field.id == model.chosenAirfield { chosen = (field, at) }
            let r: CGFloat = field.rank == 2 ? 2.5 : 3.5
            var mark = circle(r, at: at)
            mark.move(to: CGPoint(x: at.x - r - 2, y: at.y + r + 2))
            mark.addLine(to: CGPoint(x: at.x + r + 2, y: at.y - r - 2))
            context.stroke(mark, with: .color(Phosphor.soft.opacity(0.85)), lineWidth: 1)
            if labelled.count < 7, !labelled.contains(where: { abs($0.x - at.x) < 34 && abs($0.y - at.y) < 13 }) {
                labelled.append(at)
                write(context, field.code, at: CGPoint(x: at.x, y: at.y - 10), color: Phosphor.soft.opacity(0.8))
            }
        }
        if let (field, at) = chosen {
            let x = min(max(at.x, 90), size.width - 90)
            write(context, field.name, at: CGPoint(x: x, y: at.y + 12), color: Phosphor.bright, bold: true)
        }
    }

    private func drawMap(_ context: GraphicsContext) {
        guard let map = model.mapShapes else {
            write(context, model.mapProblem == nil ? "loading map…" : "map unavailable", at: CGPoint(x: 8, y: center.y), color: Phosphor.soft, anchor: .leading)
            return
        }
        var c = context
        c.clip(to: rim)
        let k = reach / CGFloat(model.scale)
        let place = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: 1, y: squash).rotated(by: CGFloat(-model.up * .pi / 180)).scaledBy(x: k, y: k)
        c.stroke(map.roads.applying(place), with: .color(Phosphor.green.opacity(palette.road)), lineWidth: 1)
        c.stroke(map.runways.applying(place), with: .color(Phosphor.green.opacity(palette.runway)), lineWidth: 2)
        var labelled: [CGPoint] = []
        for town in map.towns where labelled.count < 5 {
            let at = town.at.applying(place)
            guard hypot(at.x - center.x, (at.y - center.y) / squash) < reach - 14,
                  !labelled.contains(where: { abs($0.x - at.x) < 56 && abs($0.y - at.y) < 14 }) else { continue }
            labelled.append(at)
            c.fill(circle(1.5, at: at), with: .color(Phosphor.soft.opacity(palette.town)))
            write(c, town.name, at: CGPoint(x: at.x, y: at.y + 8), color: Phosphor.soft.opacity(palette.town))
        }
    }

    /// The edge of the scope, on the ground.
    private var rim: Path { ground(reach) }

    /// A circle around you, lying on the ground.
    func ground(_ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r * squash, width: 2 * r, height: 2 * r * squash))
    }

    func circle(_ r: CGFloat, at c: CGPoint? = nil) -> Path {
        let c = c ?? center
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private func drawDial(_ context: GraphicsContext, sweep: Double?) {
        context.fill(circle(reach), with: .radialGradient(
            Gradient(colors: [Phosphor.green.opacity(0.13), Phosphor.green.opacity(0.03)]), center: center, startRadius: 0, endRadius: reach))
        if let sweep {
            context.fill(circle(reach), with: .conicGradient(
                Gradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.7),
                                 .init(color: Phosphor.green.opacity(0.10), location: 0.88), .init(color: Phosphor.green.opacity(palette.sweep), location: 1)]),
                center: center, angle: .degrees(sweep - 90)))
            var hand = Path()
            hand.move(to: center)
            hand.addLine(to: point(miles: model.scale, bearing: sweep + model.up))
            context.stroke(hand, with: .color(Phosphor.green.opacity(0.9)), lineWidth: 1.2)
        }
        if model.scale > model.radius + 0.5 {
            context.stroke(circle(reach * CGFloat(model.radius / model.scale)), with: .color(Phosphor.green.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        for i in 1...3 { context.stroke(circle(reach * CGFloat(i) / 3), with: .color(Phosphor.line.opacity(i == 3 ? 2 : 1)), lineWidth: 1) }
        var cross = Path(), ticks = Path()
        for b in stride(from: 0.0, to: 360, by: 90) { cross.move(to: center); cross.addLine(to: point(miles: model.scale, bearing: b)) }
        for b in stride(from: 0.0, to: 360, by: 10) {
            let long = b.truncatingRemainder(dividingBy: 30) == 0
            ticks.move(to: point(miles: model.scale, bearing: b))
            ticks.addLine(to: point(miles: model.scale * (long ? 1.05 : 1.025), bearing: b))
        }
        context.stroke(cross, with: .color(Phosphor.line.opacity(0.6)), lineWidth: 0.5)
        context.stroke(ticks, with: .color(Phosphor.green.opacity(0.5)), lineWidth: 1)
        for (letter, b) in [("N", 0.0), ("E", 90), ("S", 180), ("W", 270)] {
            write(context, letter, at: point(miles: model.scale * 1.115, bearing: b), color: Phosphor.soft)
        }
        write(context, "\(Int(model.scale.rounded())) mi", at: CGPoint(x: center.x + 98, y: center.y + 92), color: Phosphor.soft)
        if picture != nil { write(context, "approximate", at: CGPoint(x: 8, y: size.height - 10), color: Phosphor.soft, anchor: .leading) }
        context.fill(circle(2.5), with: .color(Phosphor.bright))
    }

    private func drawPlanes(_ context: GraphicsContext, time: Date, sweep: Double?) {
        guard let home = picture?.home ?? model.home else { return }
        let sky = picture?.sky ?? model.sky, chosen = picture == nil ? model.chosen?.id : picture?.chosen
        var clipped = context
        clipped.clip(to: circle(reach))
        let list = sky.onScope(model.scale)
        for old in list {
            let contact = Contact(old.aircraft, home: home, at: time)
            let at = point(miles: min(contact.miles, model.scale), bearing: contact.bearing)
            let isChosen = contact.id == chosen
            let overhead = contact.miles <= model.radius
            let color = contact.aircraft.alert != nil ? Phosphor.red : isChosen ? Phosphor.pick : Phosphor.green.opacity(overhead ? 1 : palette.distant)
            // Seconds since the sweep last crossed this plane.
            let age = sweep.map { Geo.wrap($0 - (contact.bearing - model.up)) / 360 * Self.turn }
            let glow = age.map { palette.faded + (1 - palette.faded) * exp(-$0 * 1.2) } ?? 1

            let trail = (model.trails[contact.id] ?? []).map { point(miles: Geo.miles(home, $0), bearing: Geo.bearing(home, $0)) }
            for (i, dot) in trail.enumerated() where hypot(dot.x - at.x, dot.y - at.y) > 11 {
                clipped.fill(circle(1.1, at: dot), with: .color(color.opacity(0.15 + 0.55 * Double(i + 1) / Double(trail.count))))
            }
            if let age, age < 1.3 {
                context.stroke(circle(9 + age * 13, at: at), with: .color(color.opacity(0.6 * (1 - age / 1.3))), lineWidth: 1)
            }
            var lit = context
            lit.addFilter(.shadow(color: color.opacity(0.9 * glow), radius: 2 + 4 * glow))
            lit.fill(PlaneShape.path(PlaneKind(contact.aircraft), heading: (contact.aircraft.track ?? 0) - model.up, at: at),
                     with: .color(color.opacity(glow)))
            if isChosen { context.stroke(brackets(at), with: .color(color), lineWidth: 1.2) }

            // A crowded, zoomed-out scope only names what's overhead or chosen.
            guard overhead || isChosen || list.count <= 8 else { continue }
            let left = at.x > center.x + 50
            let level = contact.aircraft.altitudeFeet.map { String(format: "%03d", Int(max(0, $0) / 100)) }
            let anchor: UnitPoint = left ? .trailing : .leading, x = at.x + (left ? -16 : 16)
            write(context, model.flight(contact).code, at: CGPoint(x: x, y: at.y - 6), color: color.opacity(max(glow, 0.85)), anchor: anchor, bold: true)
            if let level { write(context, level, at: CGPoint(x: x, y: at.y + 6), color: Phosphor.soft, anchor: anchor) }
        }
    }

    /// Planes on their way sit just inside the rim, pointing in.
    private func drawInbound(_ context: GraphicsContext, time: Date, still: Bool) {
        guard let home = picture?.home ?? model.home else { return }
        let sky = picture?.sky ?? model.sky
        for next in sky.approaching.filter({ $0.contact.miles > model.scale }).prefix(3) {
            let contact = Contact(next.contact.aircraft, home: home, at: time)
            let at = point(miles: model.scale * 0.9, bearing: contact.bearing)
            let blink = still || time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) < 0.8
            var arrow = Path()
            arrow.move(to: CGPoint(x: 0, y: -5)); arrow.addLine(to: CGPoint(x: 4, y: 4)); arrow.addLine(to: CGPoint(x: -4, y: 4)); arrow.closeSubpath()
            let turned = arrow.applying(CGAffineTransform(translationX: at.x, y: at.y).rotated(by: ((contact.aircraft.track ?? 0) - model.up) * .pi / 180))
            context.fill(turned, with: .color(Phosphor.green.opacity(blink ? 0.9 : 0.3)))
        }
    }

    private func drawTroubleAndStations(_ context: GraphicsContext, time: Date, still: Bool) {
        let pulse = still ? 0.5 : time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
        for contact in (picture?.sky ?? model.sky).emergencies {
            // Beyond the radius it sits on the rim, in the right direction.
            let at = spot(contact)
            context.stroke(circle(10 + 10 * pulse, at: at), with: .color(Phosphor.red.opacity(1 - pulse * 0.8)), lineWidth: 1.5)
            if contact.miles > model.scale {
                context.fill(PlaneShape.path(PlaneKind(contact.aircraft), heading: (contact.aircraft.track ?? 0) - model.up, at: at), with: .color(Phosphor.red))
            }
        }
        for (station, sat) in picture?.stations ?? model.stationsAbove {
            let at = place(sat)
            context.fill(PlaneShape.station(at: at, scale: 0.9), with: .color(Phosphor.bright.opacity(sat.visible ? 1 : 0.55)))
            write(context, station.name, at: CGPoint(x: at.x, y: at.y - 13), color: Phosphor.bright, bold: true)
        }
    }

    /// Side view: a sleigh behind four pairs of reindeer, the leader with a red nose.
    private func drawSanta(_ context: GraphicsContext, time: Date) {
        guard let spot = Santa.position(at: time) else { return }
        var c = context
        c.clip(to: tilted ? Path(CGRect(x: 0, y: top, width: size.width, height: size.height - top)) : rim)
        c.translateBy(x: center.x + CGFloat(spot.x) * reach, y: center.y + CGFloat(spot.y) * reach * squash - (tilted ? 60 : 0))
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

    func write(_ context: GraphicsContext, _ s: String, at p: CGPoint, color: Color, anchor: UnitPoint = .center, bold: Bool = false) {
        context.draw(Text(s).font(face(tilted ? 11.5 : 10.5, bold ? .bold : .medium, design: .monospaced)).foregroundColor(color), at: p, anchor: anchor)
    }
}
