import XCTest
@testable import SquawkletCore

final class PauseUpdateTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testTimedPauseEndsByItself() {
        var pause = UpdatePause()
        pause.forAnHour(from: now)
        XCTAssertTrue(pause.isOn && pause.endsByItself)
        XCTAssertFalse(pause.expire(at: now.addingTimeInterval(3599)))
        XCTAssertTrue(pause.expire(at: now.addingTimeInterval(3600)))
        XCTAssertFalse(pause.isOn)
    }

    func testOpenEndedPauseWaitsToBeResumed() {
        var pause = UpdatePause()
        pause.untilResumed()
        XCTAssertFalse(pause.expire(at: now.addingTimeInterval(1_000_000)))
        XCTAssertTrue(pause.isOn)
        pause.resume()
        XCTAssertFalse(pause.isOn)
    }

    func testSavedPause() {
        XCTAssertTrue(UpdatePause(saved: now.addingTimeInterval(60), now: now).isOn)
        XCTAssertFalse(UpdatePause(saved: now.addingTimeInterval(-60), now: now).isOn)
        // The clock was set back.
        XCTAssertFalse(UpdatePause(saved: now.addingTimeInterval(90_000), now: now).isOn)
        XCTAssertTrue(UpdatePause(saved: .distantFuture, now: now).isOn)
        XCTAssertFalse(UpdatePause(saved: nil, now: now).isOn)
    }

    func testPausingForgetsPlanes() {
        var feeds = FeedState()
        feeds.setPlace(Coordinate(38.5, -98.5), at: now)
        let asked = feeds.due(at: now)
        feeds.forgetPlanes()
        // The answer to a question asked before the pause is ignored.
        feeds.finish(asked[0], .success(FeedAnswer(url: asked[0].urls[0], planes: [])), at: now)
        XCTAssertNil(feeds.lastData)
        XCTAssertEqual(feeds.due(at: now.addingTimeInterval(1)).count, 1)
    }

    private func check(_ tag: String, _ current: String, status: Int = 200) -> UpdateCheck {
        UpdateCheck.read(status: status, body: Data("{\"tag_name\":\"\(tag)\"}".utf8), current: current)
    }

    func testVersions() {
        XCTAssertEqual(check("v1.0.0", "1.0.0"), .upToDate)
        XCTAssertEqual(check("v1.0", "1.0.0"), .upToDate)
        XCTAssertEqual(check("v0.9", "1.0.0"), .upToDate)
        XCTAssertEqual(check("v1.10.0", "1.9.0"), .newer("1.10.0"))
        XCTAssertEqual(check("1.0.1", "1.0"), .newer("1.0.1"))
    }

    func testUnhappyAnswers() {
        XCTAssertEqual(check("v2", "1.0.0", status: 404), .noneReleased)
        XCTAssertEqual(check("v2", "1.0.0", status: 403), .failed)
        XCTAssertEqual(check("nightly", "1.0.0"), .failed)
        XCTAssertEqual(check("1..2", "1.0.0"), .failed)
        XCTAssertEqual(check("-1", "1.0.0"), .failed)
        XCTAssertEqual(UpdateCheck.read(status: nil, body: nil, current: "1.0.0"), .failed)
        XCTAssertEqual(UpdateCheck.read(status: 200, body: Data("<html>".utf8), current: "1.0.0"), .failed)
    }
}
