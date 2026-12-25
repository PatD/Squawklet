import Foundation

public struct Aircraft: Equatable, Sendable, Identifiable {
    public var id: String { hex }
    public var hex: String
    public var callsign: String?
    public var registration: String?
    public var type: String?
    public var typeName: String?
    public var position: Coordinate
    public var fixedAt: Date
    public var altitudeFeet: Double?
    public var onGround = false
    public var speedKnots: Double?
    public var track: Double?
    public var military = false
    /// The broadcast's kind of aircraft, such as "A7" for a helicopter.
    public var category: String?
    /// Year built, when the feed's aircraft database knows it.
    public var year: Int?
    /// Feet per minute; positive is climbing.
    public var verticalRate: Double?
    public var squawk: String?
    /// The broadcast's own emergency field, such as "none" or "general".
    public var emergencyField: String?
    public var alert: Emergency? { Emergency(squawk: squawk, field: emergencyField) }

    public init(hex: String, callsign: String? = nil, registration: String? = nil, type: String? = nil, typeName: String? = nil,
                position: Coordinate, fixedAt: Date, altitudeFeet: Double? = nil, onGround: Bool = false,
                speedKnots: Double? = nil, track: Double? = nil, military: Bool = false, squawk: String? = nil, emergencyField: String? = nil) {
        self.hex = hex; self.callsign = callsign; self.registration = registration; self.type = type; self.typeName = typeName
        self.position = position; self.fixedAt = fixedAt; self.altitudeFeet = altitudeFeet; self.onGround = onGround
        self.speedKnots = speedKnots; self.track = track; self.military = military
        self.squawk = squawk; self.emergencyField = emergencyField
    }

    public var speedMph: Double? { speedKnots.map { $0 * Geo.milesPerNauticalMile } }

    /// Where it should be now, carried along its last known speed and heading.
    public func position(at time: Date) -> Coordinate {
        guard let mph = speedMph, let track else { return position }
        let seconds = min(max(time.timeIntervalSince(fixedAt), 0), 60)
        return Geo.move(position, bearing: track, miles: mph * seconds / 3600)
    }
}

/// Reads the JSON that adsb.fi, adsb.lol and home receivers (readsb, dump1090) all share.
public enum FeedParser {
    public struct BadFeed: Error {}
    static let maxAircraft = 2000

    public static func parse(_ data: Data, receivedAt: Date) throws -> [Aircraft] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = (root["ac"] ?? root["aircraft"]) as? [Any] else { throw BadFeed() }
        return list.prefix(maxAircraft).compactMap { ($0 as? [String: Any]).flatMap { aircraft($0, receivedAt) } }
    }

    static let altitudes = -2000.0...150_000.0
    private static let speeds = 0.0...2500.0, rates = -60_000.0...60_000.0

    private static func aircraft(_ d: [String: Any], _ received: Date) -> Aircraft? {
        // A broken feed can send nonsense; anything outside what's physically possible counts as missing.
        func number(_ k: String, _ range: ClosedRange<Double> = -1e9...1e9) -> Double? {
            guard let v = (d[k] as? NSNumber)?.doubleValue, range.contains(v) else { return nil }
            return v
        }
        func text(_ k: String) -> String? {
            guard let s = (d[k] as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
            return s
        }
        guard let hex = text("hex"), let lat = number("lat"), let lon = number("lon"),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        let callsign = text("flight")?.uppercased()
        var plane = Aircraft(
            hex: hex.lowercased(), callsign: callsign?.contains("@") == true ? nil : callsign,
            registration: text("r"), type: text("t")?.uppercased(), typeName: text("desc"),
            position: Coordinate(lat, lon), fixedAt: received.addingTimeInterval(-(number("seen_pos", 0...1e9) ?? 0)),
            altitudeFeet: number("alt_baro", altitudes) ?? number("alt_geom", altitudes) ?? number("altitude", altitudes),
            onGround: text("alt_baro") == "ground",
            speedKnots: number("gs", speeds) ?? number("speed", speeds), track: number("track", 0...360),
            military: (Int(number("dbFlags") ?? 0) & 1) == 1,
            squawk: text("squawk"), emergencyField: text("emergency"))
        plane.category = text("category")?.uppercased()
        plane.year = text("year").flatMap { Int($0) }.flatMap { (1900...2200).contains($0) ? $0 : nil }
        plane.verticalRate = number("baro_rate", rates) ?? number("geom_rate", rates)
        return plane
    }

    /// Combines feeds: the newest position wins, and details one feed lacks come from the other.
    public static func merge(_ a: [Aircraft], _ b: [Aircraft]) -> [Aircraft] {
        var all = Dictionary(a.map { ($0.hex, $0) }, uniquingKeysWith: { $0.fixedAt >= $1.fixedAt ? $0 : $1 })
        for plane in b {
            guard let other = all[plane.hex] else { all[plane.hex] = plane; continue }
            var (new, old) = plane.fixedAt > other.fixedAt ? (plane, other) : (other, plane)
            new.callsign = new.callsign ?? old.callsign
            new.registration = new.registration ?? old.registration
            new.type = new.type ?? old.type
            new.typeName = new.typeName ?? old.typeName
            new.altitudeFeet = new.altitudeFeet ?? old.altitudeFeet
            new.speedKnots = new.speedKnots ?? old.speedKnots
            new.track = new.track ?? old.track
            new.military = new.military || old.military
            new.category = new.category ?? old.category
            new.year = new.year ?? old.year
            new.verticalRate = new.verticalRate ?? old.verticalRate
            new.squawk = new.squawk ?? old.squawk
            new.emergencyField = new.alert != nil ? new.emergencyField : old.alert != nil ? old.emergencyField : new.emergencyField
            old = new
            all[plane.hex] = old
        }
        return all.values.sorted { $0.hex < $1.hex }
    }
}
