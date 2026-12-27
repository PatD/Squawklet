import AppKit
import CoreLocation
import Network
import SquawkletCore
import SwiftUI

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case code, number, route
    var id: String { rawValue }
    var title: String {
        switch self {
        case .code: return "Airline code"
        case .number: return "Flight number"
        case .route: return "Flight and route"
        }
    }
}

struct Passed: Identifiable {
    var id: String
    var flight: Flight
    var leg: Leg?
    var lastSeen: Date
}

/// What a copied radar picture is drawn from. Nothing in it is measured from home itself.
struct SharedRadar {
    var home: Coordinate
    var sky: Sky
    var stations: [(station: Station, point: SkyPoint)]
    var chosen: String?
}

@MainActor
final class AppModel: NSObject, ObservableObject {
    enum LocationState: Equatable { case unset, asking, denied, failed, ready }

    @Published private(set) var sky = Sky()
    /// Checking for planes is on hold, because the person asked.
    @Published private(set) var pause = UpdatePause()
    @Published private(set) var place = PlaceState()
    var home: Coordinate? { place.home }
    @Published private(set) var locationState = LocationState.unset
    @Published private(set) var receiverState = ReceiverStatus.off
    @Published private(set) var status = FeedStatus.connecting
    @Published private(set) var menuBarImage = MenuBarImage.draw(.setup)
    @Published private(set) var menuBarDescription = "Squawklet"
    @Published private(set) var passed: [Passed] = []
    @Published private(set) var updatedAt: Date?
    @Published private(set) var now = Date()
    @Published var selected: String?
    @Published private(set) var stationsAbove: [(station: Station, point: SkyPoint)] = []
    @Published private(set) var nextPass: StationPass?
    @Published private(set) var haveStationData = false
    @Published private(set) var logProblem: LogFile.Problem?

