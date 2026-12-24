import Foundation

/// Roads, runways and towns near home, from OpenStreetMap by way of the Overpass service.
public struct MapData: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var isRunway: Bool
        public var points: [Coordinate]
    }
    public struct Town: Equatable, Sendable {
        public var name: String
        public var position: Coordinate
        public var isCity: Bool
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

    static let maxLines = 6000, maxTowns = 300

    /// Nil if the reply isn't a whole map, such as when the service gave up part way.
    public static func parse(_ data: Data) -> MapData? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let elements = root["elements"] as? [Any], root["remark"] == nil else { return nil }
        func place(_ d: [String: Any]) -> Coordinate? {
            guard let lat = (d["lat"] as? NSNumber)?.doubleValue, let lon = (d["lon"] as? NSNumber)?.doubleValue,
                  (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
            return Coordinate(lat, lon)
        }
        var map = MapData()
        for case let element as [String: Any] in elements {
            let tags = element["tags"] as? [String: Any] ?? [:]
            if let geometry = element["geometry"] as? [Any] {
                let points = geometry.compactMap { ($0 as? [String: Any]).flatMap(place) }
                if points.count > 1, map.lines.count < maxLines {
                    map.lines.append(Line(isRunway: tags["aeroway"] as? String == "runway", points: thin(points)))
                }
            } else if let name = tags["name"] as? String, let at = place(element), map.towns.count < maxTowns {
                map.towns.append(Town(name: name, position: at, isCity: tags["place"] as? String == "city"))
            }
        }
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
