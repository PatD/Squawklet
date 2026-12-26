import Foundation

/// How far the radar shows.
public enum Zoom {
    public static let range = 5.0...Sky.searchMiles

    /// `factor` above 1 zooms in, showing fewer miles.
    public static func apply(_ miles: Double, factor: Double) -> Double {
        guard factor > 0, factor.isFinite else { return miles }
        return min(max(miles / factor, range.lowerBound), range.upperBound)
    }
}

/// The radar seen from the side in Screaming Firehawks mode: a disc on the ground, with each plane standing over its spot at its height.
public enum Tilt {
    /// How flat the disc looks: 1 would be straight down.
    public static let squash = 0.4
    /// Points from the middle of the disc to its rim.
    public static let reach = 156.0
    /// Points up for every 1,000 feet.
    public static let rise = 2.5
    /// Planes above this are drawn at it.
    public static let ceiling = 45_000.0

    /// Points above its spot on the ground.
    public static func lift(_ feet: Double?) -> Double { min(max(feet ?? 0, 0), ceiling) / 1000 * rise }

    /// Where something is from the middle of the disc: x to the right, y down.
    public static func offset(miles: Double, bearing: Double, up: Double, scale: Double, feet: Double? = nil) -> (x: Double, y: Double) {
        let r = miles / scale * reach, a = Geo.rad(bearing - up)
        return (r * sin(a), -r * cos(a) * squash - lift(feet))
    }
}

/// Which silhouette to draw.
public enum PlaneKind: Equatable, Sendable {
    case jet, small, jumbo, helicopter, military, glider

    private static let helicopters: Set<String> = ["R22", "R44", "R66", "B06", "B407", "B412", "B429", "B505", "EC20", "EC30", "EC35", "EC45", "EC55", "EC75", "AS50", "AS55", "AS65", "A109", "A119", "A139", "A169", "A189", "H47", "H53", "H60", "H64", "H500", "S76", "S92", "UH1"]
    private static let jumbos: Set<String> = ["A124", "A225", "A306", "A310", "A332", "A333", "A338", "A339", "A342", "A343", "A345", "A346", "A359", "A35K", "A388", "B741", "B742", "B743", "B744", "B748", "B762", "B763", "B764", "B772", "B773", "B778", "B779", "B77L", "B77W", "B788", "B789", "B78X", "MD11", "DC10", "IL96"]

    public init(_ plane: Aircraft) {
        let type = plane.type ?? "", category = plane.category ?? ""
        if category == "A7" || Self.helicopters.contains(type) { self = .helicopter }
        else if category == "B1" || type == "GLID" { self = .glider }
        else if plane.military { self = .military }
        else if category == "A5" || Self.jumbos.contains(type) { self = .jumbo }
        else if Flight.isSmall(plane) { self = .small }
        else { self = .jet }
    }
}

/// Recent heights of each plane, for the little climb graph.
public struct HeightHistory: Sendable {
    public static let keep = 60
    static let spacing: TimeInterval = 10
    private var heights: [String: [(at: Date, feet: Double)]] = [:]
    public init() {}

    public mutating func record(_ planes: [Aircraft]) {
        for plane in planes {
            guard let feet = plane.altitudeFeet, !plane.onGround else { continue }
            var list = heights[plane.hex] ?? []
            if let last = list.last, plane.fixedAt.timeIntervalSince(last.at) < Self.spacing { continue }
            list.append((plane.fixedAt, feet))
            if list.count > Self.keep { list.removeFirst(list.count - Self.keep) }
            heights[plane.hex] = list
        }
    }

    public mutating func keep(only ids: Set<String>) { heights = heights.filter { ids.contains($0.key) } }

    public func feet(_ id: String) -> [Double] { heights[id]?.map(\.feet) ?? [] }

    /// Climbing or descending, ignoring the gentle wobble of level flight.
    public static func trend(_ feetPerMinute: Double?) -> Int {
        guard let rate = feetPerMinute, abs(rate) >= 300 else { return 0 }
        return rate > 0 ? 1 : -1
    }
}

/// Typical figures for common types, from the makers' published specifications.
public struct TypeFacts: Equatable, Sendable {
    public var seats: String
    public var lengthFeet: Int
    public var wingspanFeet: Int

    /// A full-size American school bus.
    public static let busFeet = 45.0

    public var inBuses: String {
        let buses = Double(lengthFeet) / Self.busFeet
        if buses < 0.75 { return "shorter than a school bus" }
        if buses < 1.25 { return "about as long as a school bus" }
        return "as long as \(String(format: buses >= 3 ? "%.0f" : "%.1f", buses)) school buses"
    }

    public init(_ seats: String, _ lengthFeet: Int, _ wingspanFeet: Int) {
        self.seats = seats; self.lengthFeet = lengthFeet; self.wingspanFeet = wingspanFeet
    }

