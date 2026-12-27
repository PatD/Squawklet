import SquawkletCore
import SwiftUI

/// What opens when the menu bar item is clicked.
struct PanelView: View {
    @ObservedObject var model: AppModel
    var previewing = false
    var previewingToday = false
    @ViewState private var visible = false
    @ViewState private var showToday = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            if model.home == nil {
                capped { Welcome(model: model) }
            } else if model.place.isPaused {
                capped { Paused(model: model) }
            } else if model.pause.isOn {
                capped { Resting(model: model, previewing: previewing) }
            } else {
                RadarView(model: model, running: visible, magnify: pt(1), popOut: previewing ? nil : { NSApp.activate(); openWindow(id: "radar") })
                    .padding(.top, 8)
                capped(below: RadarView.size.height * pt(1) + 8 + pt(36)) {
                    VStack(spacing: 0) {
                        ForEach(model.sky.emergencies) { alarm($0) }
                        if let contact = model.chosen { details(contact) } else { quiet }
                        if Santa.isAbout(on: Date()) { santaLine }
                        stationLine
                        if showToday || previewingToday { TodayCard(model: model) }
                    }
                }
                footer
            }
        }
        .frame(width: pt(340))
        .foregroundStyle(Phosphor.bright)
        .background(Backdrop(solid: previewing || model.drawingSnapshot))
        .environment(\.colorScheme, .dark)
        .background(WindowWatcher(fitting: true) { visible = $0; model.window("panel", visible: $0) })
        // Colours and sizes are read all over, so a new look redraws everything.
        .id(model.look)
    }

    /// At the standard size everything fits, and pictures can't show a scroll view.
    @ViewBuilder private func capped<Content: View>(below used: CGFloat = 0, @ViewBuilder _ content: () -> Content) -> some View {
        if TextSize.now == .standard || previewing || model.drawingSnapshot {
            content()
        } else {
            Capped(limit: max(150, (NSScreen.main?.visibleFrame.height ?? 800) - used - 20), content: content)
        }
    }

    // MARK: Trouble, and things in orbit

    private func alarm(_ contact: Contact) -> some View {
        let flight = model.flight(contact), alert = contact.aircraft.alert
        let code = alert?.code.map { " · squawk \($0)" } ?? ""
        return VStack(alignment: .leading, spacing: snug(1)) {
            Text((alert?.title ?? "Emergency") + code).font(face(pt(13), .bold))
            Text("\(flight.title) · \(Int(contact.miles.rounded())) mi \(Geo.compass(contact.bearing))").font(face(pt(11)))
        }
        .foregroundStyle(Phosphor.screen)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, pt(12)).padding(.vertical, pt(6))
        .background(Phosphor.red, in: Phosphor.box(9))
        .padding(.horizontal, pt(8)).padding(.vertical, pt(Phosphor.palette.firehawks ? 8 : 0)).padding(.bottom, pt(4))
        .accessibilityElement(children: .combine)
    }

    private var stationText: String {
        if let above = model.stationsAbove.first {
            let station = above.station, sat = above.point
            let how = sat.visible ? "look up!" : "not visible by eye"
            return "\(station.name) overhead now · \(Geo.compass(sat.bearing)), \(Int(sat.elevation.rounded()))° up · \(how)"
        }
        guard model.haveStationData else { return "Space station times not available yet" }
        guard let pass = model.nextPass, let from = pass.visibleFrom else { return "No visible station passes in the next 2 days" }
        let when = from.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return "\(pass.station.name) visible \(when) · up to \(Int(pass.maxElevation.rounded()))° · \(Geo.compass(pass.startBearing)) to \(Geo.compass(pass.endBearing))"
    }

    private var santaLine: some View {
        Text("🎅 Santa is on the radar · all nose, no transponder")
            .font(face(pt(11.5))).lineLimit(1).minimumScaleFactor(0.87)
            .foregroundStyle(Phosphor.bright)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, pt(16)).padding(.vertical, pt(6)).frame(minHeight: pt(28))
            .overlay(alignment: .top) { Phosphor.line.frame(height: 1) }
    }

    private var stationLine: some View {
        HStack(spacing: pt(8)) {
            Canvas { context, size in
                context.fill(PlaneShape.station(at: CGPoint(x: size.width / 2, y: size.height / 2), scale: 0.8 * pt(1)), with: .color(Phosphor.soft))
            }
            .frame(width: pt(16), height: pt(12)).accessibilityHidden(true)
            Text(stationText).font(face(pt(11.5))).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(model.stationsAbove.isEmpty ? Phosphor.soft : Phosphor.bright)
        .padding(.horizontal, pt(16)).padding(.vertical, pt(6)).frame(minHeight: pt(28))
        .overlay(alignment: .top) { Phosphor.line.frame(height: 1) }
    }

    // MARK: Someone's up there

    @ViewBuilder private func details(_ contact: Contact) -> some View {
        let flight = model.flight(contact)
        VStack(alignment: .leading, spacing: pt(12)) {
            VStack(alignment: .leading, spacing: pt(12)) {
                HStack(spacing: pt(10)) {
                    Tile(flight.code, chosen: true)
                    VStack(alignment: .leading, spacing: snug(1)) {
                        Text(flight.title).font(face(pt(15), .semibold))
                        Text(flight.subtitle)
                            .font(face(pt(12))).foregroundStyle(Phosphor.soft)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if model.selected != nil {
                        Button { model.clearSelection() } label: {
                            Image(systemName: "xmark").font(.system(size: pt(10), weight: .bold)).foregroundStyle(Phosphor.soft)
                                .frame(width: pt(22), height: pt(22)).background(Phosphor.tile, in: Phosphor.round)
                        }
                        .buttonStyle(.plain).help("Deselect this plane").accessibilityLabel("Deselect this plane")
                    }
                }
                if let leg = model.leg(contact) {
                    RouteLine(leg: leg, contact: contact)
                } else {
                    Text(flight.isAirline ? "Route not known" : "No published route")
                        .font(face(pt(13))).foregroundStyle(Phosphor.soft).frame(height: pt(40))
                }
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: pt(3)) {
                        Reading("Altitude", altitude(contact.aircraft))
                        ClimbGraph(feet: model.climb(contact))
                    }
                    Spacer()
                    Reading("Speed", contact.aircraft.speedMph.map { "\(Int($0.rounded())) mph" })
                    Spacer()
                    Reading("Where to look", Geo.compass(contact.bearing) + (contact.elevation.map { ", \(Int(max(0, $0).rounded()))° up" } ?? ""))
                }
            }
            .modifier(ChosenFrame())
            extras(contact)
        }
        .padding(.horizontal, pt(16)).padding(.top, pt(8)).padding(.bottom, pt(10))

        let others = model.sky.overhead.filter { $0.id != contact.id }
        if others.count > 3, TextSize.now == .standard {
            ScrollView { rows(others) }.frame(height: pt(150))
        } else if !others.isEmpty {
            rows(others)
        }
    }

    private func altitude(_ plane: Aircraft) -> String? {
        guard let feet = plane.altitudeFeet else { return nil }
        let arrow = ["↓ ", "", "↑ "][HeightHistory.trend(plane.verticalRate) + 1]
        return arrow + feet.formatted(.number.precision(.fractionLength(0)).rounded(increment: 100)) + " ft"
    }

    private func facts(_ plane: Aircraft) -> String {
        var parts: [String] = []
        if let year = plane.year {
            let age = Calendar.current.component(.year, from: model.now) - year
            parts.append("Built \(year)" + (age > 0 ? ", \(age) yr old" : ""))
        }
        if let facts = TypeFacts.of(plane.type) {
            parts.append(facts.seats.contains(" ") ? "carries \(facts.seats)" : "\(facts.seats) seats")
            parts.append("\(facts.lengthFeet) ft long, \(facts.inBuses)")
        }
        return parts.joined(separator: " · ")
    }

    private func seenText(_ contact: Contact) -> String? {
        let seen = model.seen(contact)
        if seen.times == 0 { return model.logging && contact.miles <= model.radius ? "First time over your house" : nil }
        guard let last = seen.last else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: model.now)).day ?? 0
        let when = days <= 0 ? "earlier today" : days == 1 ? "yesterday"
            : days < 7 ? "on " + last.formatted(.dateTime.weekday(.wide)) : "on " + last.formatted(.dateTime.month().day())
        return "\(seen.ordinal) time over your house · last \(when)"
    }

    @ViewBuilder private func extras(_ contact: Contact) -> some View {
        VStack(alignment: .leading, spacing: pt(4)) {
            if let text = seenText(contact) { Text(text).foregroundStyle(Phosphor.bright) }
            let about = facts(contact.aircraft)
            if !about.isEmpty { Text(about).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: pt(14)) {
                Button("Track on adsb.fi ↗") {
                    if let url = URL(string: "https://globe.adsb.fi/?icao=\(contact.aircraft.hex)") { NSWorkspace.shared.open(url) }
                }
                Button("Copy radar picture") { copyPicture() }
                    .help("Drawn from a spot a few miles off, so it doesn’t show where you live")
            }
            .buttonStyle(.plain).underline().padding(.top, pt(2))
        }
        .font(face(pt(11))).foregroundStyle(Phosphor.soft)
    }

    private func copyPicture() {
        guard let shared = model.sharedRadar() else { return }
        let renderer = ImageRenderer(content: RadarView(model: model, running: false, picture: shared)
            .background(Phosphor.screen).environment(\.colorScheme, .dark))
        renderer.scale = 3
        guard let image = renderer.nsImage else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func rows(_ contacts: [Contact]) -> some View {
        VStack(spacing: 0) {
            ForEach(contacts) { contact in
                let flight = model.flight(contact)
                Button { model.selected = contact.id } label: {
                    Row(code: flight.code, title: flight.title, detail: model.leg(contact).map { "\($0.from.code) to \($0.to.code)" } ?? flight.subtitle,
                        right: String(format: "%.1f mi", contact.miles),
                        under: contact.aircraft.altitudeFeet.map { $0.formatted(.number.precision(.fractionLength(0)).rounded(increment: 100)) + " ft" } ?? "")
                }
                .buttonStyle(RowButton())
            }
        }
        .padding(.horizontal, pt(8)).padding(.bottom, pt(6))
    }

    // MARK: Nobody is

    private var quiet: some View {
        VStack(spacing: pt(14)) {
            VStack(spacing: snug(4)) {
                Text(quietTitle).font(face(pt(17), .semibold))
                Text(quietDetail).font(face(pt(13))).foregroundStyle(Phosphor.soft)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, pt(24))
            if model.isOffline {
                Button("Try Now") { model.retryNow() }
                    .buttonStyle(.plain).font(face(pt(13), .semibold))
                    .padding(.horizontal, pt(16)).frame(height: pt(28))
                    .background(Phosphor.tile, in: Phosphor.pill)
            }
            if !model.passed.isEmpty {
                VStack(alignment: .leading, spacing: snug(2)) {
                    Text("Earlier").font(face(pt(11), .semibold)).foregroundStyle(Phosphor.soft).padding(.leading, pt(16))
                    ForEach(model.passed) { p in
                        Row(code: p.flight.code, title: p.flight.title, detail: p.leg.map { "\($0.from.code) to \($0.to.code)" } ?? p.flight.subtitle,
                            right: ago(p.lastSeen), under: "").padding(.horizontal, pt(16)).frame(height: pt(46))
                    }
                }
            }
        }
        .padding(.top, pt(10)).padding(.bottom, pt(14))
    }

    private var quietTitle: String {
        switch model.status {
        case .connecting: return "Listening…"
        case .live: return "Nothing overhead"
        case .down(.noNetwork, _, _): return "No internet"
        case .down: return "No flight data"
        }
    }

    private var quietDetail: String {
        if case .connecting = model.status { return "Asking for planes near you" }
        if case let .down(problem, _, nextTry) = model.status {
            let what: String
            switch problem {
            case .noNetwork: what = "Your Mac isn’t connected."
            case .servicesDown: what = "The flight data services aren’t answering."
            case .rateLimited: what = "The flight data service asked us to slow down."
            }
            let seconds = nextTry.map { Int($0.timeIntervalSince(model.now).rounded()) } ?? 0
            return what + (seconds > 1 ? " Trying again in \(seconds) sec." : " Trying again now.")
        }
        guard let next = model.sky.approaching.first else { return "No planes on the way in the next 15 minutes" }
        let flight = model.flight(next.contact), minutes = Int((next.seconds / 60).rounded())
        let route = model.leg(next.contact).map { " to \($0.to.city)" } ?? ""
        return "\(flight.title)\(route) is \(Int(next.contact.miles.rounded())) miles away and should be here in \(minutes < 1 ? "under a minute" : minutes == 1 ? "about a minute" : "about \(minutes) minutes")"
    }

    private func ago(_ date: Date) -> String {
        let minutes = Int(model.now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : "\(minutes / 60) hr ago"
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: pt(4)) {
            if let updated = model.updatedAt {
                let age = max(0, Int(model.now.timeIntervalSince(updated)))
                Text(age < 120 ? "Updated \(age) sec ago" : "Updated \(age / 60) min ago")
                if case let .live(internet, receiver) = model.status {
                    if let internet {
                        Text("from")
                        // A link can't be drawn in a picture.
                        if previewing { Text(internet.rawValue).underline() } else { Link(internet.rawValue, destination: internet.home).underline() }
                    }
                    if receiver { Text(internet == nil ? "from your receiver" : "+ receiver") }
                }
            }
            Spacer()
            Button("Today") { showToday.toggle() }
                .buttonStyle(.plain).font(face(pt(11), .semibold))
                .padding(.horizontal, pt(8)).frame(height: pt(22)).background(Phosphor.action, in: Phosphor.pill)
            OptionsButton(model: model, previewing: previewing)
        }
        .font(face(pt(11)).monospacedDigit())
        .foregroundStyle(Phosphor.soft)
        .tint(Phosphor.soft)
        .padding(.leading, pt(16)).padding(.trailing, pt(8))
        .frame(height: pt(36))
        .overlay(alignment: .top) { Phosphor.line.frame(height: 1) }
    }
}

