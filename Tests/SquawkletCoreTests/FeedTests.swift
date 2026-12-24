import XCTest
@testable import SquawkletCore

/// What the app does when services fail, played out on a fake clock.
final class FeedTests: XCTestCase {
    let home = Coordinate(38.5, -98.5), start = Date(timeIntervalSince1970: 86400 * 20000) // midnight UTC
    let url = URL(string: "http://example.test/x")!

    func state(receiver: String? = nil) -> FeedState {
        var s = FeedState()
        s.setPlace(home, at: start)
        if let receiver { s.setReceiver(receiver, at: start) }
        return s
    }

    func plane(at date: Date, hex: String = "a") -> Aircraft { Aircraft(hex: hex, position: home, fixedAt: date) }

    func ok(_ date: Date, hex: String = "a") -> Result<FeedAnswer, FetchFailure> { .success(FeedAnswer(url: url, planes: [plane(at: date, hex: hex)])) }

    /// Ticks once a second and answers every request. Returns when each feed was asked.
    @discardableResult
    func run(_ s: inout FeedState, from: TimeInterval, to: TimeInterval,
             answer: (FeedRequest, Date) -> Result<FeedAnswer, FetchFailure>) -> [Feed: [TimeInterval]] {
        var asked: [Feed: [TimeInterval]] = [:]
        for t in stride(from: from, to: to, by: 1) {
            let now = start + t
            for request in s.due(at: now) {
                asked[request.feed, default: []].append(t)
                s.finish(request, answer(request, now), at: now)
            }
        }
        return asked
    }

    func down(_ s: FeedState, _ t: TimeInterval) -> Problem? {
        if case let .down(problem, _, _) = s.status(at: start + t) { return problem }
        return nil
    }

    func testNothingIsAskedWithoutAPlace() {
        var s = FeedState()
        XCTAssertTrue(s.due(at: start).isEmpty)
        XCTAssertEqual(s.status(at: start), .connecting)
    }

    func testNormalPollingPace() {
        for (open, busy, gap) in [(true, false, 5.0), (false, true, 10), (false, false, 30)] {
            var s = state(); s.isOpen = open; s.isBusy = busy
            let asked = run(&s, from: 0, to: 120) { _, now in ok(now) }
            XCTAssertEqual(asked[.internet(.adsbfi)]?.count, Int(120 / gap))
            XCTAssertNil(asked[.internet(.adsblol)])
        }
    }

    func testOnlyOneRequestAtATime() {
        var s = state()
        XCTAssertEqual(s.due(at: start).count, 1)
        XCTAssertTrue(s.due(at: start + 30).isEmpty)
    }

    func testBackupTakesOverAndPrimaryReturns() {
        var s = state(); s.isBusy = true
        let asked = run(&s, from: 0, to: 600) { r, now in r.feed == .internet(.adsbfi) ? .failure(.http(503, retryAfter: nil)) : ok(now) }
        XCTAssertEqual(s.status(at: start + 600), .live(internet: .adsblol, receiver: false))
        // 30, 60 and 120 seconds, each noticed at the next 10-second poll.
        XCTAssertEqual(Array(asked[.internet(.adsbfi)]!.prefix(4)), [0, 31, 91, 211].map { TimeInterval($0) }, "waits double, capped at 2 minutes")
        run(&s, from: 600, to: 750) { _, now in ok(now) }
        XCTAssertEqual(s.status(at: start + 750), .live(internet: .adsbfi, receiver: false))
    }

    func testEverythingDownFromTheStartIsReportedNotHidden() {
        var s = state()
        run(&s, from: 0, to: 5) { _, _ in .failure(.unreachable) }
        XCTAssertEqual(down(s, 5), .servicesDown)
    }

    func testOneFailureDoesNotCryWolf() {
        var s = state()
        let first = s.due(at: start)[0]
        s.finish(first, .failure(.timedOut), at: start)
        XCTAssertEqual(s.status(at: start), .connecting, "the backup hasn't had its turn")
    }

    func testNoNetworkIsNamedAsSuch() {
        var s = state()
        run(&s, from: 0, to: 60) { _, _ in .failure(.offline) }
        XCTAssertEqual(down(s, 60), .noNetwork)
    }

