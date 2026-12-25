import XCTest
@testable import SquawkletCore

final class AccessibilityTests: XCTestCase {
    let home = Coordinate(38.5, -98.5), now = Date(timeIntervalSince1970: 1_800_000_000)

    private func contact(_ change: (inout Aircraft) -> Void = { _ in }) -> Contact {
        var plane = Aircraft(hex: "a", callsign: "DAL1423", type: "A320", position: Geo.move(home, bearing: 45, miles: 4.2),
                             fixedAt: now, altitudeFeet: 31040, speedKnots: 400, track: 90)
        change(&plane)
        return Contact(plane, home: home, at: now)
    }

    func testPlanesAreSpokenInWords() {
        XCTAssertEqual(Spoken.plane(contact(), title: "Delta 1423"), "Delta 1423, jet, 4.2 miles northeast, 31000 feet")
        XCTAssertEqual(Spoken.plane(contact { $0.verticalRate = 1500 }, title: "Delta 1423"), "Delta 1423, jet, 4.2 miles northeast, 31000 feet and climbing")
        XCTAssertEqual(Spoken.plane(contact { $0.altitudeFeet = nil }, title: "Delta 1423"), "Delta 1423, jet, 4.2 miles northeast")
        XCTAssertTrue(Spoken.plane(contact { $0.squawk = "7700" }, title: "Delta 1423").hasPrefix("Emergency declared, Delta 1423"))
        XCTAssertEqual(Spoken.away(miles: 1, bearing: 359), "1 mile north")
    }

    func testTextStandsOutInEveryTheme() {
        for theme in ColorTheme.allCases {
            for strong in [false, true] {
                let p = Palette(theme, strong: strong)
                XCTAssertGreaterThanOrEqual(p.soft.contrast(with: p.dial), 4.5, "\(theme)")
                XCTAssertGreaterThanOrEqual(p.soft.over(p.dial, p.town).contrast(with: p.dial), 4.5, "towns, \(theme)")
                // Bold, so it needs less.
                XCTAssertGreaterThanOrEqual(p.main.over(p.dial, p.distant * 0.85).contrast(with: p.dial), 3, "distant planes, \(theme)")
            }
            let p = Palette(theme, strong: true), usual = Palette(theme)
            XCTAssertGreaterThan(p.soft.contrast(with: p.screen), usual.soft.contrast(with: usual.screen))
            XCTAssertGreaterThanOrEqual(p.main.over(p.screen, p.line).contrast(with: p.screen), 3, "rings, \(theme)")
            XCTAssertGreaterThanOrEqual(p.main.over(p.dial, p.road).contrast(with: p.dial), 3, "roads, \(theme)")
            XCTAssertGreaterThanOrEqual(p.main.over(p.dial, p.distant * p.faded).contrast(with: p.dial), 4.5, "planes between sweeps, \(theme)")
        }
        XCTAssertEqual(RGB(0, 0, 0).contrast(with: RGB(1, 1, 1)), 21, accuracy: 0.01)
    }

    func testShortcut() throws {
        XCTAssertEqual(Shortcut.standard.symbols, "⌃⌥S")
        XCTAssertEqual(Shortcut.standard.words, "Control Option S")
        XCTAssertTrue(Shortcut.standard.clashesWithVoiceOver)
        let r = try XCTUnwrap(Shortcut(pressed: 15, characters: "r", modifiers: [.command, .shift, .control]))
        XCTAssertEqual(r.symbols, "⌃⇧⌘R")
        XCTAssertFalse(r.clashesWithVoiceOver)
        XCTAssertEqual(Shortcut(pressed: 123, characters: "\u{F702}", modifiers: [.control, .command])?.key, "Left Arrow")
        XCTAssertNil(Shortcut(pressed: 8, characters: "c", modifiers: .command), "would take Copy from every app")
        XCTAssertNil(Shortcut(pressed: 8, characters: "c", modifiers: [.option, .shift]), "types a character")
        XCTAssertNil(Shortcut(pressed: 105, characters: "\u{F710}", modifiers: [.control, .command]), "a key with no name")
        XCTAssertEqual(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(r)), r)
    }
}