    @Published var radius: Double { didSet { defaults.set(radius, forKey: "radius"); refresh() } }
    /// Miles the radar shows; nil follows the overhead distance.
    @Published var zoom: Double? { didSet { if let zoom { defaults.set(zoom, forKey: "zoom") } else { defaults.removeObject(forKey: "zoom") } } }
    /// The compass direction at the top of the radar.
    @Published var up: Double { didSet { defaults.set(up, forKey: "up") } }
    @Published var theme: ColorTheme { didSet { Phosphor.palette.theme = theme; defaults.set(theme.rawValue, forKey: "theme") } }
    /// The other look: a tilted, see-through radar in red.
    @Published var firehawks: Bool { didSet { Phosphor.palette.firehawks = firehawks; defaults.set(firehawks, forKey: "firehawks"); drawItem() } }
    @Published var textSize: TextSize { didSet { TextSize.now = textSize; defaults.set(textSize.rawValue, forKey: "textSize") } }
    /// Increase Contrast is on in System Settings.
    @Published private(set) var strongContrast = false { didSet { Phosphor.palette.strong = strongContrast } }
    /// Changes whenever everything has to be drawn afresh.
    var look: String { "\(theme.rawValue) \(firehawks) \(textSize.rawValue) \(strongContrast)" }
    @Published var ping: Bool { didSet { defaults.set(ping, forKey: "ping"); if ping { sound?.play() } } }
    @Published var shortcut: Bool { didSet { defaults.set(shortcut, forKey: "shortcut"); setHotKey() } }
    @Published var shortcutKeys: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(shortcutKeys), forKey: "shortcutKeys"); setHotKey() }
    }
    /// The keys are being changed in Settings, so they shouldn't do anything meanwhile.
    var choosingShortcut = false { didSet { setHotKey() } }
    @Published private(set) var shortcutTaken = false
    @Published private(set) var voiceOver = false
    @Published var mapOn: Bool {
        didSet {
            defaults.set(mapOn, forKey: "mapOn")
            if mapOn { defaults.set(true, forKey: "mapAgreed") }
            mapRetry = .distantPast
            mapProblem = nil
            loadMap()
        }
    }
    @Published var airportsOn: Bool {
        didSet {
            defaults.set(airportsOn, forKey: "airportsOn")
            chosenAirfield = nil
            loadAirfields()
        }
    }
    @Published private(set) var airfields: [Airfield] = []
    /// The airport tapped on the radar, whose name is showing.
    @Published var chosenAirfield: String?
    private var airfieldsFor: Coordinate?
    @Published private(set) var mapShapes: MapShapes?
    /// Why the last try at the map didn't work.
    @Published private(set) var mapProblem: String?
    @Published private(set) var history = History()
    @Published var style: MenuBarStyle { didSet { defaults.set(style.rawValue, forKey: "style"); refresh() } }
    @Published var receiverOn: Bool { didSet { defaults.set(receiverOn, forKey: "receiverOn"); resetReceiver() } }
    @Published var receiverAddress: String { didSet { defaults.set(receiverAddress, forKey: "receiverAddress"); resetReceiver() } }
    @Published var logging: Bool {
        didSet {
            defaults.set(logging, forKey: "logging")
            if !logging { log.add(finishAll()); logProblem = log.problem }
        }
    }
    @Published var logPath: String {
        didSet {
            defaults.set(logPath, forKey: "logPath")
            log.url = URL(fileURLWithPath: logPath)
            log.flush()
            logProblem = log.problem
            loadHistory()
        }
    }
    static let defaultLogPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Squawklet/sky-logbook.csv").path

    private var listening = false

    /// Recent positions of each plane, for the radar's trails.
    private(set) var trails: [String: [Coordinate]] = [:]

    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            if isOpen { feeds.opened(at: Date()); tick() } else { feeds.isOpen = false }
        }
    }

    let lookup: Lookup?
    let demo: Bool
    /// Set while drawing PNGs, which can't draw the AppKit view that catches scrolling and keys.
    var drawingSnapshot = false
    private let defaults: UserDefaults
    private let locator = CLLocationManager()
    private let internet = HTTPFetcher()
    /// A receiver on the home network answers at once or not at all.
    private let nearby = HTTPFetcher(timeout: 3, limit: 5)
    private let network = NWPathMonitor()
    private var networkWasDown = false
    private var feeds = FeedState()
    private var stations = StationTracker()
    private var visits = VisitTracker()
    private var log: LogFile
    private var legs: [String: Leg] = [:]
    private var locationTries = 0
    private var demoPlanes: [Aircraft] = []
    private var heights = HeightHistory()
    private let mapStore = MapStore()
    private var mapCenter: Coordinate?
    private var mapLoading = false
    private var mapRetry = Date.distantPast
    private let sound = NSSound(data: Ping.wav())
    private var openWindows: Set<String> = []
    private var label = MenuBarImage.Content.setup
    private var loop: Task<Void, Never>?
    private var voiceOverWatch: NSKeyValueObservation?

    init(demo: Bool = false) {
        self.demo = demo
        // Made-up mode gets settings of its own, so it can't change the real ones.
        let scratch = "io.github.squawklet.demo"
        if demo { UserDefaults.standard.removePersistentDomain(forName: scratch) }
        defaults = demo ? UserDefaults(suiteName: scratch) ?? .standard : .standard
        lookup = Self.dataFolder.flatMap { try? Lookup(folder: $0) }
        radius = defaults.object(forKey: "radius") as? Double ?? 10
        style = MenuBarStyle(rawValue: defaults.string(forKey: "style") ?? "") ?? .code
        receiverOn = defaults.bool(forKey: "receiverOn")
        receiverAddress = defaults.string(forKey: "receiverAddress") ?? ""
        logging = defaults.object(forKey: "logging") as? Bool ?? true
        let path = defaults.string(forKey: "logPath") ?? Self.defaultLogPath
        logPath = path
        log = LogFile(url: URL(fileURLWithPath: path))
        zoom = defaults.object(forKey: "zoom") as? Double
        up = defaults.double(forKey: "up")
        let colors = ColorTheme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .green
        theme = colors
        Phosphor.palette.theme = colors
        let other = defaults.bool(forKey: "firehawks")
        firehawks = other
        Phosphor.palette.firehawks = other
        let size = TextSize(rawValue: defaults.double(forKey: "textSize")) ?? .standard
        textSize = size
        TextSize.now = size
        ping = defaults.bool(forKey: "ping")
        shortcut = defaults.object(forKey: "shortcut") as? Bool ?? true
        shortcutKeys = defaults.data(forKey: "shortcutKeys").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
        mapOn = defaults.bool(forKey: "mapOn")
        airportsOn = defaults.object(forKey: "airportsOn") as? Bool ?? true
        if let data = defaults.data(forKey: "stations"), let saved = try? JSONDecoder().decode([Station: StationTracker.Saved].self, from: data) {
            stations = StationTracker(saved: saved)
        }
        super.init()
        drawItem()
        watchAccessibility()
        if demo { startDemo(); return }
        pause = UpdatePause(saved: (defaults.object(forKey: "pausedUntil") as? Double).map(Date.init(timeIntervalSinceReferenceDate:)), now: Date())
        setHotKey()
        loadHistory()
        loadPlace()
        locator.delegate = self
        // Before the first request goes out, in case location was turned off while the app wasn't running.
        permissionChanged()
        lookAgain()
        feeds.setReceiver(receiverOn ? receiverAddress : nil, at: Date())
        network.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(up: up) }
        }
        network.start(queue: DispatchQueue(label: "squawklet.network"))
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(closeLog), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(closeLog), name: NSApplication.willTerminateNotification, object: nil)
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                try? await Task.sleep(for: .seconds(self.isOpen ? 1 : 3))
            }
        }
    }

    // MARK: Accessibility settings

    private func watchAccessibility() {
        strongContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        voiceOver = NSWorkspace.shared.isVoiceOverEnabled
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChanged),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        voiceOverWatch = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            Task { @MainActor in self?.voiceOverChanged() }
        }
    }

    @objc private func displayOptionsChanged() {
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if strong != strongContrast { strongContrast = strong }
    }

    private func voiceOverChanged() {
        voiceOver = NSWorkspace.shared.isVoiceOverEnabled
        setHotKey()
    }

    /// Off while VoiceOver is on, if it would take keys that VoiceOver uses.
    private func setHotKey() {
        guard !demo else { return }
        let on = shortcut && !choosingShortcut && !(voiceOver && shortcutKeys.clashesWithVoiceOver)
        shortcutTaken = !HotKey.shared.set(on ? shortcutKeys : nil)
    }

    /// For drawing pictures of how it looks with Increase Contrast.
    func showStrongContrast(_ on: Bool) { strongContrast = on }

    private static var dataFolder: URL? {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Data")
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Data")
        return [bundled, local].compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("routes.bin").path) }
    }

    private func networkChanged(up: Bool) {
        if up, networkWasDown { retryNow() }
        networkWasDown = !up
    }

    func retryNow() {
        feeds.retryNow(at: Date())
        tick()
    }

    /// Writes out visits still under way, before quitting or sleeping.
    @objc private func closeLog() {
        let done = finishAll()
        guard logging else { return }
        log.add(done)
        logProblem = log.problem
    }

    private func finishAll() -> [LogEntry] {
        let done = visits.closeAll(at: Date())
        history.add(done)
        return done
    }

    private func loadHistory() {
        history = History(csv: (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? "")
    }

    @objc private func woke() {
        feeds.retryNow(at: Date())
        lookAgain()
    }

    // MARK: Location

    func useMyLocation() {
        place.ask()
        locationState = .asking
        switch locator.authorizationStatus {
        case .notDetermined: locator.requestWhenInUseAuthorization()
        case .denied, .restricted: locationState = .denied
        default: locate()
        }
        // Location Services can simply never answer; don't leave "Finding You…" up forever.
        locationTries += 1
        let attempt = locationTries
        Task {
            try? await Task.sleep(for: .seconds(30))
            if attempt == locationTries, locationState == .asking { locationState = home == nil ? .failed : .ready }
        }
    }

    private func locate() {
        locator.desiredAccuracy = place.isPrecise ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
        locator.requestLocation()
    }

    func chooseHome(_ spot: Coordinate) {
        place.choose(spot)
        moved()
    }

    /// Whether to look again each time the Mac wakes.
    var follows: Bool {
        get { place.follows }
        set {
            place.follow(newValue)
            savePlace()
            if newValue { useMyLocation() }
        }
    }

    /// Whether to use the Mac's exact position rather than one within about 250 feet. Neither is ever sent.
    var precise: Bool {
        get { place.isPrecise }
        set {
            place.setPrecise(newValue)
            savePlace()
            if newValue {
                useMyLocation()
            } else if home != nil {
                if locationState == .asking { locationState = .ready }
                tick()
            }
        }
    }

    /// Location was turned off, and the person would still like to use the spot we have.
    func keepSpot() {
        place.keepSpot()
        moved()
    }

    private func lookAgain() {
        if place.lookAgain() { locate() }
    }

    private func permissionChanged() {
        let now: PlaceState.Permission
        switch locator.authorizationStatus {
        case .notDetermined: now = .undecided
        case .denied, .restricted: now = .denied
        default: now = .allowed
        }
        let wasPaused = place.isPaused
        if place.permission(now) {
            locationState = .asking
            locate()
        } else if now == .denied, locationState == .asking {
            locationState = .denied
        } else if now == .allowed, locationState == .denied {
            locationState = home == nil ? .unset : .ready
        }
        if place.isPaused, !wasPaused { stopUsingHome() } else if wasPaused, !place.isPaused { moved() }
    }

    /// Home is somewhere new, or in use again.
    private func moved() {
        savePlace()
        guard let home, let area = place.area else { return }
        feeds.setPlace(area, at: Date())
        locationState = .ready
        if let shapes = mapCenter, Geo.miles(shapes, home) > 0.05 { dropMap() }
        tick()
    }

    // MARK: Pausing

    func pauseUpdates(forAnHour: Bool) {
        if forAnHour { pause.forAnHour(from: Date()) } else { pause.untilResumed() }
        savePause()
        // Planes already in sight are logged up to now.
        closeLog()
        feeds.forgetPlanes()
        forgetSky()
    }

    func resumeUpdates() {
        pause.resume()
        savePause()
        tick()
    }

    private func savePause() {
        if let until = pause.until { defaults.set(until.timeIntervalSinceReferenceDate, forKey: "pausedUntil") }
        else { defaults.removeObject(forKey: "pausedUntil") }
    }

    /// Stops everything that uses home, but remembers it.
    private func stopUsingHome() {
        feeds.clearPlace()
        forgetSky()
    }

    private func forgetSky() {
        trails = [:]
        passed = []
        sky = Sky()
        stationsAbove = []
        nextPass = nil
        selected = nil
        listening = false
        updatedAt = nil
        refresh()
    }

    private func dropMap() {
        mapCenter = nil
        mapShapes = nil
        mapRetry = .distantPast
    }

    private func loadPlace() {
        let precise = defaults.bool(forKey: "precise")
        guard let lat = defaults.object(forKey: "lat") as? Double, let lon = defaults.object(forKey: "lon") as? Double else {
            place.setPrecise(precise)
            return
        }
        // Earlier versions kept every decimal place, and followed the Mac without asking.
        let old = defaults.bool(forKey: "automatic")
        defaults.removeObject(forKey: "automatic")
        let area = (defaults.array(forKey: "area") as? [Double]).flatMap { $0.count == 2 ? Coordinate($0[0], $0[1]) : nil }
        place = PlaceState(home: Coordinate(lat, lon), area: area, fromMac: old || defaults.bool(forKey: "fromMac"), follows: defaults.bool(forKey: "follows"),
                           isPrecise: precise, accuracy: defaults.object(forKey: "accuracy") as? Double)
        savePlace()
        locationState = .ready
        if let area = place.area { feeds.setPlace(area, at: Date()) }
    }

    private func savePlace() {
        // Kept even with no home yet, since macOS may take a while to say where that is.
        if place.isPrecise { defaults.set(true, forKey: "precise") } else { defaults.removeObject(forKey: "precise") }
        if let accuracy = place.accuracy { defaults.set(accuracy, forKey: "accuracy") } else { defaults.removeObject(forKey: "accuracy") }
        guard let home, let area = place.area else {
            for key in ["lat", "lon", "area", "fromMac", "follows", "automatic"] { defaults.removeObject(forKey: key) }
            return
        }
        defaults.set(home.lat, forKey: "lat")
        defaults.set(home.lon, forKey: "lon")
        defaults.set([area.lat, area.lon], forKey: "area")
        defaults.set(place.fromMac, forKey: "fromMac")
        defaults.set(place.follows, forKey: "follows")
    }

    /// Forgets where home is, here and on disk.
    func clearLocation() {
        // Visits under way belong in the logbook, if there is one.
        closeLog()
        place.clear()
        savePlace()
        stopUsingHome()
        dropMap()
        mapStore.erase()
        airfields = []
        airfieldsFor = nil
        chosenAirfield = nil
        locationState = .unset
    }

    /// Forgets everything personal. The logbook goes only if asked for.
    func clearEverything(logbookToo: Bool) {
        if logbookToo { _ = visits.closeAll(at: Date()) }
        clearLocation()
        receiverOn = false
        receiverAddress = ""
        stations = StationTracker()
        haveStationData = false
        defaults.removeObject(forKey: "stations")
        guard logbookToo else { return }
        log.erase()
        logProblem = log.problem
        loadHistory()
    }

    // MARK: Planes

    private func tick() {
        now = Date()
        if pause.expire(at: now) { savePause() }
        refresh()
        guard !demo, home != nil, !place.isPaused, !pause.isOn else { return }
        feeds.isOpen = isOpen
        feeds.isBusy = !sky.overhead.isEmpty || !sky.approaching.isEmpty
        loadMap()
        loadAirfields()
        for station in stations.due(at: now) {
            Task {
                guard let reply = await internet.text(station.elementsURL), home != nil, stations.accept(reply, for: station, at: Date()) else { return }
                defaults.set(try? JSONEncoder().encode(stations.saved), forKey: "stations")
            }
        }
        for request in feeds.due(at: now) {
            Task {
                let result = await (request.feed == .receiver ? nearby : internet).load(request.urls)
                feeds.finish(request, result, at: Date())
                if case .success(let answer) = result, !pause.isOn { remember(answer.planes) }
                refresh()
            }
        }
    }

    private func resetReceiver() {
        feeds.setReceiver(receiverOn ? receiverAddress : nil, at: Date())
        refresh()
    }

    private func remember(_ planes: [Aircraft]) {
        guard let area = place.area else { return }
        heights.record(planes.filter { Geo.miles(area, $0.position) <= Sky.searchMiles + 7 })
        // Measured from the area, not home, or where the trails stop in a shared picture would show where home is.
        for plane in planes where Geo.miles(area, plane.position) < max(radius + 15, scale) + 7 {
            var trail = trails[plane.hex] ?? []
            if trail.last.map({ Geo.miles($0, plane.position) > 0.3 }) ?? true { trail.append(plane.position) }
            trails[plane.hex] = trail.suffix(40)
        }
        let known = Set((demo ? demoPlanes : feeds.planes).map(\.hex))
        trails = trails.filter { known.contains($0.key) }
        heights.keep(only: known)
    }

    private func refresh() {
        if !demo {
            status = feeds.status(at: Date())
            receiverState = feeds.receiver
            updatedAt = feeds.lastData
        }
        guard let home, !place.isPaused else { show(.setup); return }
        if pause.isOn { show(.paused); return }
        let before = sky.overhead
        let time = Date()
        sky = Sky(demo ? demoPlanes : feeds.planes, home: home, radius: radius, at: time)
        let here = Set(sky.overhead.map(\.id))
        for gone in before where !here.contains(gone.id) {
            passed.removeAll { $0.id == gone.id }
            passed.insert(Passed(id: gone.id, flight: flight(gone), leg: leg(gone), lastSeen: Date()), at: 0)
        }
        passed.removeAll { here.contains($0.id) }
        passed = Array(passed.prefix(2))
        if let selected, !sky.nearby.contains(where: { $0.id == selected }) { self.selected = nil }
        // A plane that has just come overhead; not the ones already there when we started looking.
        if ping, !demo, listening, !here.subtracting(before.map(\.id)).isEmpty { sound?.play() }
        listening = !demo && updatedAt != nil
        if !demo {
            updateStations(home, at: time)
            record(at: time)
        }
        if legs.count > 500 { legs.removeAll() }

        // Trouble first, then the plane highest up. The menu bar is for planes only.
        if let trouble = sky.emergencies.first, let alert = trouble.aircraft.alert {
            let name = flight(trouble)
            show(.emergency(name.isAirline ? name.number : name.code))
            menuBarDescription = "Squawklet: \(alert.title), \(name.title), \(Int(trouble.miles.rounded())) miles away"
            return
        }

        guard let top = sky.overhead.first else {
            show(isOffline ? .offline : .quiet)
            return
        }
        let name = flight(top), more = sky.overhead.count - 1
        let small = Flight.isSmall(top.aircraft), heading = top.aircraft.track ?? 45
        switch style {
        case .code: show(.plane(name.code, second: nil, more: more, heading: heading, small: small))
        case .number: show(.plane(name.isAirline ? name.number : name.code, second: nil, more: more, heading: heading, small: small))
        case .route:
            let route = leg(top).map { "\($0.from.code)›\($0.to.code)" }
            show(.plane(name.isAirline ? name.number : name.code, second: route, more: more, heading: heading, small: small))
        }
        menuBarDescription = "Squawklet: \(name.title)" + (more > 0 ? " and \(more) more" : "")
    }

    private func show(_ content: MenuBarImage.Content) {
        let content = content.settled
        switch content {
        case .setup: menuBarDescription = "Squawklet: set your location"
        case .quiet: menuBarDescription = "Squawklet: no planes"
        case .offline: menuBarDescription = "Squawklet: no flight data"
        case .paused: menuBarDescription = "Squawklet: updates paused"
        case .plane, .emergency: break
        }
        guard content != label else { return }
        label = content
        drawItem()
    }

    private func drawItem() { menuBarImage = MenuBarImage.draw(label, hawk: firehawks) }

    private func updateStations(_ home: Coordinate, at time: Date) {
        stations.update(place: home, at: time)
        haveStationData = stations.hasData(at: time)
        stationsAbove = stations.above(place: home, at: time)
        nextPass = stations.nextVisible(after: time)
    }

    private func record(at time: Date) {
        for contact in sky.overhead { visits.saw(contact, flight: flight(contact), leg: leg(contact), at: time) }
        for pass in stations.passes where pass.start <= time && time <= pass.end { visits.saw(pass, at: time) }
        let done = visits.finished(at: time)
        if !done.isEmpty { history.add(done) }
        guard logging else { return }
        if !done.isEmpty { log.add(done) }
        // A file that couldn't be written is tried again every half minute.
        else if !log.waiting.isEmpty, Int(time.timeIntervalSince1970) % 30 < 3 { log.flush() }
        logProblem = log.problem
    }

    func showLogbook() {
        let file = URL(fileURLWithPath: logPath)
        if FileManager.default.fileExists(atPath: logPath) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            NSWorkspace.shared.open(file.deletingLastPathComponent())
        }
    }

    /// Made-up station and pass, for snapshots.
    func showDemoStation() {
        stationsAbove = [(.iss, SkyPoint(bearing: 225, elevation: 48, miles: 340, visible: true))]
        haveStationData = true
        refresh()
    }

    var isOffline: Bool {
        if case .down = status { return home != nil }
        return false
    }

    func flight(_ contact: Contact) -> Flight { Flight(contact.aircraft, lookup: lookup) }

    func leg(_ contact: Contact) -> Leg? {
        guard let call = contact.aircraft.callsign else { return nil }
        let key = contact.id + call
        if let known = legs[key] { return known }
        let found = lookup?.leg(callsign: call, at: contact.position, track: contact.aircraft.track)
        if let found { legs[key] = found }
        return found
    }

    var chosen: Contact? { sky.nearby.first { $0.id == selected } ?? sky.overhead.first }

    // MARK: Radar

    var scale: Double { zoom ?? radius }

    func zoomBy(_ factor: Double) { zoom = Zoom.apply(scale, factor: factor) }

    /// What the radar draws: everything within its range, and everything overhead.
    var onScope: [Contact] { sky.onScope(scale) }

    /// The sky as seen from the middle of the area home is in, for a picture to share. Real planes at their
    /// true distances would let anyone who looks them up work out where home is.
    func sharedRadar() -> SharedRadar? {
        guard let area = place.area else { return nil }
        let time = Date(), sky = Sky(demo ? demoPlanes : feeds.planes, home: area, radius: radius, at: time)
        let chosen = sky.onScope(scale).first { $0.id == selected } ?? sky.overhead.first
        return SharedRadar(home: area, sky: sky, stations: stations.above(place: area, at: time), chosen: chosen?.id)
    }

    /// Goes back to showing whatever's highest overhead. False if nothing was chosen.
    @discardableResult
    func clearSelection() -> Bool {
        guard selected != nil else { return false }
        selected = nil
        return true
    }

    func step(_ by: Int) {
        let list = onScope
        guard !list.isEmpty else { return }
        let at = list.firstIndex { $0.id == chosen?.id } ?? (by > 0 ? -1 : 0)
        selected = list[(at + by + list.count) % list.count].id
    }

    /// The panel and the radar window each say when they're on screen.
    func window(_ name: String, visible: Bool) {
        if visible { openWindows.insert(name) } else { openWindows.remove(name) }
        isOpen = !openWindows.isEmpty
    }

    /// The list ships with the app, so this needs no network and sends nothing.
    private func loadAirfields() {
        guard airportsOn, !demo, let home else { return }
        if let at = airfieldsFor, Geo.miles(at, home) < 1 { return }
        guard let folder = Self.dataFolder,
              let list = try? String(contentsOf: folder.appendingPathComponent("airfields.tsv"), encoding: .utf8) else { return }
        airfields = Airfield.near(home, miles: Sky.searchMiles, in: list)
        airfieldsFor = home
    }

    /// The radar's map button. The first time, says what turning the map on sends, and to whom.
    func toggleMap() {
        if !mapOn, !defaults.bool(forKey: "mapAgreed") {
            let alert = NSAlert()
            alert.messageText = "Show map lines?"
            alert.informativeText = "Squawklet will ask OpenStreetMap’s Overpass service for roads and towns, about once a month. It sends an approximate position, an area about 7 miles across, and like any website the service sees your IP address."
            alert.addButton(withTitle: "Show Map Lines")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        mapOn.toggle()
    }

    private func loadMap() {
        guard mapOn, !demo, !place.isPaused, let home, let area = place.area, mapShapes == nil, !mapLoading, Date() >= mapRetry else { return }
        if let saved = mapStore.saved(for: area, home: home) {
            mapShapes = MapShapes(saved, home: home)
            mapCenter = home
            return
        }
        mapLoading = true
        Task {
            let result = await mapStore.fetch(for: area, home: home)
            mapLoading = false
            // Home may have moved or been cleared while the map was on its way.
            guard self.home == home, place.area == area else { return }
            switch result {
            case let .success((map, reply)):
                mapStore.save(reply, for: area)
                mapShapes = MapShapes(map, home: home)
                mapCenter = home
                mapProblem = nil
            case let .failure(failure):
                // The service is shared and free, so a failure waits a while.
                mapProblem = failure.why
                mapRetry = Date().addingTimeInterval(600)
            }
        }
    }

    // MARK: Details

    func climb(_ contact: Contact) -> [Double] { heights.feet(contact.id) }

    func seen(_ contact: Contact) -> History.Seen {
        let name = flight(contact)
        return history.seen(hex: contact.aircraft.hex, flight: name.isAirline ? name.number : nil)
    }

    var today: History.Day {
        guard let home else { return History.Day() }
        return history.day(now, open: visits.current, home: home) { lookup?.airport(code: $0) }
    }

    /// Made-up past visits and map, for snapshots.
    func showDemoHistory() {
        guard let home else { return }
        var past: [LogEntry] = []
        for i in 0..<3 {
            var e = LogEntry(firstSeen: now.addingTimeInterval(Double(-i) * 90_000 - 600), lastSeen: now)
            e.flight = "AA2437"; e.hex = "d1"; e.from = "ORD"; e.altitudeFeet = 36000
            past.append(e)
        }
        history = History(past)
        var map = MapData()
        map.lines = [MapData.Line(isRunway: false, points: [Geo.move(home, bearing: 250, miles: 14), home, Geo.move(home, bearing: 80, miles: 14)]),
                     MapData.Line(isRunway: true, points: [Geo.move(home, bearing: 140, miles: 6), Geo.move(home, bearing: 150, miles: 7)])]
        airfields = [Airfield(code: "SLN", name: "Salina Regional", position: Geo.move(home, bearing: 110, miles: 9), rank: 1),
                     Airfield(code: "3K8", name: "Comanche County", position: Geo.move(home, bearing: 210, miles: 5), rank: 2)]
        airportsOn = true
        chosenAirfield = airfields[1].id
        map.towns = [MapData.Town(name: "Lindsborg", position: Geo.move(home, bearing: 30, miles: 7), isCity: false)]
        mapShapes = MapShapes(map, home: home)
        mapOn = true
    }

    // MARK: Made-up planes, for trying the look without a location (--demo)

    private func startDemo() {
        place.choose(Demo.home)
        locationState = .ready
        loop = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled {
                guard let self else { return }
                self.setPlanes(Demo.planes(at: Date().timeIntervalSince(start)))
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func setPlanes(_ planes: [Aircraft]) {
        now = Date()
        demoPlanes = planes
        status = .live(internet: .adsbfi, receiver: false)
        updatedAt = now
        remember(planes)
        refresh()
    }

    /// For snapshots of the no-data screen.
    func showDown(_ problem: Problem) {
        demoPlanes = []
        status = .down(problem, lastData: now.addingTimeInterval(-180), nextTry: now.addingTimeInterval(40))
        updatedAt = now.addingTimeInterval(-180)
        refresh()
    }

    func setTrails(_ made: [String: [Coordinate]]) { trails = made }
}

extension AppModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in permissionChanged() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // macOS marks an answer it can't stand behind with a negative accuracy.
        guard let fix = locations.last, fix.horizontalAccuracy >= 0 else { return }
        let spot = Coordinate(fix.coordinate.latitude, fix.coordinate.longitude), accuracy = fix.horizontalAccuracy
        Task { @MainActor in if place.found(spot, accuracy: accuracy) { moved() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in if locationState == .asking { locationState = home == nil ? .failed : .ready } }
    }
}