    func testDataGoesStaleBeforeItIsCalledDown() {
        var s = state()
        run(&s, from: 0, to: 1) { _, now in ok(now) }
        run(&s, from: 1, to: 74) { _, _ in .failure(.unreachable) }
        XCTAssertEqual(s.status(at: start + 74), .live(internet: .adsbfi, receiver: false))
        XCTAssertEqual(down(s, 76), .servicesDown)
        guard case let .down(_, last, next) = s.status(at: start + 76) else { return XCTFail() }
        XCTAssertEqual(last, start)
        XCTAssertNotNil(next)
        XCTAssertTrue(Sky(s.planes, home: home, radius: 10, at: start + 76).overhead.isEmpty, "no ghost planes")
    }

    func testWholeDayOutageStaysWithinTheBackupAllowance() {
        var s = state()
        let asked = run(&s, from: 0, to: 86400) { _, _ in .failure(.timedOut) }
        XCTAssertLessThan(asked[.internet(.adsblol)]!.count, 500)
        XCTAssertLessThan(asked[.internet(.adsbfi)]!.count, 730)
    }

    func testDayWithOnlyTheBackupStaysWithinItsAllowance() {
        var s = state(); s.isOpen = true
        let asked = run(&s, from: 0, to: 86400) { r, now in r.feed == .internet(.adsbfi) ? .failure(.http(500, retryAfter: nil)) : ok(now) }
        XCTAssertLessThan(asked[.internet(.adsblol)]!.count, 500)
        XCTAssertGreaterThan(asked[.internet(.adsblol)]!.count, 300)
    }

    func testRecoversWithinTwoMinutesOfServicesReturning() {
        var s = state()
        run(&s, from: 0, to: 7200) { _, _ in .failure(.unreachable) }
        run(&s, from: 7200, to: 7321) { _, now in ok(now) }
        XCTAssertNil(down(s, 7321))
    }

    func testNetworkReturningRetriesAtOnce() {
        var s = state()
        run(&s, from: 0, to: 1000) { _, _ in .failure(.offline) }
        s.retryNow(at: start + 1000)
        XCTAssertEqual(s.due(at: start + 1000).map(\.feed), [.internet(.adsbfi)])
    }

    func testTryNowCannotBeHammered() {
        var s = state()
        run(&s, from: 0, to: 2) { _, _ in .failure(.unreachable) }
        s.retryNow(at: start + 2)
        XCTAssertTrue(s.due(at: start + 2).isEmpty)
    }

    func testRateLimitIsObeyedEvenWhenAskedToRetry() {
        var s = state()
        run(&s, from: 0, to: 2) { _, _ in .failure(.http(429, retryAfter: 900)) }
        XCTAssertEqual(down(s, 2), .rateLimited)
        s.retryNow(at: start + 100)
        XCTAssertTrue(s.due(at: start + 100).isEmpty)
        XCTAssertTrue(s.due(at: start + 899).isEmpty)
        XCTAssertFalse(s.due(at: start + 902).isEmpty)
    }

    func testAbsurdRetryAfterIsCappedAtAnHour() {
        var s = state()
        run(&s, from: 0, to: 2) { _, _ in .failure(.http(429, retryAfter: 1e12)) }
        XCTAssertFalse(s.due(at: start + 3602).isEmpty)
    }

    func testClockJumpingBackwardsDoesNotStallUpdates() {
        var s = state()
        run(&s, from: 0, to: 300) { _, _ in .failure(.unreachable) }
        XCTAssertFalse(s.due(at: start - 86400).isEmpty)
    }

    func testARequestThatNeverReturnsIsAbandoned() {
        var s = state()
        let lost = s.due(at: start)[0]
        let next = s.due(at: start + 91)
        XCTAssertEqual(next.count, 1)
        s.finish(lost, ok(start), at: start + 92)
        XCTAssertNil(s.lastData, "the late answer is ignored")
    }

    func testMovingFarDropsOldPlanesAndOldAnswers() {
        var s = state()
        run(&s, from: 0, to: 1) { _, now in ok(now) }
        let inFlight = s.due(at: start + 40)[0]
        s.setPlace(Coordinate(45, -100), at: start + 40)
        XCTAssertTrue(s.planes.isEmpty)
        s.finish(inFlight, ok(start + 40), at: start + 41)
        XCTAssertTrue(s.planes.isEmpty)
        XCTAssertFalse(s.due(at: start + 41).isEmpty)
    }

