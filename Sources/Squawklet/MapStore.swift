import SquawkletCore
import SwiftUI

/// Map lines flattened once into miles east and south of home, so the radar only has to scale and turn them.
struct MapShapes {
    var roads = Path()
    var runways = Path()
    var towns: [(name: String, at: CGPoint)] = []

    init(_ map: MapData, home: Coordinate) {
        func flat(_ p: Coordinate) -> CGPoint {
            let miles = Geo.miles(home, p), a = Geo.bearing(home, p) * .pi / 180
            return CGPoint(x: miles * sin(a), y: -miles * cos(a))
        }
        for line in map.lines {
            let points = line.points.map(flat)
            if line.isRunway { runways.addLines(points) } else { roads.addLines(points) }
        }
        towns = map.towns.map { ($0.name, flat($0.position)) }
    }
}

/// Fetches the map once and keeps it for a month.
struct MapStore {
    private struct Saved: Codable {
        var center: Coordinate
        var fetched: Date
        var reply: Data
    }

    private var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Squawklet")
        return folder.appendingPathComponent("map.json")
    }

    /// The map saved for the area home is in.
    func saved(for area: Coordinate, home: Coordinate) -> MapData? {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data),
              Geo.miles(saved.center, area) < 0.1, Date().timeIntervalSince(saved.fetched) < 30 * 86400 else { return nil }
        return MapData.parse(saved.reply, near: home)
    }

    struct Failed: Error {
        var why: String
    }

    func save(_ reply: Data, for area: Coordinate) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(center: area, fetched: Date(), reply: reply)).write(to: file)
    }

    func erase() { try? FileManager.default.removeItem(at: file) }

    /// The map, and the reply it came from.
    func fetch(for area: Coordinate, home: Coordinate) async -> Result<(MapData, Data), Failed> {
        var request = URLRequest(url: MapData.service, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("Squawklet/1.0 (+https://github.com/PatD/Squawklet)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(MapData.query(around: area).utf8)
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { return .failure(Failed(why: error.localizedDescription)) }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { return .failure(Failed(why: "The map service answered with error \(code).")) }
        guard let map = MapData.parse(data, near: home) else { return .failure(Failed(why: "The map service didn’t send a whole map.")) }
        return .success((map, data))
    }
}
