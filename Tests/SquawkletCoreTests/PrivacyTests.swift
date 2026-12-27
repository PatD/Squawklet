import XCTest
@testable import SquawkletCore

/// What leaves the Mac, when location may be used, and what a clean-up leaves behind.
final class PrivacyTests: XCTestCase {
    let home = Coordinate(38.512345, -98.498765)

    // MARK: The approximate position

    func testEveryServiceSeesOnlyTheArea() {
        for place in [home, Coordinate(38.47, -98.53), Coordinate(38.549, -98.451)] {
            XCTAssertEqual(FlightSource.adsbfi.url(near: place), FlightSource.adsbfi.url(near: Coordinate(38.5, -98.5)))
            XCTAssertEqual(FlightSource.adsblol.url(near: place), FlightSource.adsblol.url(near: Coordinate(38.5, -98.5)))
            XCTAssertEqual(MapData.query(around: place), MapData.query(around: Coordinate(38.5, -98.5)))
        }
    }

    func testAskingWiderStillCoversTheWholeRadar() {
        let asked = 50 * Geo.milesPerNauticalMile, mapped = 92_000 / 1609.344
        for lat in stride(from: -80.0, through: 80, by: 7.03) {
            for (dLat, dLon) in [(0.065, 0.065), (-0.065, 0.065), (0.0649, -0.0649)] {
                let area = Coordinate(lat, 20).shared
                let away = Geo.miles(area, Coordinate(area.lat + dLat, area.lon + dLon))
                XCTAssertGreaterThanOrEqual(asked, Sky.searchMiles + away)
                XCTAssertGreaterThanOrEqual(mapped, Sky.searchMiles + away)
            }
        }
    }

    func testAreaDoesNotFlickerAtItsEdge() {
        let area = Coordinate(38.549, -98.5).shared(keeping: nil)
        XCTAssertEqual(area, Coordinate(38.5, -98.5))
        XCTAssertEqual(Coordinate(38.551, -98.5).shared(keeping: area), area)
        XCTAssertEqual(Coordinate(38.58, -98.5).shared(keeping: area), Coordinate(38.6, -98.5))
    }

    // MARK: Location

    func testRemembersNoMoreThanItNeeds() {
        var place = PlaceState()
        place.choose(home)
        XCTAssertEqual(place.home, Coordinate(38.512, -98.499))
        XCTAssertEqual(place.area, Coordinate(38.5, -98.5))
        let loaded = PlaceState(home: home, area: nil, fromMac: true, follows: false)
        XCTAssertEqual(loaded.home, Coordinate(38.512, -98.499))
    }

    func testLooksOnceUnlessAskedToFollow() {
        var place = PlaceState()
        place.ask()
        XCTAssertTrue(place.permission(.allowed))
        XCTAssertTrue(place.found(home))
        XCTAssertFalse(place.permission(.allowed))
        XCTAssertFalse(place.lookAgain())
        place.follow(true)
        XCTAssertTrue(place.lookAgain())
    }

    func testPreciseIsOptInAndNeverChangesWhatIsSent() {
        var place = PlaceState()
        XCTAssertFalse(place.isPrecise)
        place.ask()
        XCTAssertTrue(place.found(home, accuracy: 35))
        XCTAssertEqual(place.home, home.stored)
        XCTAssertNil(place.accuracy)
        let usual = place.area!

        place.setPrecise(true)
        place.ask()
        XCTAssertTrue(place.found(home, accuracy: 35))
        XCTAssertEqual(place.home, home)
        XCTAssertEqual(place.accuracy, 35)
        XCTAssertEqual(place.area, usual)
        XCTAssertEqual(FlightSource.adsbfi.url(near: place.area!), FlightSource.adsbfi.url(near: usual))
        XCTAssertEqual(MapData.query(around: place.area!), MapData.query(around: usual))

        let loaded = PlaceState(home: home, area: usual, fromMac: true, follows: false, isPrecise: true, accuracy: 35)
        XCTAssertEqual(loaded.home, home)
        XCTAssertEqual(loaded.accuracy, 35)
        XCTAssertEqual(loaded.area, usual)
    }

    func testTurningPreciseOffForgetsTheExactSpot() {
        var place = PlaceState()
        place.setPrecise(true)
        place.ask()
        _ = place.found(home, accuracy: 35)
        for turnOff in [{ $0.setPrecise(false) }, { $0.keepSpot() }] as [(inout PlaceState) -> Void] {
            var off = place
            turnOff(&off)
            XCTAssertFalse(off.isPrecise)
            XCTAssertEqual(off.home, home.stored)
            XCTAssertNil(off.accuracy)
        }
        place.choose(home)
        XCTAssertFalse(place.isPrecise)
        XCTAssertEqual(place.home, home.stored)
    }

