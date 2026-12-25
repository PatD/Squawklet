import XCTest
@testable import SquawkletCore

final class ExtrasTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let home = Coordinate(38.5, -98.5)

    private func plane(_ type: String?, category: String? = nil, military: Bool = false) -> Aircraft {
        var p = Aircraft(hex: "abc", type: type, position: home, fixedAt: Date(), military: military)
        p.category = category
        return p
    }

    func testZoomStaysInRange() {
        XCTAssertEqual(Zoom.apply(10, factor: 2), 5)
        XCTAssertEqual(Zoom.apply(10, factor: 0.5), 20)
        XCTAssertEqual(Zoom.apply(40, factor: 0.1), 50)
        XCTAssertEqual(Zoom.apply(10, factor: 0), 10)
    }

    func testShapes() {
        XCTAssertEqual(PlaneKind(plane("EC35")), .helicopter)
        XCTAssertEqual(PlaneKind(plane(nil, category: "A7")), .helicopter)
        XCTAssertEqual(PlaneKind(plane("H60", military: true)), .helicopter)
        XCTAssertEqual(PlaneKind(plane(nil, category: "B1")), .glider)
        XCTAssertEqual(PlaneKind(plane("C17", military: true)), .military)
        XCTAssertEqual(PlaneKind(plane("B77W")), .jumbo)
        XCTAssertEqual(PlaneKind(plane("C172")), .small)
        XCTAssertEqual(PlaneKind(plane("A320")), .jet)
    }

    func testFeedReadsNewDetails() throws {
        let json = #"{"ac":[{"hex":"a1","lat":38.5,"lon":-98.5,"category":"a3","year":"2004","baro_rate":-1200}]}"#
        let p = try XCTUnwrap(FeedParser.parse(Data(json.utf8), receivedAt: Date()).first)
        XCTAssertEqual(p.category, "A3")
        XCTAssertEqual(p.year, 2004)
        XCTAssertEqual(p.verticalRate, -1200)
        XCTAssertEqual(HeightHistory.trend(p.verticalRate), -1)
        XCTAssertEqual(HeightHistory.trend(100), 0)
    }

    func testHeightsAreSpacedOutAndCapped() {
        var history = HeightHistory()
        let start = Date(timeIntervalSince1970: 0)
        for i in 0..<200 {
            history.record([Aircraft(hex: "a", position: home, fixedAt: start + Double(i) * 5, altitudeFeet: Double(i))])
        }
        XCTAssertEqual(history.feet("a").count, HeightHistory.keep)
        XCTAssertEqual(history.feet("a").last, 198)
        history.keep(only: [])
        XCTAssertTrue(history.feet("a").isEmpty)
    }

    func testSizeInSchoolBuses() throws {
        XCTAssertEqual(TypeFacts.of("C172")?.inBuses, "shorter than a school bus")
        XCTAssertEqual(TypeFacts.of("B738")?.inBuses, "as long as 2.9 school buses")
        XCTAssertNil(TypeFacts.of("ZZZZ"))
    }

    func testNearbyReachesBeyondTheRadius() {
        let now = Date()
        let far = Aircraft(hex: "far", position: Geo.move(home, bearing: 90, miles: 30), fixedAt: now)
        let gone = Aircraft(hex: "gone", position: Geo.move(home, bearing: 90, miles: 80), fixedAt: now)
        let sky = Sky([far, gone], home: home, radius: 10, at: now)
        XCTAssertTrue(sky.overhead.isEmpty)
        XCTAssertEqual(sky.nearby.map(\.id), ["far"])
    }

    func testMapReply() throws {
        let json = #"""
        {"elements":[
          {"type":"way","tags":{"highway":"trunk"},"geometry":[{"lat":38.5,"lon":-98.5},{"lat":38.5001,"lon":-98.5},{"lat":38.6,"lon":-98.5}]},
          {"type":"way","tags":{"aeroway":"runway"},"geometry":[{"lat":38.4,"lon":-98.4},{"lat":38.41,"lon":-98.4}]},
          {"type":"node","lat":38.7,"lon":-98.6,"tags":{"place":"town","name":"Ada"}},
          {"type":"node","lat":38.8,"lon":-98.6,"tags":{"place":"city","name":"Zenda"}}
        ]}
        """#
        let map = try XCTUnwrap(MapData.parse(Data(json.utf8)))
        XCTAssertEqual(map.lines.map(\.isRunway), [false, true])
        XCTAssertEqual(map.lines[0].points.count, 2)
        XCTAssertEqual(map.towns.map(\.name), ["Zenda", "Ada"])
        XCTAssertNil(MapData.parse(Data("<html>busy</html>".utf8)))
        XCTAssertNil(MapData.parse(Data(#"{"elements":[],"remark":"runtime error: timed out"}"#.utf8)))
        XCTAssertTrue(MapData.query(around: Coordinate(38.512345, -98.5)).contains("38.5%2C-98.5%29"))
    }

    func testCrowdedMapKeepsRunwaysAndWhatIsNearest() throws {
        func way(_ tags: String, _ lat: Double) -> String {
            #"{"type":"way","tags":{\#(tags)},"geometry":[{"lat":\#(lat),"lon":-98.5},{"lat":\#(lat + 0.01),"lon":-98.5}]}"#
        }
        let minor = #""highway":"secondary""#
        var ways = (0..<MapData.maxLines).map { _ in way(minor, 39.0) }
        ways += [way(minor, 38.5), way(#""highway":"trunk""#, 39.2), way(#""aeroway":"runway""#, 39.3)]
        let map = try XCTUnwrap(MapData.parse(Data(#"{"elements":[\#(ways.joined(separator: ","))]}"#.utf8), near: home))
        XCTAssertEqual(map.lines.count, MapData.maxLines)
        XCTAssertTrue(map.lines.contains { $0.isRunway })
        XCTAssertTrue(map.lines.contains { $0.points[0].lat == 38.5 })
        // A main road farther off than everything else gives way to the nearer ones.
        XCTAssertFalse(map.lines.contains { $0.points[0].lat == 39.2 })
    }

    func testAirfieldsNearHomeBiggestFirst() {
        let list = "AAA\tNear Strip\t38.51\t-98.50\t2\nBBB\tCounty\t38.70\t-98.50\t1\nCCC\tFar Away\t45.0\t-98.5\t0\nbroken line\n"
        XCTAssertEqual(Airfield.near(home, miles: 50, in: list).map(\.code), ["BBB", "AAA"])
        XCTAssertEqual(Airfield.near(home, miles: 5, in: list).map(\.name), ["Near Strip"])
    }

    func testLogbookReadsBackWhatItWrote() throws {
        let zone = TimeZone(identifier: "UTC")!
        func entry(_ hour: Int, hex: String, flight: String = "", from: String = "", feet: Double) -> LogEntry {
            let at = utc.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: hour))!
            var e = LogEntry(firstSeen: at, lastSeen: at + 60)
            e.hex = hex; e.flight = flight; e.from = from; e.altitudeFeet = feet; e.type = "Big, \"fast\" one"
            return e
        }
        let written = [entry(9, hex: "a", feet: 3000), entry(14, hex: "b", flight: "DL1", from: "FAR", feet: 36000),
                       entry(14, hex: "a", from: "NEAR", feet: 2500)]
        let csv = LogbookCSV.header + "\r\n" + written.map { LogbookCSV.row($0, timeZone: zone) }.joined(separator: "\n") + "\n"
        let history = History(csv: csv, timeZone: zone)
        XCTAssertEqual(history.entries.count, 3)
        XCTAssertEqual(history.entries[0].type, "Big, \"fast\" one")
        XCTAssertEqual(history.seen(hex: "a", flight: nil).times, 2)
        XCTAssertEqual(history.seen(hex: "a", flight: nil).ordinal, "3rd")
        XCTAssertEqual(history.seen(hex: "zzz", flight: "DL1").times, 1)
        XCTAssertEqual(History.Seen(times: 10).ordinal, "11th")

        let airports = ["FAR": Airport(code: "FAR", city: "Far", position: Coordinate(0, 0)),
                        "NEAR": Airport(code: "NEAR", city: "Near", position: home)]
        let day = history.day(written[0].firstSeen, home: home, calendar: utc) { airports[$0] }
        XCTAssertEqual(day.planes, 3)
        XCTAssertEqual(day.highest?.hex, "b")
        XCTAssertEqual(day.farthest?.entry.hex, "b")
        XCTAssertEqual(day.busiestHour, 14)
        XCTAssertEqual(day.busiestCount, 2)
        XCTAssertEqual(history.day(written[0].firstSeen + 86400, home: home, calendar: utc) { airports[$0] }.planes, 0)
    }

    func testPingIsAWaveFile() {
        let wav = Ping.wav()
        XCTAssertEqual(wav.prefix(4), Data("RIFF".utf8))
        XCTAssertEqual(wav.count, 44 + 11025 * 2)
    }
}