/// Updates are on hold until the hour is up, or someone resumes them.
struct Resting: View {
    @ObservedObject var model: AppModel
    var previewing = false

    var body: some View {
        VStack(spacing: pt(12)) {
            Text("Updates paused").font(face(pt(17), .semibold))
            Text(Self.detail(model.pause)).font(face(pt(13))).foregroundStyle(Phosphor.soft)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            BigButton(title: "Resume Updates", filled: true) { model.resumeUpdates() }
            HStack {
                Spacer()
                OptionsButton(model: model, previewing: previewing)
            }
        }
        .padding(.horizontal, pt(20)).padding(.top, pt(20)).padding(.bottom, pt(8))
    }

    static func detail(_ pause: UpdatePause) -> String {
        guard pause.endsByItself, let until = pause.until else { return "Not checking for planes until you resume." }
        return "Not checking for planes until \(until.formatted(date: .omitted, time: .shortened))."
    }
}

struct OptionsButton: View {
    @ObservedObject var model: AppModel
    var previewing = false
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    /// The menu button keeps the symbol's own name and size, whatever the view around it says, so both are set on the image.
    private static var symbol: NSImage {
        let image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Options")?
            .withSymbolConfiguration(.init(pointSize: pt(13), weight: .regular)) ?? NSImage()
        image.accessibilityDescription = "Options"
        return image
    }

