import Foundation

/// One visit: a plane from when it came within range until it left, or one station pass.
public struct LogEntry: Equatable, Sendable {
    public var kind = "aircraft"
    public var firstSeen: Date
    public var lastSeen: Date
    public var flight = "", callsign = "", airline = "", registration = "", hex = "", typeCode = "", type = ""
    public var from = "", to = ""
    public var closestMiles: Double?
    public var maxElevation: Double?
    public var direction = ""
    public var altitudeFeet: Double?
    public var speedMph: Double?
    public var heading: Double?
    public var squawk = "", emergency = ""
    public var military = false
    public var visible: Bool?

    public init(firstSeen: Date, lastSeen: Date) { self.firstSeen = firstSeen; self.lastSeen = lastSeen }
}

public enum LogbookCSV {
    public static let header = "first_seen,last_seen,kind,flight,callsign,airline,registration,icao_hex,type_code,type,from,to,closest_miles,max_elevation_deg,direction,altitude_ft,speed_mph,heading_deg,squawk,emergency,military,visible_to_eye"

    public static func row(_ e: LogEntry, timeZone: TimeZone = .current) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = timeZone
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
        func number(_ v: Double?, _ places: Int = 0) -> String { v.map { String(format: "%.\(places)f", $0) } ?? "" }
        return [stamp.string(from: e.firstSeen), stamp.string(from: e.lastSeen), e.kind, e.flight, e.callsign, e.airline, e.registration,
                e.hex, e.typeCode, e.type, e.from, e.to, number(e.closestMiles, 1), number(e.maxElevation), e.direction,
                number(e.altitudeFeet), number(e.speedMph), number(e.heading), e.squawk, e.emergency, e.military ? "yes" : "no",
                e.visible.map { $0 ? "yes" : "no" } ?? ""].map(field).joined(separator: ",")
    }

    /// Quoted where needed. Text from a radio broadcast must never run as a spreadsheet formula.
    static func field(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        if let first = s.first, "=+-@\t".contains(first), Double(s) == nil { s = "'" + s }
        if s.contains(",") || s.contains("\"") { s = "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return s
    }
}

/// Turns what's in the sky, moment to moment, into one entry per visit.
public struct VisitTracker: Sendable {
    /// Gone this long means the visit is over; shorter gaps are edge jitter or a missed update.
    public static let gap: TimeInterval = 300
    private var open: [String: LogEntry] = [:]
    public init() {}

    public var openCount: Int { open.count }
    /// Visits still under way.
    public var current: [LogEntry] { Array(open.values) }

    public mutating func saw(_ contact: Contact, flight: Flight, leg: Leg?, at now: Date) {
        let plane = contact.aircraft
        // A plane that changes callsign has started a new flight.
        let key = plane.hex + "|" + (plane.callsign ?? "")
        var entry = open[key] ?? LogEntry(firstSeen: now, lastSeen: now)
        entry.lastSeen = now
        entry.hex = plane.hex
        entry.callsign = plane.callsign ?? ""
        entry.flight = flight.isAirline ? flight.number : ""
        entry.airline = flight.isAirline ? String(flight.title.split(separator: " ").dropLast().joined(separator: " ")) : ""
        entry.registration = plane.registration ?? entry.registration
        entry.typeCode = plane.type ?? entry.typeCode
        if plane.type != nil || plane.typeName != nil { entry.type = flight.typeName }
        if let leg { entry.from = leg.from.code; entry.to = leg.to.code }
        if contact.miles < entry.closestMiles ?? .infinity {
            entry.closestMiles = contact.miles
            entry.direction = Geo.compass(contact.bearing)
            entry.altitudeFeet = plane.altitudeFeet ?? entry.altitudeFeet
            entry.speedMph = plane.speedMph ?? entry.speedMph
            entry.heading = plane.track ?? entry.heading
        }
        if let elevation = contact.elevation { entry.maxElevation = max(entry.maxElevation ?? elevation, elevation) }
        entry.squawk = plane.squawk ?? entry.squawk
        if let trouble = plane.alert { entry.emergency = trouble.title }
        entry.military = entry.military || plane.military
        open[key] = entry
    }

