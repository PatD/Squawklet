import Foundation

/// An airport or airstrip to mark on the radar.
public struct Airfield: Equatable, Sendable, Identifiable {
    public var id: String { "\(code) \(position.lat) \(position.lon)" }
    public var code: String
    public var name: String
    public var position: Coordinate
    /// 0 for a major airport, 1 for a regional one, 2 for a small field or strip.
    public var rank: Int
    public init(code: String, name: String, position: Coordinate, rank: Int) {
        self.code = code; self.name = name; self.position = position; self.rank = rank
    }

    /// Airfields within `miles` of home from the bundled list, the bigger and then the nearer first.
    public static func near(_ home: Coordinate, miles: Double, in list: String) -> [Airfield] {
        // Skip by latitude first; working out the distance to every field on Earth is wasted effort.
        let band = miles / 69 + 0.1
        return list.split(separator: "\n").compactMap { line -> (Airfield, Double)? in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count == 5, let lat = Double(f[2]), abs(lat - home.lat) <= band, let lon = Double(f[3]), let rank = Int(f[4]) else { return nil }
            let at = Coordinate(lat, lon), away = Geo.miles(home, at)
            guard away <= miles else { return nil }
            return (Airfield(code: String(f[0]), name: String(f[1]), position: at, rank: rank), away)
        }
        .sorted { ($0.0.rank, $0.1) < ($1.0.rank, $1.1) }
        .map(\.0)
    }
}