    var body: some View {
        if previewing {
            Image(systemName: "slider.horizontal.3").frame(width: pt(28), height: pt(28))
        } else {
            Menu {
                Button("Settings…") { NSApp.activate(); openSettings() }.keyboardShortcut(",")
                Button("Choose Location…") { NSApp.activate(); openWindow(id: "map") }
                Button("Show Sky Logbook") { model.showLogbook() }
                Button("Radar Window") { NSApp.activate(); openWindow(id: "radar") }
                Divider()
                if model.pause.isOn {
                    Button("Resume Updates") { model.resumeUpdates() }
                } else {
                    Button("Pause for 1 Hour") { model.pauseUpdates(forAnHour: true) }
                    Button("Pause Until I Resume") { model.pauseUpdates(forAnHour: false) }
                }
                Divider()
                Button("Check for Updates…") { Updates.check() }
                Button("About Squawklet") { NSApp.activate(); openWindow(id: "about") }
                Button("Quit Squawklet") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(nsImage: Self.symbol).renderingMode(.template)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .frame(width: pt(28), height: pt(28))
            .accessibilityLabel("Options")
        }
    }
}

struct Tile: View {
    var code: String, scale: CGFloat
    /// The plane whose details are showing.
    var chosen: Bool
    init(_ code: String, scale: CGFloat = pt(1), chosen: Bool = false) { self.code = code; self.scale = scale; self.chosen = chosen }
    var body: some View {
        func pt(_ size: CGFloat) -> CGFloat { size * scale }
        return Text(code).font(face(pt(12.5), .bold, design: .monospaced)).minimumScaleFactor(0.8).lineLimit(1)
            .padding(.horizontal, pt(3)).frame(width: pt(42), height: pt(30))
            .foregroundStyle(chosen && Phosphor.palette.firehawks ? Phosphor.screen : Phosphor.bright)
            .background(chosen && Phosphor.palette.firehawks ? Phosphor.pick : Phosphor.tile, in: Phosphor.box(7))
    }
}

struct Row: View {
    var code: String, title: String, detail: String, right: String, under: String
    var body: some View {
        HStack(spacing: pt(10)) {
            Tile(code)
            VStack(alignment: .leading, spacing: snug(1)) {
                Text(title).font(face(pt(13), .medium))
                Text(detail).font(face(pt(11))).foregroundStyle(Phosphor.soft)
            }
            Spacer(minLength: pt(4))
            VStack(alignment: .trailing, spacing: snug(1)) {
                Text(right).font(face(pt(13)))
                if !under.isEmpty { Text(under).font(face(pt(11))).foregroundStyle(Phosphor.soft) }
            }
            .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

struct RowButton: ButtonStyle {
    @ViewState private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, pt(8)).frame(height: pt(46))
            .background(Phosphor.green.opacity(configuration.isPressed ? 0.2 : hovering ? 0.1 : 0), in: Phosphor.box(9))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

struct Reading: View {
    var name: String, value: String
    init(_ name: String, _ value: String?) { self.name = name; self.value = value ?? "Unknown" }
    var body: some View {
        VStack(alignment: .leading, spacing: snug(2)) {
            Text(name).font(face(pt(11))).foregroundStyle(Phosphor.soft)
            Text(value).font(face(pt(13), .medium, design: .monospaced))
        }
        .modifier(ReadingRule())
        .accessibilityElement(children: .combine)
    }
}

struct RouteLine: View {
    var leg: Leg
    var contact: Contact

    var body: some View {
        let done = min(max(leg.progress(at: contact.position), 0.03), 0.97)
        HStack(spacing: pt(12)) {
            end(leg.from, .leading)
            VStack(spacing: pt(3)) {
                if Phosphor.palette.firehawks { ProgressBlocks(done: done).frame(height: pt(20)) } else { track(done) }
                Text(timeLeft).font(face(pt(11))).foregroundStyle(Phosphor.soft).lineLimit(1).fixedSize()
            }
            end(leg.to, .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From \(leg.from.city) to \(leg.to.city), \(timeLeft)")
    }

    private func track(_ done: Double) -> some View {
        GeometryReader { g in
            let x = g.size.width * done, y = g.size.height / 2
            Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: g.size.width, y: y)) }
                .stroke(Phosphor.green.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [2, 4]))
            Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: max(0, x - pt(11)), y: y)) }.stroke(Phosphor.green, lineWidth: 2)
            PlaneShape.path(small: false, heading: 90, at: CGPoint(x: x, y: y), scale: 0.85 * pt(1)).fill(Phosphor.pick)
        }
        .frame(height: pt(20))
    }

    private func end(_ airport: Airport, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(airport.code).font(face(pt(20), .bold, design: .monospaced))
            Text(airport.city).font(face(pt(11))).foregroundStyle(Phosphor.soft).lineLimit(1).frame(maxWidth: pt(90), alignment: side == .leading ? .leading : .trailing)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var timeLeft: String {
        let miles = Geo.miles(contact.position, leg.to.position)
        guard let mph = contact.aircraft.speedMph, mph > 60 else { return "\(Int(miles)) mi left" }
        let minutes = Int((miles / mph * 60).rounded())
        return minutes < 60 ? "about \(max(1, minutes)) min left" : "about \(minutes / 60) hr \(minutes % 60) min left"
    }
}

