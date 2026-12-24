import Foundation

/// Roads, runways and towns near home, from OpenStreetMap by way of the Overpass service.
public struct MapData: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var isRunway: Bool
        public var points: [Coordinate]
        public init(isRunway: Bool, points: [Coordinate]) { self.isRunway = isRunway; self.points = points }
    }
    public struct Town: Equatable, Sendable {
        public var name: String
        public var position: Coordinate
        public var isCity: Bool
        public init(name: String, position: Coordinate, isCity: Bool) { self.name = name; self.position = position; self.isCity = isCity }
    }
    public var lines: [Line] = []
    /// Cities first, so they're labelled in preference to towns.
    public var towns: [Town] = []
    public init() {}

    public static let service = URL(string: "https://overpass-api.de/api/interpreter")!

    /// The form body to POST. Only a position rounded to about a mile goes out.
    public static func query(around place: Coordinate) -> String {
        let p = place.rounded
        let near = String(format: "%.2f,%.2f", p.lat, p.lon)
        let text = "[out:json][timeout:60];("
            + "way[\"highway\"~\"^(motorway|trunk)$\"](around:80000,\(near));"
            + "way[\"highway\"=\"primary\"](around:40000,\(near));"
            // Country roads are all there is in some places, so take the nearer ones too.
            + "way[\"highway\"=\"secondary\"](around:25000,\(near));"
            + "way[\"aeroway\"=\"runway\"](around:80000,\(near));"
            + "node[\"place\"~\"^(city|town)$\"](around:80000,\(near));"
            + ");out geom;"
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return "data=" + (text.addingPercentEncoding(withAllowedCharacters: safe) ?? "")
    }

    static let maxLines = 9000, maxTowns = 300

    /// Nil if the reply isn't a whole map, such as when the service gave up part way.
    /// With too many roads to draw, runways and main roads are kept, then the lesser ones nearest `home`.
    public static func parse(_ data: Data, near home: Coordinate? = nil) -> MapData? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let elements = root["elements"] as? [Any], root["remark"] == nil else { return nil }
        func place(_ d: [String: Any]) -> Coordinate? {
            guard let lat = (d["lat"] as? NSNumber)?.doubleValue, let lon = (d["lon"] as? NSNumber)?.doubleValue,
                  (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
            return Coordinate(lat, lon)
        }
        var map = MapData()
        var found: [(line: Line, rank: Double)] = []
        for case let element as [String: Any] in elements {
            let tags = element["tags"] as? [String: Any] ?? [:]
            if let geometry = element["geometry"] as? [Any] {
                let points = geometry.compactMap { ($0 as? [String: Any]).flatMap(place) }
                if points.count > 1 {
                    let runway = tags["aeroway"] as? String == "runway"
                    let major = runway || ["motorway", "trunk", "primary"].contains(tags["highway"] as? String ?? "")
                    let rank = major ? (runway ? -2 : -1) : home.map { home in points.map { Geo.miles(home, $0) }.min() ?? 0 } ?? 0
                    found.append((Line(isRunway: runway, points: thin(points)), rank))
                }
            } else if let name = tags["name"] as? String, let at = place(element), map.towns.count < maxTowns {
                map.towns.append(Town(name: name, position: at, isCity: tags["place"] as? String == "city"))
            }
        }
        if found.count > maxLines { found = Array(found.sorted { $0.rank < $1.rank }.prefix(maxLines)) }
        map.lines = found.map(\.line)
        map.towns.sort { ($0.isCity ? 0 : 1, $0.name) < ($1.isCity ? 0 : 1, $1.name) }
        return map
    }

    /// Drops points closer together than the radar can show.
    static func thin(_ points: [Coordinate]) -> [Coordinate] {
        guard var last = points.first, let end = points.last else { return points }
        var kept = [last]
        for p in points.dropFirst().dropLast() where Geo.miles(last, p) > 0.15 {
            kept.append(p); last = p
        }
        kept.append(end)
        return kept
    }
}
