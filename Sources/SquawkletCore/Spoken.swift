import Foundation

/// What VoiceOver says for the symbols on the radar, in words rather than abbreviations.
public enum Spoken {
    public static func direction(_ bearing: Double) -> String {
        ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"][Int((Geo.wrap(bearing) + 22.5) / 45) % 8]
    }

    public static func away(miles: Double, bearing: Double) -> String {
        let shown = String(format: "%.1f", miles)
        return "\(shown == "1.0" ? "1 mile" : shown + " miles") \(direction(bearing))"
    }

    public static func plane(_ contact: Contact, title: String) -> String {
        let plane = contact.aircraft
        var parts = [title]
        if let alert = plane.alert { parts.insert(alert.title, at: 0) }
        parts.append(PlaneKind(plane).title.lowercased())
        parts.append(away(miles: contact.miles, bearing: contact.bearing))
        if let feet = plane.altitudeFeet {
            parts.append("\(Int((max(0, feet) / 100).rounded()) * 100) feet" + [" and descending", "", " and climbing"][HeightHistory.trend(plane.verticalRate) + 1])
        }
        return parts.joined(separator: ", ")
    }
}

extension PlaneKind {
    public var title: String {
        switch self {
        case .jet: return "Jet"
        case .small: return "Small plane"
        case .jumbo: return "Large jet"
        case .helicopter: return "Helicopter"
        case .military: return "Military"
        case .glider: return "Glider"
        }
    }
}