struct Welcome: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: pt(10)) {
            Canvas { base, size in
                var context = base
                context.scaleBy(x: pt(1), y: pt(1))
                let c = CGPoint(x: size.width / 2 / pt(1), y: size.height / 2 / pt(1))
                for r in [20.0, 40, 60] { context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Phosphor.green.opacity(0.4))) }
                context.fill(PlaneShape.path(small: false, heading: 52, at: CGPoint(x: c.x + 18, y: c.y - 20), scale: 1.5), with: .color(Phosphor.green))
                context.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(Phosphor.bright))
            }
            .frame(width: pt(130), height: pt(130)).accessibilityHidden(true)
            Text("See what’s flying over you").font(face(pt(20), .semibold))
            Text(message).font(face(pt(13))).foregroundStyle(Phosphor.soft).multilineTextAlignment(.center).lineSpacing(pt(2))
                .fixedSize(horizontal: false, vertical: true)
            if model.locationState == .denied {
                big("Open System Settings", filled: true) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                }
            } else {
                big(model.locationState == .asking ? "Finding You…" : "Use My Location", filled: true) { model.useMyLocation() }
                    .disabled(model.locationState == .asking)
            }
            big("Choose on a Map…", filled: false) { NSApp.activate(); openWindow(id: "map") }
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).font(face(pt(12))).foregroundStyle(Phosphor.soft).padding(.top, pt(4))
        }
        .padding(pt(28))
    }

    private var message: String {
        switch model.locationState {
        case .denied: return "Location is turned off for Squawklet. Turn it on in System Settings, or pick your spot on a map."
        case .failed: return "Your Mac couldn’t find where it is. Try again, or pick your spot on a map."
        default: return "Squawklet needs to know where you are. That stays on your Mac. Only an approximate position, an area about 7 miles across, goes to adsb.fi, or adsb.lol if that’s down, to ask for planes."
        }
    }

    private func big(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View { BigButton(title: title, filled: filled, action: action) }
}

