import XCTest
@testable import SquawkletCore

final class SantaTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ second: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, second: second))!
    }

    func testOnlyOnChristmasEve() {
        XCTAssertNotNil(Santa.position(at: date(12, 24, 0), calendar: utc))
        XCTAssertNotNil(Santa.position(at: date(12, 24, 23), calendar: utc))
        XCTAssertNil(Santa.position(at: date(12, 23, 23), calendar: utc))
        XCTAssertNil(Santa.position(at: date(12, 25, 0), calendar: utc))
        XCTAssertNil(Santa.position(at: date(6, 24, 12), calendar: utc))
    }

    func testCrossesWestToEastNorthOfYou() throws {
        let early = try XCTUnwrap(Santa.position(at: date(12, 24, 20, 5), calendar: utc))
        let later = try XCTUnwrap(Santa.position(at: date(12, 24, 20, 15), calendar: utc))
        XCTAssertGreaterThan(later.x, early.x)
        XCTAssertLessThan(early.y, 0)
        XCTAssertLessThan(later.y, 0)
    }
}
