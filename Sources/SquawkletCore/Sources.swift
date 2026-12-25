import Foundation

/// Where planes come from, and how often it's polite to ask.
public enum FlightSource: String, Sendable {
    case adsbfi = "adsb.fi", adsblol = "adsb.lol"

    public var home: URL { URL(string: "https://\(rawValue)")! }

    public func url(near place: Coordinate) -> URL {
        // Asking a little wider makes up for the position being the middle of an area, not home itself.
        let p = place.shared, nm = Int((Sky.searchMiles / Geo.milesPerNauticalMile).rounded(.up)) + 6
        let lat = String(format: "%.1f", p.lat), lon = String(format: "%.1f", p.lon)
        switch self {
        case .adsbfi: return URL(string: "https://opendata.adsb.fi/api/v3/lat/\(lat)/lon/\(lon)/dist/\(nm)")!
        case .adsblol: return URL(string: "https://api.adsb.lol/v2/point/\(lat)/\(lon)/\(nm)")!
        }
    }
}

public enum HomeReceiver {
    /// Turns what someone types, such as "raspberrypi.local", into the addresses common receiver software uses.
    public static func candidates(_ typed: String) -> [URL] {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        if !text.contains("://") { text = "http://" + text }
        guard var parts = URLComponents(string: text), let host = parts.host, !host.isEmpty,
              parts.scheme == "http" || parts.scheme == "https" else { return [] }
        if parts.path.hasSuffix(".json") { return [parts.url].compactMap { $0 } }
        let base = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
        let paths = base.isEmpty ? ["/data/aircraft.json", "/tar1090/data/aircraft.json", "/skyaware/data/aircraft.json"] : [base + "/data/aircraft.json"]
        let ports: [Int?] = parts.port != nil ? [parts.port] : [nil, 8080]
        parts.query = nil
        return ports.flatMap { port in
            paths.compactMap { path in var p = parts; p.port = port; p.path = path; return p.url }
        }
    }
}