struct BigButton: View {
    var title: String, filled: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(face(pt(13), .semibold)).frame(maxWidth: .infinity).frame(height: pt(34))
                .foregroundStyle(filled ? Phosphor.screen : Phosphor.bright)
                .background(filled ? Phosphor.green : Phosphor.tile, in: Phosphor.pill)
        }
        .buttonStyle(.plain)
    }
}

/// Location was turned off in System Settings after we'd used it, so nothing goes out until we hear what to do.
struct Paused: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: pt(10)) {
            Text("Paused").font(face(pt(20), .semibold))
            Text("Location is turned off for Squawklet, so it has stopped asking for planes. You can still use the spot it saved, or choose one on a map.")
                .font(face(pt(13))).foregroundStyle(Phosphor.soft).multilineTextAlignment(.center).lineSpacing(pt(2))
                .fixedSize(horizontal: false, vertical: true)
            BigButton(title: "Use the Saved Spot", filled: true) { model.keepSpot() }
            BigButton(title: "Choose on a Map…", filled: false) { NSApp.activate(); openWindow(id: "map") }
            BigButton(title: "Clear My Location", filled: false) { model.clearLocation() }
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).font(face(pt(12))).foregroundStyle(Phosphor.soft).padding(.top, pt(4))
        }
        .padding(pt(28))
    }
}

