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

@MainActor
final class AppModel: NSObject, ObservableObject {
    enum LocationState: Equatable { case unset, asking, denied, failed, ready }

    @Published private(set) var sky = Sky()
    @Published private(set) var home: Coordinate?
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
    @Published var theme: ColorTheme { didSet { Phosphor.theme = theme; defaults.set(theme.rawValue, forKey: "theme") } }
    @Published var ping: Bool { didSet { defaults.set(ping, forKey: "ping"); if ping { sound?.play() } } }
    @Published var shortcut: Bool { didSet { defaults.set(shortcut, forKey: "shortcut"); HotKey.shared.set(shortcut) } }
    @Published var mapOn: Bool {
        didSet {
            defaults.set(mapOn, forKey: "mapOn")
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
        Phosphor.theme = colors
        ping = defaults.bool(forKey: "ping")
        shortcut = defaults.object(forKey: "shortcut") as? Bool ?? true
        mapOn = defaults.bool(forKey: "mapOn")
        airportsOn = defaults.object(forKey: "airportsOn") as? Bool ?? true
        if let data = defaults.data(forKey: "stations"), let saved = try? JSONDecoder().decode([Station: StationTracker.Saved].self, from: data) {
            stations = StationTracker(saved: saved)
        }
        super.init()
        if demo { startDemo(); return }
        HotKey.shared.set(shortcut)
        loadHistory()
        if let lat = defaults.object(forKey: "lat") as? Double, let lon = defaults.object(forKey: "lon") as? Double {
            home = Coordinate(lat, lon)
            locationState = .ready
            feeds.setPlace(Coordinate(lat, lon), at: Date())
        }
        locator.delegate = self
        locator.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if defaults.bool(forKey: "automatic") { locator.requestLocation() }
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
        if defaults.bool(forKey: "automatic") { locator.requestLocation() }
    }

    // MARK: Location

    func useMyLocation() {
        locationState = .asking
        switch locator.authorizationStatus {
        case .notDetermined: locator.requestWhenInUseAuthorization()
        case .denied, .restricted: locationState = .denied
        default: locator.requestLocation()
        }
        // Location Services can simply never answer; don't leave "Finding You…" up forever.
        locationTries += 1
        let attempt = locationTries
        Task {
            try? await Task.sleep(for: .seconds(30))
            if attempt == locationTries, locationState == .asking { locationState = home == nil ? .failed : .ready }
        }
    }

    func setHome(_ place: Coordinate, automatic: Bool) {
        defaults.set(automatic, forKey: "automatic")
        defaults.set(place.lat, forKey: "lat")
        defaults.set(place.lon, forKey: "lon")
        feeds.setPlace(place, at: Date())
        home = place
        locationState = .ready
        if let shapes = mapCenter, Geo.miles(shapes, place) > 1 { mapCenter = nil; mapShapes = nil; mapRetry = .distantPast }
        tick()
    }

    // MARK: Planes

    private func tick() {
        now = Date()
        refresh()
        guard !demo, home != nil else { return }
        feeds.isOpen = isOpen
        feeds.isBusy = !sky.overhead.isEmpty || !sky.approaching.isEmpty
        loadMap()
        loadAirfields()
        for station in stations.due(at: now) {
            Task {
                guard let reply = await internet.text(station.elementsURL), stations.accept(reply, for: station, at: Date()) else { return }
                defaults.set(try? JSONEncoder().encode(stations.saved), forKey: "stations")
            }
        }
        for request in feeds.due(at: now) {
            Task {
                let result = await (request.feed == .receiver ? nearby : internet).load(request.urls)
                feeds.finish(request, result, at: Date())
                if case .success(let answer) = result { remember(answer.planes) }
                refresh()
            }
        }
    }

    private func resetReceiver() {
        feeds.setReceiver(receiverOn ? receiverAddress : nil, at: Date())
        refresh()
    }

    private func remember(_ planes: [Aircraft]) {
        guard let home else { return }
        heights.record(planes.filter { Geo.miles(home, $0.position) <= Sky.searchMiles })
        for plane in planes where Geo.miles(home, plane.position) < max(radius + 15, scale) {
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
        guard let home else { show(.setup); return }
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

        // Trouble first, then a station you can see, then the plane highest up.
        if let trouble = sky.emergencies.first, let alert = trouble.aircraft.alert {
            let name = flight(trouble)
            show(.emergency(name.isAirline ? name.number : name.code))
            menuBarDescription = "Squawklet: \(alert.title), \(name.title), \(Int(trouble.miles.rounded())) miles away"
            return
        }
        if let seen = stationsAbove.first(where: { $0.point.visible }) {
            show(.station(seen.station.name, more: sky.overhead.count))
            menuBarDescription = "Squawklet: \(seen.station.name) is visible now"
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
        case .plane, .emergency, .station: break
        }
        guard content != label else { return }
        label = content
        menuBarImage = MenuBarImage.draw(content)
    }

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
    var onScope: [Contact] {
        let here = Set(sky.overhead.map(\.id))
        return sky.overhead + sky.nearby.filter { !here.contains($0.id) && $0.miles <= scale }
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

    private func loadMap() {
        guard mapOn, !demo, let home, mapShapes == nil, !mapLoading, Date() >= mapRetry else { return }
        if let saved = mapStore.saved(for: home) {
            mapShapes = MapShapes(saved, home: home)
            mapCenter = home
            return
        }
        mapLoading = true
        Task {
            let result = await mapStore.fetch(for: home)
            mapLoading = false
            switch result {
            case let .success(map):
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
        chosenAirfield = airfields[1].id
        airportsOn = true
        map.towns = [MapData.Town(name: "Lindsborg", position: Geo.move(home, bearing: 30, miles: 7), isCity: false)]
        mapShapes = MapShapes(map, home: home)
        mapOn = true
    }

    // MARK: Made-up planes, for trying the look without a location (--demo)

    private func startDemo() {
        home = Demo.home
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
        Task { @MainActor in
            guard locationState == .asking || locationState == .denied else { return }
            switch locator.authorizationStatus {
            case .notDetermined: break
            case .denied, .restricted: locationState = .denied
            default: locationState = .asking; locator.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        let place = Coordinate(c.latitude, c.longitude)
        Task { @MainActor in setHome(place, automatic: true) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in if locationState == .asking { locationState = home == nil ? .failed : .ready } }
    }
}
