import Foundation

public enum Station: Int, CaseIterable, Sendable, Codable {
    case iss = 25544, tiangong = 48274

    public var name: String { self == .iss ? "ISS" : "Tiangong" }

    public var elementsURL: URL { URL(string: "https://celestrak.org/NORAD/elements/gp.php?CATNR=\(rawValue)&FORMAT=TLE")! }
}

/// Where something in orbit is, as seen from the ground.
public struct SkyPoint: Equatable, Sendable {
    public var bearing: Double
    public var elevation: Double
    public var miles: Double
    /// Lit by the sun while the ground is dark, so it can be seen by eye.
    public var visible: Bool

    public init(bearing: Double, elevation: Double, miles: Double, visible: Bool) {
        self.bearing = bearing; self.elevation = elevation; self.miles = miles; self.visible = visible
    }
}

public struct StationPass: Equatable, Sendable, Identifiable {
    public var id: String { "\(station.rawValue)-\(Int(peak.timeIntervalSince1970 / 600))" }
    public var station: Station
    public var start: Date
    public var peak: Date
    public var end: Date
    public var maxElevation: Double
    public var startBearing: Double
    public var peakBearing: Double
    public var endBearing: Double
    /// When it can be seen by eye, if at all.
    public var visibleFrom: Date?
    public var visibleTo: Date?
    public var isVisible: Bool { visibleFrom != nil }
}

public enum Celestial {
    static func julian(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 }

    /// How far the Earth has turned (Greenwich mean sidereal time), radians.
    static func siderealAngle(_ date: Date) -> Double {
        let t = (julian(date) - 2451545) / 36525
        let seconds = 67310.54841 + (876600 * 3600 + 8640184.812866) * t + 0.093104 * t * t - 6.2e-6 * t * t * t
        let angle = (seconds / 240 * .pi / 180).truncatingRemainder(dividingBy: 2 * .pi)
        return angle < 0 ? angle + 2 * .pi : angle
    }

    /// Unit vector toward the sun, good to a small fraction of a degree.
    static func sun(_ date: Date) -> (x: Double, y: Double, z: Double) {
        let d = julian(date) - 2451545, rad = Double.pi / 180
        let g = (357.529 + 0.98560028 * d) * rad, q = 280.459 + 0.98564736 * d
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad, e = (23.439 - 0.00000036 * d) * rad
        return (cos(l), cos(e) * sin(l), sin(e) * sin(l))
    }

    /// Unit "up" and position (km) of a spot on the ground, in the same turning frame as satellites.
    private static func ground(_ place: Coordinate, _ date: Date) -> (p: (Double, Double, Double), lat: Double, lon: Double) {
        let lat = place.lat * .pi / 180, lon = place.lon * .pi / 180 + siderealAngle(date)
        let a = 6378.137, e2 = 0.00669437999014
        let n = a / (1 - e2 * sin(lat) * sin(lat)).squareRoot()
        return ((n * cos(lat) * cos(lon), n * cos(lat) * sin(lon), n * (1 - e2) * sin(lat)), lat, lon)
    }

    public static func sunElevation(at place: Coordinate, _ date: Date) -> Double {
        let g = ground(place, date), s = sun(date)
        let up = cos(g.lat) * cos(g.lon) * s.x + cos(g.lat) * sin(g.lon) * s.y + sin(g.lat) * s.z
        return asin(max(-1, min(1, up))) * 180 / .pi
    }

    public static func look(_ orbit: Orbit, from place: Coordinate, at date: Date) -> SkyPoint? {
        guard let sat = orbit.position(at: date) else { return nil }
        let g = ground(place, date)
        let dx = sat.x - g.p.0, dy = sat.y - g.p.1, dz = sat.z - g.p.2
        let east = -sin(g.lon) * dx + cos(g.lon) * dy
        let north = -sin(g.lat) * cos(g.lon) * dx - sin(g.lat) * sin(g.lon) * dy + cos(g.lat) * dz
        let up = cos(g.lat) * cos(g.lon) * dx + cos(g.lat) * sin(g.lon) * dy + sin(g.lat) * dz
        let range = (dx * dx + dy * dy + dz * dz).squareRoot()
        let elevation = asin(up / range) * 180 / .pi

        let s = sun(date)
        let along = sat.x * s.x + sat.y * s.y + sat.z * s.z
        let off = (pow(sat.x - along * s.x, 2) + pow(sat.y - along * s.y, 2) + pow(sat.z - along * s.z, 2)).squareRoot()
        let sunlit = along > 0 || off > 6378.137
        return SkyPoint(bearing: Geo.wrap(atan2(east, north) * 180 / .pi), elevation: elevation, miles: range / 1.609344,
                        visible: sunlit && elevation > 0 && sunElevation(at: place, date) < -6)
    }

    public static let minimumElevation = 10.0