/// A little graph of the heights we've watched a plane at.
struct ClimbGraph: View {
    var feet: [Double]

    var body: some View {
        Canvas { context, size in
            guard feet.count > 1, let low = feet.min(), let high = feet.max() else { return }
            // At least 1,000 feet top to bottom, so level flight looks level.
            let span = max(high - low, 1000), base = (high + low - span) / 2
            var path = Path()
            path.addLines(feet.enumerated().map { i, f in
                CGPoint(x: size.width * CGFloat(i) / CGFloat(feet.count - 1), y: size.height - 1 - (size.height - 2) * CGFloat((f - base) / span))
            })
            context.stroke(path, with: .color(Phosphor.green), lineWidth: 1.2)
        }
        .frame(width: pt(70), height: pt(16))
        .accessibilityHidden(true)
    }
}

/// Today in the sky, from the logbook and what's up there now.
struct TodayCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let day = model.today
        VStack(alignment: .leading, spacing: pt(10)) {
            HStack(alignment: .top) {
                Reading("Planes today", "\(day.planes)")
                Spacer()
                Reading("Busiest hour", day.busiestHour.map { "\(hour($0)) · \(day.busiestCount)" } ?? "None yet")
            }
            Reading("Highest", day.highest.map { "\(name($0)) · \(Int($0.altitudeFeet ?? 0).formatted()) ft" } ?? "None yet")
            Reading("Came from farthest", day.farthest.map { "\(name($0.entry)) · \($0.entry.from), \(Int($0.miles).formatted()) mi" } ?? "No routes yet")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, pt(16)).padding(.vertical, pt(10))
        .overlay(alignment: .top) { Phosphor.line.frame(height: 1) }
    }

    private func name(_ e: LogEntry) -> String {
        [e.flight, e.callsign, e.registration, e.hex].first { !$0.isEmpty } ?? "Unknown"
    }

    private func hour(_ h: Int) -> String {
        Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: model.now)?.formatted(.dateTime.hour()) ?? "\(h):00"
    }
}

