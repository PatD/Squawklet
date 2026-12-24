import XCTest
@testable import SquawkletCore

final class CoreTests: XCTestCase {
    let home = Coordinate(38.5, -98.5), now = Date(timeIntervalSince1970: 1_800_000_000)
    static let lookup = try! Lookup(folder: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Data"))

    func plane(_ hex: String = "a", miles: Double, bearing: Double, track: Double = 0, alt: Double = 36000, knots: Double = 400, call: String? = nil) -> Aircraft {
        Aircraft(hex: hex, callsign: call, position: Geo.move(home, bearing: bearing, miles: miles), fixedAt: now, altitudeFeet: alt, speedKnots: knots, track: track)
    }

    func testGeometry() {
        XCTAssertEqual(Geo.miles(Coordinate(33.6367, -84.4281), Coordinate(39.8617, -104.6731)), 1199, accuracy: 5) // ATL-DEN
        for b in stride(from: 0.0, to: 360, by: 45) {
            let p = Geo.move(home, bearing: b, miles: 8)
            XCTAssertEqual(Geo.miles(home, p), 8, accuracy: 0.001)
            XCTAssertLessThan(Geo.turn(Geo.bearing(home, p), b), 0.01)
        }
        XCTAssertEqual(Geo.elevation(altitudeFeet: 36000, miles: 10), 34.2, accuracy: 0.3)
        XCTAssertEqual(Geo.compass(350), "N"); XCTAssertEqual(Geo.compass(44), "NE"); XCTAssertEqual(Geo.compass(270), "W")
        XCTAssertEqual(Geo.turn(350, 10), 20, accuracy: 0.001)
    }

    func testPlaneMovesBetweenUpdates() {
        let p = plane(miles: 5, bearing: 270, track: 90)
        XCTAssertEqual(Geo.miles(p.position, p.position(at: now.addingTimeInterval(30))), 400 * 1.150779 / 120, accuracy: 0.01)
    }

    func testSkyPicksHighestAndPredictsArrivals() {
        let sky = Sky([plane("low", miles: 2.6, bearing: 265, alt: 3500), plane("high", miles: 4.2, bearing: 45),
                       plane("coming", miles: 31, bearing: 285, track: 100), plane("leaving", miles: 31, bearing: 285, track: 280),
                       plane("missing", miles: 31, bearing: 285, track: 150)], home: home, radius: 10, at: now)
        XCTAssertEqual(sky.overhead.map(\.id), ["high", "low"])
        XCTAssertEqual(sky.approaching.map(\.contact.id), ["coming"])
        XCTAssertEqual(sky.approaching[0].seconds, 21.0 / 460.3 * 3600, accuracy: 15)
    }

    func testStaleAndGroundedPlanesAreDropped() {
        var ground = plane(miles: 1, bearing: 0); ground.onGround = true
        XCTAssertTrue(Sky([ground], home: home, radius: 10, at: now).overhead.isEmpty)
        XCTAssertTrue(Sky([plane(miles: 1, bearing: 0)], home: home, radius: 10, at: now.addingTimeInterval(61)).overhead.isEmpty)
    }

    func testParsesBothFeedShapes() throws {
        let internet = #"{"ac":[{"hex":"A1B2C3","flight":"DAL1432 ","t":"A321","desc":"AIRBUS A-321","alt_baro":36000,"gs":389.5,"track":285.1,"lat":38.54,"lon":-98.44,"seen_pos":1.5},{"hex":"nopos"},{"hex":"g","lat":1,"lon":1,"alt_baro":"ground"}],"now":1}"#
        let receiver = #"{"now":1.5,"messages":3,"aircraft":[{"hex":"a1b2c3","lat":38.55,"lon":-98.45,"seen_pos":0.2,"alt_baro":36025}]}"#
        let a = try FeedParser.parse(Data(internet.utf8), receivedAt: now), b = try FeedParser.parse(Data(receiver.utf8), receivedAt: now)
        XCTAssertEqual(a.count, 2); XCTAssertEqual(a[0].callsign, "DAL1432"); XCTAssertTrue(a[1].onGround)
        XCTAssertEqual(a[0].fixedAt, now.addingTimeInterval(-1.5))
        for merged in [FeedParser.merge(a, b), FeedParser.merge(b, a)] {
            let p = merged.first { $0.hex == "a1b2c3" }!
            XCTAssertEqual(p.altitudeFeet, 36025); XCTAssertEqual(p.callsign, "DAL1432"); XCTAssertEqual(p.type, "A321")
        }
        XCTAssertThrowsError(try FeedParser.parse(Data(#"{"message":"no key"}"#.utf8), receivedAt: now))
    }

    func testNames() {
        var p = plane(miles: 1, bearing: 0, call: "DAL1432"); p.type = "A321"
        var f = Flight(p, lookup: Self.lookup)
        XCTAssertEqual(f.code, "DL"); XCTAssertEqual(f.number, "DL1432"); XCTAssertEqual(f.title, "Delta 1432"); XCTAssertEqual(f.typeName, "Airbus A321")
        p.callsign = "N7261Q"; p.registration = "N7261Q"; p.type = "C172"; f = Flight(p, lookup: Self.lookup)
        XCTAssertEqual(f.code, "C172"); XCTAssertEqual(f.title, "Cessna 172"); XCTAssertFalse(f.isAirline); XCTAssertEqual(f.subtitle, "N7261Q")
        p.callsign = "SWA2218"; XCTAssertEqual(Flight(p, lookup: Self.lookup).title, "Southwest 2218")
        p.type = "XX99"; p.typeName = "ACMEPLANE Zip 9"; XCTAssertEqual(Flight(p, lookup: Self.lookup).typeName, "Acmeplane Zip 9")
        XCTAssertEqual(Lookup.shortCode(icao: "UPS", iata: "5X"), "UPS"); XCTAssertEqual(Lookup.shortCode(icao: "JBU", iata: "B6"), "B6")
    }

    func testRoutesAreFoundAndChecked() {
        let l = Self.lookup
        XCTAssertEqual(l.route(callsign: "FFT686").map(\.code), ["DEN", "DCA"])
        XCTAssertTrue(l.route(callsign: "ZZZ99999").isEmpty); XCTAssertTrue(l.route(callsign: "").isEmpty)
        let kansas = Coordinate(38.95, -98.1)
        XCTAssertEqual(l.leg(callsign: "FFT686", at: kansas, track: 94)?.to.code, "DCA")
        XCTAssertNil(l.leg(callsign: "FFT686", at: kansas, track: 270), "wrong way")
        XCTAssertNil(l.leg(callsign: "FFT686", at: Coordinate(30, -98), track: 94), "nowhere near")
        XCTAssertEqual(l.leg(callsign: "FFT686", at: kansas, track: 94)!.progress(at: kansas), 0.24, accuracy: 0.03)
    }

    func testOnlyRoundedPositionIsSent() {
        XCTAssertEqual(FlightSource.adsbfi.url(near: Coordinate(38.512345, -98.498765)).absoluteString, "https://opendata.adsb.fi/api/v3/lat/38.51/lon/-98.50/dist/45")
    }

    func testReceiverAddresses() {
        XCTAssertEqual(HomeReceiver.candidates("raspberrypi.local").count, 6)
        XCTAssertEqual(HomeReceiver.candidates("raspberrypi.local")[0].absoluteString, "http://raspberrypi.local/data/aircraft.json")
        XCTAssertEqual(HomeReceiver.candidates("192.168.1.9:8080").first?.absoluteString, "http://192.168.1.9:8080/data/aircraft.json")
        XCTAssertEqual(HomeReceiver.candidates("http://pi/tar1090/").first?.absoluteString, "http://pi/tar1090/data/aircraft.json")
        XCTAssertEqual(HomeReceiver.candidates("http://pi/x/aircraft.json").count, 1)
        XCTAssertTrue(HomeReceiver.candidates("  ").isEmpty); XCTAssertTrue(HomeReceiver.candidates("ftp://pi").isEmpty)
    }
}