    public mutating func saw(_ pass: StationPass, at now: Date) {
        var entry = LogEntry(firstSeen: pass.start, lastSeen: pass.end)
        entry.kind = "space station"
        entry.flight = pass.station.name
        entry.maxElevation = pass.maxElevation
        entry.direction = Geo.compass(pass.peakBearing)
        entry.visible = pass.isVisible
        // Times worked out again can differ by a few seconds, so match an open pass by overlap.
        let same = open.first { $0.value.kind == entry.kind && $0.value.flight == entry.flight && $0.value.firstSeen < entry.lastSeen && entry.firstSeen < $0.value.lastSeen }
        open[same?.key ?? pass.id] = entry
    }

    /// Entries for visits that have finished, oldest first.
    public mutating func finished(at now: Date) -> [LogEntry] {
        close { now.timeIntervalSince($0.lastSeen) >= Self.gap }
    }

    /// For quitting or sleeping: everything still open, as it stands.
    public mutating func closeAll(at now: Date) -> [LogEntry] {
        // A pass we are still in the middle of ends now, as far as we watched it.
        for (key, var entry) in open where entry.lastSeen > now {
            entry.lastSeen = now
            open[key] = entry
        }
        return close { _ in true }
    }

    private mutating func close(_ done: (LogEntry) -> Bool) -> [LogEntry] {
        let keys = open.filter { done($0.value) }.keys
        return keys.compactMap { open.removeValue(forKey: $0) }.sorted { ($0.firstSeen, $0.hex) < ($1.firstSeen, $1.hex) }
    }
}

/// Appends to the CSV file. Rows that can't be written yet (folder unplugged, file locked) wait and are retried.
public struct LogFile: Sendable {
    public enum Problem: Error, Equatable {
        case notALogbook, cannotWrite(String)
    }

    static let maxWaiting = 5000
    public var url: URL
    public private(set) var waiting: [String] = []
    public private(set) var problem: Problem?

    public init(url: URL) { self.url = url }

    public mutating func add(_ entries: [LogEntry], timeZone: TimeZone = .current) {
        waiting += entries.map { LogbookCSV.row($0, timeZone: timeZone) }
        if waiting.count > Self.maxWaiting { waiting.removeFirst(waiting.count - Self.maxWaiting) }
        flush()
    }

    public mutating func flush() {
        guard !waiting.isEmpty else { return }
        do {
            try write(waiting)
            waiting = []
            problem = nil
        } catch let failure as Problem {
            problem = failure
        } catch {
            problem = .cannotWrite(error.localizedDescription)
        }
    }

    /// Deletes the file, unless it's something other than a logbook, and drops rows that were waiting.
    public mutating func erase() {
        waiting = []
        problem = nil
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            let start = String(decoding: try handle.read(upToCount: LogbookCSV.header.utf8.count + 3) ?? Data(), as: UTF8.self)
            try? handle.close()
            guard start.drop(while: { $0 == "\u{FEFF}" }).hasPrefix(LogbookCSV.header) else { throw Problem.notALogbook }
            try FileManager.default.removeItem(at: url)
        } catch let failure as Problem {
            problem = failure
        } catch {
            problem = .cannotWrite(error.localizedDescription)
        }
    }

    private func write(_ rows: [String]) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var existing = 0
        if files.fileExists(atPath: url.path) {
            existing = (try files.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        }
        let text = rows.joined(separator: "\n") + "\n"
        guard existing > 0 else {
            try Data((LogbookCSV.header + "\n" + text).utf8).write(to: url)
            return
        }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        // Never append to some other spreadsheet someone pointed us at.
        let start = String(decoding: try handle.read(upToCount: LogbookCSV.header.utf8.count + 3) ?? Data(), as: UTF8.self)
        guard start.drop(while: { $0 == "\u{FEFF}" }).hasPrefix(LogbookCSV.header) else { throw Problem.notALogbook }
        let end = try handle.seekToEnd()
        try handle.seek(toOffset: end - 1)
        let last = try handle.read(upToCount: 1)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(((last == Data("\n".utf8) ? "" : "\n") + text).utf8))
    }
}
