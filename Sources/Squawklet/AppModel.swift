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
    @Published var style: MenuBarStyle { didSet { defaults.set(style.rawValue, forKey: "style"); refresh() } }
    @Published var receiverOn: Bool { didSet { defaults.set(receiverOn, forKey: "receiverOn"); resetReceiver() } }
    @Published var receiverAddress: String { didSet { defaults.set(receiverAddress, forKey: "receiverAddress"); resetReceiver() } }
    @Published var logging: Bool {
        didSet {
            defaults.set(logging, forKey: "logging")
            if !logging { closeLog() }
        }
    }
    @Published var logPath: String {
        didSet {
            defaults.set(logPath, forKey: "logPath")
            log.url = URL(fileURLWithPath: logPath)
            log.flush()
            logProblem = log.problem
        }
    }
    static let defaultLogPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Squawklet/sky-logbook.csv").path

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
    private let defaults = UserDefaults.standard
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
    private var label = MenuBarImage.Content.setup
    private var loop: Task<Void, Never>?

    init(demo: Bool = false) {
        self.demo = demo
        lookup = Self.dataFolder.flatMap { try? Lookup(folder: $0) }
        radius = defaults.object(forKey: "radius") as? Double ?? 10
        style = MenuBarStyle(rawValue: defaults.string(forKey: "style") ?? "") ?? .code
        receiverOn = defaults.bool(forKey: "receiverOn")
        receiverAddress = defaults.string(forKey: "receiverAddress") ?? ""
        logging = defaults.object(forKey: "logging") as? Bool ?? true
        let path = defaults.string(forKey: "logPath") ?? Self.defaultLogPath
        logPath = path
        log = LogFile(url: URL(fileURLWithPath: path))
        if let data = defaults.data(forKey: "stations"), let saved = try? JSONDecoder().decode([Station: StationTracker.Saved].self, from: data) {
            stations = StationTracker(saved: saved)
        }
        super.init()
        if demo { startDemo(); return }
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
        log.add(visits.closeAll(at: Date()))
        logProblem = log.problem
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
        tick()
    }

    // MARK: Planes

    private func tick() {
        now = Date()
        refresh()
        guard !demo, home != nil else { return }
        feeds.isOpen = isOpen
        feeds.isBusy = !sky.overhead.isEmpty || !sky.approaching.isEmpty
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
        for plane in planes where Geo.miles(home, plane.position) < radius + 15 {
            var trail = trails[plane.hex] ?? []
            if trail.last.map({ Geo.miles($0, plane.position) > 0.3 }) ?? true { trail.append(plane.position) }
            trails[plane.hex] = trail.suffix(40)
        }
        let known = Set((demo ? demoPlanes : feeds.planes).map(\.hex))
        trails = trails.filter { known.contains($0.key) }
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
        if let selected, !here.contains(selected) { self.selected = nil }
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
        guard logging else { return }
        for contact in sky.overhead { visits.saw(contact, flight: flight(contact), leg: leg(contact), at: time) }
        for pass in stations.passes where pass.start <= time && time <= pass.end { visits.saw(pass, at: time) }
        let done = visits.finished(at: time)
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

    var chosen: Contact? { sky.overhead.first { $0.id == selected } ?? sky.overhead.first }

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
