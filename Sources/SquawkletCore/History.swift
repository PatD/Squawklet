import Foundation

/// The logbook read back, for "seen before" and today's summary.
public struct History: Sendable {
    public private(set) var entries: [LogEntry] = []
    static let most = 50_000
    public init(_ entries: [LogEntry] = []) { self.entries = Array(entries.suffix(Self.most)) }

    public init(csv: String, timeZone: TimeZone = .current) {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = timeZone
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var rows = Self.rows(csv)
        guard !rows.isEmpty else { return }
        let header = rows.removeFirst().map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") }
        let column = Dictionary(header.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        for row in rows.suffix(Self.most) {
            func value(_ name: String) -> String { column[name].flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
            // Spreadsheets sometimes rewrite dates; a row we can't date is skipped.
            guard let first = stamp.date(from: value("first_seen")) else { continue }
            var e = LogEntry(firstSeen: first, lastSeen: stamp.date(from: value("last_seen")) ?? first)
            e.kind = value("kind"); e.flight = value("flight"); e.callsign = value("callsign")
            e.registration = value("registration"); e.hex = value("icao_hex"); e.typeCode = value("type_code"); e.type = value("type")
            e.from = value("from"); e.to = value("to")
            // The file can be edited by hand, so its numbers get the same limits as a feed's.
            func number(_ name: String, _ range: ClosedRange<Double>) -> Double? { Double(value(name)).flatMap { range.contains($0) ? $0 : nil } }
            e.altitudeFeet = number("altitude_ft", FeedParser.altitudes); e.closestMiles = number("closest_miles", 0...25_000)
            entries.append(e)
        }
    }

    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var i = text.unicodeScalars.startIndex
        let all = text.unicodeScalars
        while i < all.endIndex {
            let c = all[i], next = all.index(after: i)
            if quoted {
                if c != "\"" { field.unicodeScalars.append(c) }
                else if next < all.endIndex, all[next] == "\"" { field += "\""; i = next }
                else { quoted = false }
            } else if c == "\"" { quoted = true }
            else if c == "," { row.append(field); field = "" }
            else if c == "\n" { row.append(field); rows.append(row); row = []; field = "" }
            else if c != "\r" { field.unicodeScalars.append(c) }
            i = all.index(after: i)
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    public mutating func add(_ new: [LogEntry]) {
        entries += new
        if entries.count > Self.most { entries.removeFirst(entries.count - Self.most) }
    }

    public struct Seen: Equatable, Sendable {
        /// Visits before this one.
        public var times: Int
        public var last: Date?

        public var ordinal: String {
            let n = times + 1, teen = (11...13).contains(n % 100)
            return "\(n)" + (teen ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th")
        }
    }

    /// Earlier visits by the same flight number for an airline, or the same aircraft otherwise.
    public func seen(hex: String, flight: String?) -> Seen {
        let past = entries.filter { entry in
            guard entry.kind == "aircraft" else { return false }
            if let flight { return entry.flight == flight }
            return entry.hex == hex
        }
        return Seen(times: past.count, last: past.map(\.firstSeen).max())
    }

    public struct Day: Equatable, Sendable {
        public var planes = 0
        public var highest: LogEntry?
        /// The plane that started its trip farthest from home.
        public var farthest: (entry: LogEntry, miles: Double)?
        /// Hour of the day, 0 to 23, with the most arrivals.
        public var busiestHour: Int?
        public var busiestCount = 0
        public init() {}

        public static func == (a: Day, b: Day) -> Bool {
            a.planes == b.planes && a.highest == b.highest && a.farthest?.entry == b.farthest?.entry && a.busiestHour == b.busiestHour && a.busiestCount == b.busiestCount
        }
    }

    /// `open` are visits still under way, which aren't in the file yet.
    public func day(_ now: Date, open: [LogEntry] = [], home: Coordinate, calendar: Calendar = .current,
                    airport: (String) -> Airport?) -> Day {
        let today = (entries + open).filter { $0.kind == "aircraft" && calendar.isDate($0.firstSeen, inSameDayAs: now) }
        var day = Day()
        day.planes = today.count
        day.highest = today.filter { $0.altitudeFeet != nil }.max { $0.altitudeFeet! < $1.altitudeFeet! }
        day.farthest = today.compactMap { e in airport(e.from).map { (entry: e, miles: Geo.miles(home, $0.position)) } }
            .max { $0.miles < $1.miles }
        let hours = Dictionary(grouping: today) { calendar.component(.hour, from: $0.firstSeen) }
        if let top = hours.max(by: { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }) {
            day.busiestHour = top.key; day.busiestCount = top.value.count
        }
        return day
    }
}