/// Tells us when the panel's window is really on screen, so nothing animates while it's closed.
struct WindowWatcher: NSViewRepresentable {
    /// Keeps the window as tall as its contents, for the panel under the menu bar.
    var fitting = false
    /// Moves the window back onto the screen when it grows past an edge.
    var onScreen = false
    var found: (NSWindow?) -> Void = { _ in }
    var changed: (Bool) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher(fitting, onScreen, found, changed) }
    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        private let fitting: Bool, onScreen: Bool
        private let found: (NSWindow?) -> Void
        private let changed: (Bool) -> Void
        init(_ fitting: Bool, _ onScreen: Bool, _ found: @escaping (NSWindow?) -> Void, _ changed: @escaping (Bool) -> Void) {
            self.fitting = fitting; self.onScreen = onScreen; self.found = found; self.changed = changed; super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            let window = self.window
            DispatchQueue.main.async { [found] in found(window) }
            guard let window else { changed(false); return }
            NotificationCenter.default.addObserver(self, selector: #selector(check), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSWindow.willCloseNotification, object: window)
            check()
        }

        // This view is as big as the panel's contents. macOS makes the panel's window taller for them but never
        // shorter, and centers them in what's left, which looks like a gap under the menu bar.
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            if fitting { DispatchQueue.main.async { [weak self] in self?.fit() } }
            if onScreen { DispatchQueue.main.async { [weak self] in self?.bringBack() } }
        }

        private func bringBack() {
            guard let window, let screen = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
            var spot = window.frame.origin
            spot.x = max(screen.minX, min(spot.x, screen.maxX - window.frame.width))
            spot.y = max(screen.minY, min(spot.y, screen.maxY - window.frame.height))
            if spot != window.frame.origin { window.setFrameOrigin(spot) }
        }

        private func fit() {
            guard let window, bounds.height > 0,
                  abs(window.frame.height - bounds.height) > 0.5 || abs(window.frame.width - bounds.width) > 0.5 else { return }
            var frame = window.frame
            // The width only changes with the text size. A wider panel may need to move left to stay on the screen.
            frame.size.width = bounds.width
            if let screen = window.screen?.visibleFrame { frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - bounds.width)) }
            frame.origin.y = frame.maxY - bounds.height
            frame.size.height = bounds.height
            window.setFrame(frame, display: true)
        }

        @objc private func closed() {
            DispatchQueue.main.async { [changed] in changed(false) }
        }

        @objc private func check() {
            let visible = window?.occlusionState.contains(.visible) ?? false
            DispatchQueue.main.async { [changed] in changed(visible) }
        }
    }
}