    func testTurningPreciseOffIgnoresItsLateAnswer() {
        var place = PlaceState()
        place.choose(Coordinate(45, -100))
        place.setPrecise(true)
        place.ask()
        place.setPrecise(false)
        XCTAssertFalse(place.found(home, accuracy: 35))
        XCTAssertEqual(place.home, Coordinate(45, -100))

        // With no home yet, the answer is still wanted, just not to the last decimal place.
        var first = PlaceState()
        first.setPrecise(true)
        first.ask()
        first.setPrecise(false)
        XCTAssertTrue(first.found(home, accuracy: 35))
        XCTAssertEqual(first.home, home.stored)
    }

    func testLateAnswerDoesNotReplaceASpotChosenOnTheMap() {
        var place = PlaceState()
        place.ask()
        place.choose(Coordinate(45, -100))
        XCTAssertFalse(place.found(home))
        XCTAssertEqual(place.home, Coordinate(45, -100))
        XCTAssertFalse(place.follows)
    }

    func testTurningLocationOffPausesUntilToldWhatToDo() {
        var place = PlaceState()
        place.ask()
        _ = place.found(home)
        place.follow(true)
        XCTAssertFalse(place.permission(.denied))
        XCTAssertTrue(place.isPaused)
        XCTAssertFalse(place.lookAgain())

        var kept = place
        kept.keepSpot()
        XCTAssertFalse(kept.isPaused)
        XCTAssertFalse(kept.permission(.denied))
        XCTAssertFalse(kept.isPaused, "the choice should last")

        XCTAssertFalse(place.permission(.allowed))
        XCTAssertFalse(place.isPaused)
        place.clear()
        XCTAssertEqual(place, PlaceState())
    }

    func testASpotFromTheMapNeedsNoPermission() {
        var place = PlaceState()
        place.choose(home)
        XCTAssertFalse(place.permission(.denied))
        XCTAssertFalse(place.isPaused)
    }

    func testClearingStopsRequestsAndIgnoresLateAnswers() {
        let now = Date(timeIntervalSince1970: 86400 * 20000)
        var feeds = FeedState()
        feeds.setPlace(home, at: now)
        let request = feeds.due(at: now)[0]
        feeds.clearPlace()
        let plane = Aircraft(hex: "a", position: home, fixedAt: now)
        feeds.finish(request, .success(FeedAnswer(url: request.urls[0], planes: [plane])), at: now)
        XCTAssertTrue(feeds.planes.isEmpty)
        XCTAssertTrue(feeds.due(at: now + 3600).isEmpty)
    }

    // MARK: The logbook

    func testErasingDeletesOnlyALogbook() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var log = LogFile(url: folder.appendingPathComponent("log.csv"))
        log.erase()
        XCTAssertNil(log.problem)
        log.add([LogEntry(firstSeen: Date(), lastSeen: Date())])
        XCTAssertTrue(FileManager.default.fileExists(atPath: log.url.path))
        log.erase()
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.url.path))

        let other = folder.appendingPathComponent("budget.csv")
        try Data("month,rent\n".utf8).write(to: other)
        log.url = other
        log.erase()
        XCTAssertEqual(log.problem, .notALogbook)
        XCTAssertEqual(try String(contentsOf: other, encoding: .utf8), "month,rent\n")
    }

    // MARK: Numbers that aren't

    func testNonsenseRetryAfterIsIgnored() async {
        let fetcher = HTTPFetcher(timeout: 1, limit: 2)
        for bad in ["nan", "inf", "-1", "soon"] {
            let server = FakeServer(FakeServer.response("429 Too Many Requests", "", headers: "Retry-After: \(bad)\r\n"))
            guard case .failure(let failure) = await fetcher.load([server.url]) else { return XCTFail(bad) }
            XCTAssertEqual(failure, .http(429, retryAfter: nil), bad)
        }
    }

    func testImpossibleNumbersInTheLogbookAreIgnored() {
        for bad in ["1e300", "nan", "inf", "-1e9"] {
            let csv = "first_seen,altitude_ft,closest_miles\n2026-12-24 06:00:00,\(bad),\(bad)\n"
            let entry = History(csv: csv).entries.first
            XCTAssertNotNil(entry)
            XCTAssertNil(entry?.altitudeFeet, bad)
            XCTAssertNil(entry?.closestMiles, bad)
        }
    }
}
