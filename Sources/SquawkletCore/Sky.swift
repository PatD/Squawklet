import Foundation

public struct Contact: Equatable, Sendable, Identifiable {
    public var id: String { aircraft.hex }
    public var aircraft: Aircraft
    public var position: Coordinate
    public var miles: Double
    public var bearing: Double
    /// Degrees above the horizon; nil when the plane doesn't report altitude.
    public var elevation: Double?
}

public struct Approach: Equatable, Sendable {
    public var contact: Contact
    public var seconds: TimeInterval
}

public struct Sky: Equatable, Sendable {
    /// Highest in the sky first.
    public var overhead: [Contact] = []
    /// Soonest first.
    public var approaching: [Approach] = []
    /// Planes declaring trouble anywhere in the search area, nearest first.
    public var emergencies: [Contact] = []
    /// Everything airborne in the search area, nearest first, for the radar when zoomed out.
    public var nearby: [Contact] = []
    public init() {}

    public static let searchMiles = 50.0
    static let staleAfter: TimeInterval = 60
    static let lookAhead: TimeInterval = 15 * 60

    public init(_ aircraft: [Aircraft], home: Coordinate, radius: Double, at now: Date) {
        for plane in aircraft where !plane.onGround && now.timeIntervalSince(plane.fixedAt) < Self.staleAfter {
            let contact = Contact(plane, home: home, at: now)
            if plane.alert != nil, contact.miles <= Self.searchMiles { emergencies.append(contact) }
            if contact.miles <= Self.searchMiles { nearby.append(contact) }
            if contact.miles <= radius {
                overhead.append(contact)
            } else if let seconds = contact.secondsUntil(within: radius), seconds <= Self.lookAhead {
                approaching.append(Approach(contact: contact, seconds: seconds))
            }
        }
        overhead.sort { ($0.elevation ?? -1, -$0.miles) > ($1.elevation ?? -1, -$1.miles) }
        approaching.sort { $0.seconds < $1.seconds }
        emergencies.sort { $0.miles < $1.miles }
        nearby.sort { $0.miles < $1.miles }
    }

    /// What a radar showing `scale` miles draws: everything within its range, and everything overhead.
    public func onScope(_ scale: Double) -> [Contact] {
        let here = Set(overhead.map(\.id))
        return overhead + nearby.filter { !here.contains($0.id) && $0.miles <= scale }
    }
}

extension Contact {
    public init(_ plane: Aircraft, home: Coordinate, at now: Date) {
        let position = plane.position(at: now), miles = Geo.miles(home, position)
        self.init(aircraft: plane, position: position, miles: miles, bearing: Geo.bearing(home, position),
                  elevation: plane.altitudeFeet.map { Geo.elevation(altitudeFeet: $0, miles: miles) })
    }

    /// Time until it crosses into `radius` on its current heading, or nil if it will miss.
    func secondsUntil(within radius: Double) -> TimeInterval? {
        guard let mph = aircraft.speedMph, mph > 30, let track = aircraft.track else { return nil }
        let b = Geo.rad(bearing), t = Geo.rad(track)
        let x = miles * sin(b), y = miles * cos(b), dx = sin(t), dy = cos(t)
        let along = -(x * dx + y * dy)
        let missSquared = miles * miles - along * along
        guard along > 0, missSquared <= radius * radius else { return nil }
        return (along - sqrt(radius * radius - missSquared)) / mph * 3600
    }
}
