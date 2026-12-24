import Foundation

public struct Airport: Equatable, Sendable {
    public var code: String
    public var city: String
    public var position: Coordinate

    public init(code: String, city: String, position: Coordinate) {
        self.code = code; self.city = city; self.position = position
    }
}

public struct Airline: Equatable, Sendable {
    public var code: String
    public var name: String
}

public struct Leg: Equatable, Sendable {
    public var from: Airport
    public var to: Airport

    public func progress(at p: Coordinate) -> Double {
        let done = Geo.miles(from.position, p), left = Geo.miles(p, to.position)
        return done + left > 0 ? done / (done + left) : 0
    }

    /// Flight numbers get reused, so a published route is only believed when the
    /// plane is near the line between the airports and heading along it.
    public func fits(_ p: Coordinate, track: Double?) -> Bool {
        let whole = Geo.miles(from.position, to.position)
        let done = Geo.miles(from.position, p), left = Geo.miles(p, to.position)
        guard done + left - whole <= max(60, whole * 0.08) else { return false }
        guard min(done, left) >= 40, let track else { return true }
        return Geo.turn(track, Geo.bearing(p, to.position)) < 60
    }
}

/// Airlines, airports and routes that ship with the app (see scripts/build_data.py).
public final class Lookup: @unchecked Sendable {
    private let airlines: [String: Airline]
    private let airports: [String: Airport]
    private let byCode: [String: Airport]
    private let routes: Data
    private let count: Int
    private static let header = 8, record = 12

    public init(folder: URL) throws {
        func table(_ name: String) throws -> [[String]] {
            try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
                .split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        }
        airlines = Dictionary(try table("airlines.tsv").filter { $0.count == 3 }.map {
            ($0[0], Airline(code: Self.shortCode(icao: $0[0], iata: $0[1]), name: Self.shortName(icao: $0[0], $0[2])))
        }, uniquingKeysWith: { a, _ in a })
        airports = Dictionary(try table("airports.tsv").compactMap { f in
            guard f.count == 5, let lat = Double(f[3]), let lon = Double(f[4]) else { return nil }
            return (f[0], Airport(code: f[1].isEmpty ? f[0] : f[1], city: f[2], position: Coordinate(lat, lon)))
        }, uniquingKeysWith: { a, _ in a })
        byCode = Dictionary(airports.values.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
        routes = try Data(contentsOf: folder.appendingPathComponent("routes.bin"), options: .mappedIfSafe)
        guard routes.count >= Self.header, routes.prefix(4) == Data("OVH1".utf8) else { throw FeedParser.BadFeed() }
        count = Self.uint32(routes, 4)
        guard routes.count >= Self.header + count * Self.record else { throw FeedParser.BadFeed() }
    }

    public func airline(icao: String) -> Airline? { airlines[icao] }

    /// By the code shown in the app, which is what the logbook records.
    public func airport(code: String) -> Airport? { byCode[code] }

    public func route(callsign: String) -> [Airport] {
        var key = Array(callsign.utf8)
        guard (1...8).contains(key.count) else { return [] }
        key += Array(repeating: 0, count: 8 - key.count)
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2, at = Self.header + mid * Self.record
            let found = Array(routes[at..<at + 8])
            if found == key {
                let text = Self.header + count * Self.record + Self.uint32(routes, at + 8)
                guard text < routes.count, text + 1 + Int(routes[text]) <= routes.count else { return [] }
                return String(decoding: routes[text + 1..<text + 1 + Int(routes[text])], as: UTF8.self)
                    .split(separator: "-").compactMap { airports[String($0)] }
            }
            if found.lexicographicallyPrecedes(key) { low = mid + 1 } else { high = mid }
        }
        return []
    }

    /// The part of the published route this plane is actually flying, if any.
    public func leg(callsign: String, at p: Coordinate, track: Double?) -> Leg? {
        let stops = route(callsign: callsign)
        return zip(stops, stops.dropFirst()).map { Leg(from: $0, to: $1) }.first { $0.fits(p, track: track) }
    }

    private static func uint32(_ d: Data, _ at: Int) -> Int {
        (0..<4).reduce(0) { $0 | Int(d[at + $1]) << (8 * $1) }
    }

    /// Two-letter codes people know from tickets. Codes with digits mostly aren't, so those use the longer code.
    static func shortCode(icao: String, iata: String) -> String {
        if ["B6", "F9", "G4"].contains(iata) { return iata }
        return iata.count == 2 && iata.allSatisfy(\.isLetter) ? iata : icao
    }

    static func shortName(icao: String, _ name: String) -> String {
        if let known = ["UPS": "UPS", "FDX": "FedEx", "KLM": "KLM", "RCH": "Air Force Reach"][icao] { return known }
        for ending in [" Air Lines", " Airlines", " Airways"] where name.hasSuffix(ending) && name.count > ending.count + 3 {
            return String(name.dropLast(ending.count))
        }
        return name
    }
}
