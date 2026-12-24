import XCTest
@testable import SquawkletCore

/// Reference values come from the Python `sgp4` and `skyfield` libraries for these same elements.
final class StationTests: XCTestCase {
    static let iss = ["1 25544U          26358.25000000  .00000000  00000-0  21000-3 0    00",
                      "2 25544  51.6400 123.4567 0004000  87.5000 272.6000 15.50000000    08"]
    static let tiangong = ["1 48274U          26358.25000000  .00000000  00000-0  35000-3 0    00",
                           "2 48274  41.4700 301.2000 0006000 200.1000 159.9000 15.62000000    06"]
    static let eccentric = ["1 25544U          26358.25000000  .00000000  00000-0  10000-3 0    08",
                            "2 25544  63.4000  40.0000 0200000 270.0000  10.0000 14.20000000    08"]
    let epoch = Date(timeIntervalSince1970: 1798092000) // 2026-12-24 06:00 UTC
    let home = Coordinate(38.5, -98.5)

    func testOrbitMatchesReferenceModel() throws {
        let cases: [([String], [(Double, Double, Double, Double)])] = [
            (Self.iss, [(0, -3743.6505, 5671.3054, -4.1547), (97, -4545.3494, 4827.7070, 1475.5962), (1440, 3492.1751, -5818.4724, -369.4492),
                        (4321, 3160.6528, -5845.0615, -1430.6566), (-600, 4651.2773, -4793.6599, -1263.1880)]),
            (Self.tiangong, [(0, 3499.0739, -5787.9579, -4.7123), (97, 4700.8601, -4632.1675, 1472.3829), (1440, -5366.5142, 2208.7879, -3464.3525),
                             (4321, -580.3936, -6497.9781, -1780.5323), (-600, -3292.6707, 5880.1875, 466.3533)]),
            (Self.eccentric, [(0, 2978.0249, -1566.6609, -6215.2909), (97, 1460.7300, -2881.7423, -6284.3551), (1440, 5902.2620, 4051.6391, -652.4990),
                              (4321, -5764.9886, -937.1206, 4370.5028), (-600, 5105.0664, 1301.0552, -4759.5018)]),
        ]
        for (lines, expected) in cases {
            let orbit = try Orbit(line1: lines[0], line2: lines[1])
            XCTAssertEqual(orbit.epoch.timeIntervalSince(epoch), 0, accuracy: 0.001)
            for (minutes, x, y, z) in expected {
                let p = try XCTUnwrap(orbit.position(at: epoch + minutes * 60))
                XCTAssertEqual(p.x, x, accuracy: 0.01); XCTAssertEqual(p.y, y, accuracy: 0.01); XCTAssertEqual(p.z, z, accuracy: 0.01)
            }
        }
    }

    func testPassesMatchSkyfield() throws {
        let orbit = try Orbit(line1: Self.iss[0], line2: Self.iss[1])
        let passes = Celestial.passes(orbit, station: .iss, over: home, from: epoch, to: epoch + 48 * 3600)
        let expected: [(Double, Double, Double)] = [ // rise, set, highest
            (1798109287, 1798109682, 61.33), (1798115153, 1798115455, 19.42), (1798126964, 1798127141, 12.27),
            (1798132702, 1798133090, 46.42), (1798138551, 1798138819, 16.81), (1798192805, 1798193167, 32.14),
            (1798198615, 1798198967, 27.58), (1798210504, 1798210557, 10.18), (1798216209, 1798216566, 28.99), (1798222012, 1798222368, 29.81)]
        XCTAssertEqual(passes.count, expected.count)
        for (pass, (rise, set, highest)) in zip(passes, expected) {
            XCTAssertEqual(pass.start.timeIntervalSince1970, rise, accuracy: 10)
            XCTAssertEqual(pass.end.timeIntervalSince1970, set, accuracy: 10)
            XCTAssertEqual(pass.maxElevation, highest, accuracy: 0.6)
        }
    }

    func testVisibilityNeedsADarkSky() throws {
        XCTAssertGreaterThan(Celestial.sunElevation(at: Coordinate(0, 0), Date(timeIntervalSince1970: 1774008000)), 85) // March equinox noon
        let orbit = try Orbit(line1: Self.iss[0], line2: Self.iss[1])
        let passes = Celestial.passes(orbit, station: .iss, over: home, from: epoch, to: epoch + 10 * 86400)
        XCTAssertTrue(passes.contains { $0.isVisible })
        XCTAssertTrue(passes.contains { !$0.isVisible })
        for pass in passes where pass.isVisible {
            XCTAssertLessThan(Celestial.sunElevation(at: home, pass.visibleFrom!), -6)
            XCTAssertGreaterThanOrEqual(pass.visibleFrom!, pass.start)
            XCTAssertLessThanOrEqual(pass.visibleTo!, pass.end)
        }
    }