    func testReceiverKeepsWorkingWithoutInternet() {
        var s = state(receiver: "pi.local")
        run(&s, from: 0, to: 300) { r, now in r.feed == .receiver ? ok(now) : .failure(.offline) }
        XCTAssertEqual(s.status(at: start + 300), .live(internet: nil, receiver: true))
        XCTAssertEqual(s.receiver, .connected(1))
        XCTAssertEqual(s.planes.count, 1)
    }

    func testDeadReceiverLeavesInternetAlone() {
        var s = state(receiver: "pi.local")
        let asked = run(&s, from: 0, to: 120) { r, now in r.feed == .receiver ? .failure(.unreachable) : ok(now) }
        XCTAssertEqual(s.receiver, .unreachable)
        XCTAssertEqual(s.status(at: start + 120), .live(internet: .adsbfi, receiver: false))
        XCTAssertEqual(asked[.receiver]!.count, 4, "every 30 seconds")
    }

    func testReceiverIsRememberedThenSearchedForAgain() {
        var s = state(receiver: "pi.local")
        let first = s.due(at: start + 1).first { $0.feed == .receiver }!
        XCTAssertEqual(first.urls.count, 6)
        s.finish(first, ok(start + 1), at: start + 1)
        let second = s.due(at: start + 7).first { $0.feed == .receiver }!
        XCTAssertEqual(second.urls, [url])
        s.finish(second, .failure(.timedOut), at: start + 7)
        XCTAssertEqual(s.due(at: start + 40).first { $0.feed == .receiver }!.urls.count, 6)
    }

    func testTurningReceiverOffForgetsIt() {
        var s = state(receiver: "pi.local")
        let request = s.due(at: start + 1).first { $0.feed == .receiver }!
        s.setReceiver(nil, at: start + 2)
        s.finish(request, ok(start + 2), at: start + 2)
        XCTAssertEqual(s.receiver, .off)
        XCTAssertTrue(s.planes.isEmpty)
    }

    func testNonsenseReceiverAddressIsReportedUnreachable() {
        var s = state(receiver: "ftp://nope")
        _ = s.due(at: start + 2)
        XCTAssertEqual(s.receiver, .unreachable)
    }

    func testNonsenseNumbersInAFeedAreIgnored() throws {
        let json = #"{"ac":[{"hex":"a","lat":38,"lon":-98,"alt_baro":1e300,"gs":-5,"track":9999,"seen_pos":-100,"dbFlags":1e300},{"hex":"b","lat":1e9,"lon":0},7,null,"x"]}"#
        let planes = try FeedParser.parse(Data(json.utf8), receivedAt: start)
        XCTAssertEqual(planes.count, 1)
        XCTAssertNil(planes[0].altitudeFeet); XCTAssertNil(planes[0].speedKnots); XCTAssertNil(planes[0].track)
        XCTAssertEqual(planes[0].fixedAt, start); XCTAssertFalse(planes[0].military)
    }

    func testJunkRepliesAreRejected() {
        for junk in ["", "<html>Sign in to Wi-Fi</html>", "[]", "{}", #"{"ac":null}"#, #"{"ac":[{"hex":"#] {
            XCTAssertThrowsError(try FeedParser.parse(Data(junk.utf8), receivedAt: start), junk)
        }
    }

    func testDamagedDataFilesFailCleanly() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("squawklet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertThrowsError(try Lookup(folder: folder))
        for name in ["airlines.tsv", "airports.tsv"] { try Data("garbage\n".utf8).write(to: folder.appendingPathComponent(name)) }
        for bytes in [Data(), Data("OVH1".utf8), Data("OVH1".utf8) + Data([9, 0, 0, 0, 1, 2])] {
            try bytes.write(to: folder.appendingPathComponent("routes.bin"))
            XCTAssertThrowsError(try Lookup(folder: folder))
        }
        // A record pointing past the end of the file.
        try (Data("OVH1".utf8) + Data([1, 0, 0, 0]) + Data("ABC1\0\0\0\0".utf8) + Data([255, 255, 255, 0])).write(to: folder.appendingPathComponent("routes.bin"))
        XCTAssertTrue(try Lookup(folder: folder).route(callsign: "ABC1").isEmpty)
    }

    func testNamesStillWorkWithoutTheDataFiles() {
        var p = plane(at: start); p.callsign = "DAL1432"; p.type = "A321"
        XCTAssertEqual(Flight(p, lookup: nil).title, "Airbus A321")
    }
}
