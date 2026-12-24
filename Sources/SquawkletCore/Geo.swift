import Foundation

public struct Coordinate: Equatable, Sendable, Codable {
    public var lat: Double
    public var lon: Double
    public init(_ lat: Double, _ lon: Double) { self.lat = lat; self.lon = lon }

    /// About a mile of precision: all that ever leaves the Mac.
    public var rounded: Coordinate { Coordinate((lat * 100).rounded() / 100, (lon * 100).rounded() / 100) }
}

public enum Geo {
    public static let earthMiles = 3958.8
    public static let milesPerNauticalMile = 1.150779
    static func rad(_ d: Double) -> Double { d * .pi / 180 }
    static func deg(_ r: Double) -> Double { r * 180 / .pi }
    public static func wrap(_ d: Double) -> Double { let r = d.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }

    public static func miles(_ a: Coordinate, _ b: Coordinate) -> Double {
        let p = rad(a.lat), q = rad(b.lat), dl = rad(b.lon - a.lon)
        let h = pow(sin((q - p) / 2), 2) + cos(p) * cos(q) * pow(sin(dl / 2), 2)
        return 2 * earthMiles * asin(min(1, sqrt(h)))
    }

    /// Compass direction from `a` to `b`, 0 to 360.
    public static func bearing(_ a: Coordinate, _ b: Coordinate) -> Double {
        let p = rad(a.lat), q = rad(b.lat), dl = rad(b.lon - a.lon)
        return wrap(deg(atan2(sin(dl) * cos(q), cos(p) * sin(q) - sin(p) * cos(q) * cos(dl))))
    }

    public static func move(_ a: Coordinate, bearing: Double, miles: Double) -> Coordinate {
        let d = miles / earthMiles, b = rad(bearing), p = rad(a.lat)
        let q = asin(sin(p) * cos(d) + cos(p) * sin(d) * cos(b))
        let l = rad(a.lon) + atan2(sin(b) * sin(d) * cos(p), cos(d) - sin(p) * sin(q))
        return Coordinate(deg(q), wrap(deg(l) + 180) - 180)
    }

    /// Smallest angle between two compass directions, 0 to 180.
    public static func turn(_ a: Double, _ b: Double) -> Double { abs(wrap(a - b + 180) - 180) }

    /// How far above the horizon something is, allowing for the Earth's curve.
    public static func elevation(altitudeFeet: Double, miles: Double) -> Double {
        let height = altitudeFeet / 5280 - miles * miles / (2 * earthMiles)
        return deg(atan2(height, max(miles, 0.01)))
    }

    public static func compass(_ bearing: Double) -> String {
        ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][Int((wrap(bearing) + 22.5) / 45) % 8]
    }
}