    func testDamagedElementsAreRejected() {
        XCTAssertThrowsError(try Orbit(line1: "", line2: ""))
        XCTAssertThrowsError(try Orbit(line1: Self.iss[0], line2: Self.tiangong[1]), "different satellites")
        var bad = Self.iss[1]; bad.removeLast(); bad += "1"
        XCTAssertThrowsError(try Orbit(line1: Self.iss[0], line2: bad), "checksum")
    }

    func testTrackerFetchesKeepsAndExpires() {
        var tracker = StationTracker()
        XCTAssertEqual(tracker.due(at: epoch), [.iss, .tiangong])
        XCTAssertTrue(tracker.due(at: epoch + 60).isEmpty, "not again for two hours")
        XCTAssertEqual(tracker.due(at: epoch + 7200).count, 2, "retries after a failure")
        XCTAssertTrue(tracker.accept("ISS (ZARYA)\r\n" + Self.iss.joined(separator: "\r\n") + "\r\n", for: .iss, at: epoch))
        for junk in ["", "No GP data found", "<html></html>", Self.tiangong.joined(separator: "\n")] {
            XCTAssertFalse(tracker.accept(junk, for: .iss, at: epoch + 100), junk)
        }
        XCTAssertEqual(tracker.saved[.iss]?.fetched, epoch)
        XCTAssertEqual(tracker.due(at: epoch + 20000), [.tiangong])
        XCTAssertTrue(tracker.due(at: epoch + 13 * 3600).contains(.iss))

        tracker.update(place: home, at: epoch)
        XCTAssertFalse(tracker.passes.isEmpty)
        XCTAssertNotNil(tracker.nextVisible(after: epoch))

        var restored = StationTracker(saved: tracker.saved)
        restored.update(place: home, at: epoch + 86400)
        XCTAssertFalse(restored.passes.isEmpty, "works offline from what was saved")
        XCTAssertFalse(restored.hasData(at: epoch + 11 * 86400), "old data is not trusted")
    }

    // MARK: Emergencies

    func testEmergencyCodes() {
        XCTAssertEqual(Emergency(squawk: "7700", field: nil), .general)
        XCTAssertEqual(Emergency(squawk: "7600", field: "none"), .radio)
        XCTAssertEqual(Emergency(squawk: "7500", field: nil), .hijack)
        XCTAssertEqual(Emergency(squawk: "1200", field: "minfuel"), .fuel)
        XCTAssertNil(Emergency(squawk: "1200", field: "none"))
        XCTAssertNil(Emergency(squawk: nil, field: "lifeguard"))
    }

    func testEmergenciesAreFlaggedBeyondTheRadius() throws {
        let json = #"{"ac":[{"hex":"a","lat":38.8,"lon":-98.5,"squawk":"7700","alt_baro":30000},{"hex":"b","lat":38.5,"lon":-98.5,"squawk":"1200"},{"hex":"c","lat":38.5,"lon":-98.5,"squawk":"7700","alt_baro":"ground"}]}"#
        let planes = try FeedParser.parse(Data(json.utf8), receivedAt: epoch)
        let sky = Sky(planes, home: home, radius: 10, at: epoch)
        XCTAssertEqual(sky.emergencies.map(\.id), ["a"])
        var quiet = planes[0]; quiet.squawk = nil; quiet.fixedAt += 1
        XCTAssertEqual(FeedParser.merge([planes[0]], [quiet])[0].alert, .general)
    }
}