    /// Passes that climb above 10° between `from` and `to`, including one already under way.
    public static func passes(_ orbit: Orbit, station: Station, over place: Coordinate, from: Date, to: Date) -> [StationPass] {
        var found: [StationPass] = []
        var current: StationPass?
        // Start early so that a pass in progress has its true beginning.
        var time = from.addingTimeInterval(-900)
        while time <= to || current != nil {
            guard let point = look(orbit, from: place, at: time) else { break }
            if point.elevation >= minimumElevation {
                if current == nil {
                    current = StationPass(station: station, start: time, peak: time, end: time, maxElevation: point.elevation,
                                          startBearing: point.bearing, peakBearing: point.bearing, endBearing: point.bearing)
                }
                current!.end = time
                current!.endBearing = point.bearing
                if point.elevation > current!.maxElevation {
                    current!.maxElevation = point.elevation
                    current!.peak = time
                    current!.peakBearing = point.bearing
                }
                if point.visible {
                    current!.visibleFrom = current!.visibleFrom ?? time
                    current!.visibleTo = time
                }
            } else if let pass = current {
                if pass.end > from { found.append(pass) }
                current = nil
            }
            time += 5
            if time > to.addingTimeInterval(1800) { break }
        }
        return found
    }
}

/// Keeps the stations' orbit data reasonably fresh and works out their passes.
/// Like `FeedState`, it does no networking or file work itself.
public struct StationTracker: Sendable {
    /// Orbit data older than this gives times too rough to show.
    public static let usableFor: TimeInterval = 10 * 86400
    static let refreshEvery: TimeInterval = 12 * 3600
    /// The data's publisher asks not to be asked more often than this.
    static let retryEvery: TimeInterval = 2 * 3600

    public struct Saved: Codable, Equatable, Sendable {
        public var lines: [String]
        public var fetched: Date
    }

    public private(set) var saved: [Station: Saved] = [:]
    private var orbits: [Station: Orbit] = [:]
    private var asked: [Station: Date] = [:]
    public private(set) var passes: [StationPass] = []
    private var computedFor: (place: Coordinate, at: Date)?

    public init(saved: [Station: Saved] = [:]) {
        for (station, entry) in saved { _ = accept(entry.lines.joined(separator: "\n"), for: station, at: entry.fetched) }
    }

    /// Which stations' data to fetch now.
    public mutating func due(at now: Date) -> [Station] {
        Station.allCases.filter { station in
            if let have = saved[station], now.timeIntervalSince(have.fetched) < Self.refreshEvery, now >= have.fetched { return false }
            if let last = asked[station], abs(now.timeIntervalSince(last)) < Self.retryEvery { return false }
            asked[station] = now
            return true
        }
    }

    /// Takes a reply in TLE form. Returns false, keeping what it had, if the reply is no good.
    @discardableResult
    public mutating func accept(_ reply: String, for station: Station, at now: Date) -> Bool {
        let lines = reply.split(whereSeparator: \.isNewline).map(String.init)
        guard let i = lines.firstIndex(where: { $0.hasPrefix("1 ") }), i + 1 < lines.count,
              let orbit = try? Orbit(line1: lines[i], line2: lines[i + 1]), orbit.number == station.rawValue else { return false }
        orbits[station] = orbit
        saved[station] = Saved(lines: [lines[i], lines[i + 1]], fetched: now)
        computedFor = nil
        return true
    }

    private func usable(at now: Date) -> [Station: Orbit] {
        orbits.filter { abs(now.timeIntervalSince($0.value.epoch)) < Self.usableFor }
    }

    public func hasData(at now: Date) -> Bool { !usable(at: now).isEmpty }

    /// Recomputes the next two days of passes when they're stale or you've moved.
    public mutating func update(place: Coordinate, at now: Date) {
        if let done = computedFor, Geo.miles(done.place, place) < 5, abs(now.timeIntervalSince(done.at)) < 3600 { return }
        computedFor = (place, now)
        passes = usable(at: now).flatMap { station, orbit in
            Celestial.passes(orbit, station: station, over: place, from: now, to: now.addingTimeInterval(48 * 3600))
        }.sorted { $0.start < $1.start }
    }

    /// Stations above 10° right now.
    public func above(place: Coordinate, at now: Date) -> [(station: Station, point: SkyPoint)] {
        usable(at: now).sorted { $0.key.rawValue < $1.key.rawValue }.compactMap { station, orbit in
            guard let point = Celestial.look(orbit, from: place, at: now), point.elevation >= Celestial.minimumElevation else { return nil }
            return (station, point)
        }
    }

    public func nextVisible(after now: Date) -> StationPass? {
        passes.filter { ($0.visibleTo ?? .distantPast) > now }.min { $0.visibleFrom! < $1.visibleFrom! }
    }
}