    public static func of(_ type: String?) -> TypeFacts? { type.flatMap { table[$0] } }

    static let table: [String: TypeFacts] = [
        "A19N": .init("120–160", 111, 118), "A319": .init("120–156", 111, 112), "A20N": .init("150–194", 123, 118),
        "A320": .init("150–186", 123, 112), "A21N": .init("180–244", 146, 118), "A321": .init("185–236", 146, 112),
        "BCS1": .init("100–135", 115, 115), "BCS3": .init("120–160", 127, 115), "A332": .init("210–290", 193, 198),
        "A333": .init("250–330", 209, 198), "A339": .init("260–370", 209, 210), "A359": .init("300–350", 219, 212),
        "A35K": .init("350–410", 242, 212), "A388": .init("470–615", 238, 262),
        "B737": .init("126–149", 110, 117), "B738": .init("160–189", 129, 117), "B739": .init("175–220", 138, 117),
        "B37M": .init("138–172", 117, 118), "B38M": .init("162–210", 130, 118), "B39M": .init("178–220", 138, 118),
        "B752": .init("170–235", 155, 125), "B753": .init("230–295", 178, 125), "B763": .init("200–290", 180, 156),
        "B764": .init("240–300", 201, 170), "B772": .init("300–400", 209, 200), "B77W": .init("350–400", 242, 213),
        "B77L": .init("300–320", 209, 213), "B788": .init("230–290", 186, 197), "B789": .init("280–330", 206, 197),
        "B78X": .init("300–360", 224, 197), "B744": .init("370–420", 232, 211), "B748": .init("400–470", 250, 224),
        "CRJ2": .init("50", 88, 70), "CRJ7": .init("65–70", 106, 76), "CRJ9": .init("76–90", 119, 82),
        "E145": .init("44–50", 98, 66), "E170": .init("66–78", 98, 85), "E75L": .init("70–88", 104, 94),
        "E75S": .init("70–88", 104, 85), "E190": .init("96–114", 119, 94), "E290": .init("96–114", 119, 111),
        "DH8D": .init("68–90", 108, 93), "AT76": .init("68–78", 89, 89),
        "C150": .init("2", 24, 33), "C152": .init("2", 24, 33), "C172": .init("4", 27, 36), "C182": .init("4", 29, 36),
        "C206": .init("6", 28, 36), "C208": .init("9–14", 42, 52), "SR20": .init("4–5", 26, 38), "SR22": .init("4–5", 26, 38),
        "S22T": .init("4–5", 26, 38), "P28A": .init("4", 24, 35), "DA40": .init("4", 26, 39), "DA42": .init("4", 28, 44),
        "BE36": .init("6", 27, 34), "BE20": .init("7–13", 44, 55), "B350": .init("9–11", 47, 58), "PC12": .init("6–9", 47, 53),
        "PC24": .init("8–10", 55, 56), "C56X": .init("8–10", 53, 56), "C68A": .init("8–9", 62, 72), "C700": .init("8–12", 73, 69),
        "E55P": .init("7–10", 51, 52), "CL35": .init("8–10", 69, 69), "GLF4": .init("13–19", 88, 78),
        "GLF5": .init("13–19", 96, 94), "GLF6": .init("13–19", 100, 100),
        "R22": .init("2", 29, 25), "R44": .init("4", 38, 33), "B407": .init("7", 42, 35), "EC35": .init("6–8", 40, 33),
        "C130": .init("90 troops", 98, 133), "C30J": .init("90 troops", 98, 133), "C17": .init("134 troops", 174, 170),
        "K35R": .init("3 crew", 136, 131), "V22": .init("24 troops", 57, 85), "H60": .init("11 troops", 65, 54),
    ]
}

/// A soft sonar-style ping, made on the spot so no sound file ships with the app.
public enum Ping {
    public static func wav(rate: Int = 22050, seconds: Double = 0.5) -> Data {
        let count = Int(Double(rate) * seconds)
        var data = Data()
        func put(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        func put(_ value: Int, bytes: Int) { for i in 0..<bytes { data.append(UInt8((value >> (8 * i)) & 0xff)) } }
        put("RIFF"); put(36 + count * 2, bytes: 4); put("WAVE")
        put("fmt "); put(16, bytes: 4); put(1, bytes: 2); put(1, bytes: 2); put(rate, bytes: 4); put(rate * 2, bytes: 4); put(2, bytes: 2); put(16, bytes: 2)
        put("data"); put(count * 2, bytes: 4)
        for i in 0..<count {
            let t = Double(i) / Double(rate)
            let loudness = min(1, t * 200) * exp(-t * 9) * 0.25
            put(Int(Int16(sin(2 * .pi * 1180 * t) * loudness * 32767)) & 0xffff, bytes: 2)
        }
        return data
    }
}