final class LogbookTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1798092000), utc = TimeZone(identifier: "UTC")!
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("squawklet-log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func contact(miles: Double, hex: String = "abc", call: String = "DAL1", at date: Date) -> Contact {
        let home = Coordinate(38.5, -98.5)
        let plane = Aircraft(hex: hex, callsign: call, type: "A321", position: Geo.move(home, bearing: 90, miles: miles), fixedAt: date, altitudeFeet: 36000)
        return Contact(plane, home: home, at: date)
    }

    func flight(_ c: Contact) -> Flight { Flight(c.aircraft, lookup: CoreTests.lookup) }

    func testOneEntryPerVisit() {
        var visits = VisitTracker()
        for (t, miles) in [(0.0, 9.0), (10, 3), (20, 7)] {
            let c = contact(miles: miles, at: start + t)
            visits.saw(c, flight: flight(c), leg: nil, at: start + t)
        }
        XCTAssertTrue(visits.finished(at: start + 200).isEmpty, "a short gap is the same visit")
        let again = contact(miles: 9, at: start + 250)
        visits.saw(again, flight: flight(again), leg: nil, at: start + 250)
        let done = visits.finished(at: start + 250 + 301)
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(done[0].lastSeen, start + 250)
        XCTAssertEqual(done[0].closestMiles!, 3, accuracy: 0.01)
        XCTAssertEqual(done[0].flight, "DL1"); XCTAssertEqual(done[0].airline, "Delta"); XCTAssertEqual(done[0].typeCode, "A321")
        XCTAssertEqual(done[0].direction, "E")
        XCTAssertEqual(visits.openCount, 0)
    }

    func testNewCallsignIsANewVisitAndQuittingClosesAll() {
        var visits = VisitTracker()
        for (call, t) in [("DAL1", 0.0), ("DAL2", 30)] {
            let c = contact(miles: 2, call: call, at: start + t)
            visits.saw(c, flight: flight(c), leg: nil, at: start + t)
        }
        visits.saw(StationPass(station: .iss, start: start, peak: start + 100, end: start + 300, maxElevation: 60,
                               startBearing: 200, peakBearing: 130, endBearing: 60, visibleFrom: start, visibleTo: start + 200), at: start + 40)
        // The pass worked out again an hour later differs by seconds; it is still the same pass.
        visits.saw(StationPass(station: .iss, start: start + 3, peak: start + 601, end: start + 302, maxElevation: 60,
                               startBearing: 200, peakBearing: 130, endBearing: 60, visibleFrom: start, visibleTo: start + 200), at: start + 50)
        let all = visits.closeAll(at: start + 60)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all.first { $0.kind == "space station" }?.lastSeen, start + 60)
    }

    func testRowsAreSafeForSpreadsheets() {
        var e = LogEntry(firstSeen: start, lastSeen: start + 60)
        e.callsign = "=HYPERLINK(1)"; e.type = "Boeing, \"big\""; e.registration = "N1\nN2"; e.closestMiles = 2.345
        let row = LogbookCSV.row(e, timeZone: utc)
        XCTAssertTrue(row.hasPrefix("2026-12-24 06:00:00,2026-12-24 06:01:00,aircraft,,'=HYPERLINK(1),,N1 N2,"))
        XCTAssertTrue(row.contains("\"Boeing, \"\"big\"\"\""))
        XCTAssertTrue(row.contains(",2.3,"))
        XCTAssertEqual(LogbookCSV.field("-98.5"), "-98.5")
        XCTAssertEqual(LogbookCSV.header.split(separator: ",").count, 22)
        var plain = LogEntry(firstSeen: start, lastSeen: start); plain.flight = "DL1"
        XCTAssertEqual(LogbookCSV.row(plain, timeZone: utc).split(separator: ",", omittingEmptySubsequences: false).count, 22)
    }

    func lines(_ url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8).components(separatedBy: CharacterSet.newlines).filter { !$0.isEmpty }
    }

    func testCreatesFolderWritesHeaderOnceAndAppends() throws {
        var log = LogFile(url: folder.appendingPathComponent("new/sky.csv"))
        log.add([LogEntry(firstSeen: start, lastSeen: start)], timeZone: utc)
        log.add([LogEntry(firstSeen: start, lastSeen: start)], timeZone: utc)
        let all = try lines(log.url)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all[0], LogbookCSV.header)
        XCTAssertNil(log.problem)
    }

    func testAppendsAfterAFileEditedElsewhere() throws {
        let url = folder.appendingPathComponent("sky.csv")
        // As a spreadsheet might save it: byte-order mark, Windows line ends, no final newline.
        try Data(("\u{FEFF}" + LogbookCSV.header + "\r\nold").utf8).write(to: url)
        var log = LogFile(url: url)
        log.add([LogEntry(firstSeen: start, lastSeen: start)], timeZone: utc)
        XCTAssertNil(log.problem)
        XCTAssertEqual(try lines(url).count, 3)
    }

    func testRefusesSomeOtherFileAndKeepsTheRows() throws {
        let url = folder.appendingPathComponent("budget.csv")
        try Data("item,cost\nrent,1\n".utf8).write(to: url)
        var log = LogFile(url: url)
        log.add([LogEntry(firstSeen: start, lastSeen: start)], timeZone: utc)
        XCTAssertEqual(log.problem, .notALogbook)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "item,cost\nrent,1\n")
        log.url = folder.appendingPathComponent("sky.csv")
        log.flush()
        XCTAssertNil(log.problem)
        XCTAssertEqual(try lines(log.url).count, 2)
    }

    func testUnwritablePlaceIsReportedAndRetried() throws {
        let blocker = folder.appendingPathComponent("file")
        try Data("x".utf8).write(to: blocker)
        var log = LogFile(url: blocker.appendingPathComponent("sky.csv"))
        log.add([LogEntry(firstSeen: start, lastSeen: start)], timeZone: utc)
        guard case .cannotWrite = log.problem else { return XCTFail("\(String(describing: log.problem))") }
        XCTAssertEqual(log.waiting.count, 1)
        try FileManager.default.removeItem(at: blocker)
        log.flush()
        XCTAssertNil(log.problem)
        XCTAssertTrue(log.waiting.isEmpty)
    }
}
