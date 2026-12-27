/// Where home is, how we know, and whether we may use it. It asks macOS for nothing itself,
/// so every order that answers and permissions can arrive in is testable.
public struct PlaceState: Equatable, Sendable {
    public enum Permission: Sendable { case undecided, allowed, denied }

    public private(set) var home: Coordinate?
    /// The middle of the area home is in. Services and shared pictures get this, never `home`.
    public private(set) var area: Coordinate?
    /// Home came from macOS, not from a spot chosen on the map.
    public private(set) var fromMac = false
    /// Look again whenever the Mac wakes or the app opens.
    public private(set) var follows = false
    /// Home is kept exactly as macOS gives it, not to the nearest 250 feet. What services get stays the same.
    public private(set) var isPrecise = false
    /// How far off, in meters, macOS says a precise home may be. Nil if home isn't a precise answer.
    public private(set) var accuracy: Double?
    /// Location was turned off after we had used it. Nothing is asked for until the person says what to do.
    public private(set) var isPaused = false
    /// Someone, or `follows`, is waiting for macOS to answer. Other answers are ignored.
    public private(set) var wantsFix = false

    public init() {}

    public init(home: Coordinate, area: Coordinate?, fromMac: Bool, follows: Bool, isPrecise: Bool = false, accuracy: Double? = nil) {
        self.home = isPrecise ? home : home.stored
        self.isPrecise = isPrecise
        self.accuracy = isPrecise ? accuracy : nil
        self.area = home.shared(keeping: area)
        self.fromMac = fromMac
        self.follows = follows
    }

    private mutating func move(to place: Coordinate, fromMac: Bool, accuracy: Double? = nil) {
        area = place.shared(keeping: area)
        home = isPrecise ? place : place.stored
        self.accuracy = isPrecise ? accuracy : nil
        self.fromMac = fromMac
        wantsFix = false
        isPaused = false
    }

    /// A spot picked on the map. Following would soon replace it, so that stops, and so does using the Mac's precise spot.
    public mutating func choose(_ place: Coordinate) {
        isPrecise = false
        move(to: place, fromMac: false)
        follows = false
    }

    /// macOS says where the Mac is. False if nobody is waiting to know.
    public mutating func found(_ place: Coordinate, accuracy: Double? = nil) -> Bool {
        guard wantsFix else { return false }
        move(to: place, fromMac: true, accuracy: accuracy)
        return true
    }

    public mutating func ask() { wantsFix = true }
    public mutating func follow(_ on: Bool) { follows = on }

    /// Turning it on needs a new answer from macOS. Turning it off forgets the exact spot at once,
    /// and a precise answer still on its way, unless there's no home without it.
    public mutating func setPrecise(_ on: Bool) {
        isPrecise = on
        guard !on else { return }
        home = home?.stored
        accuracy = nil
        if home != nil { wantsFix = false }
    }

    /// The Mac woke or the app opened. True if it's time to look again.
    public mutating func lookAgain() -> Bool {
        guard follows, !isPaused else { return false }
        wantsFix = true
        return true
    }

    /// True if macOS should be asked for the location now.
    public mutating func permission(_ now: Permission) -> Bool {
        switch now {
        case .undecided: return false
        case .denied:
            if home != nil, fromMac { isPaused = true }
            return false
        case .allowed:
            isPaused = false
            return wantsFix
        }
    }

    /// Carry on with the saved spot, though location is turned off.
    public mutating func keepSpot() {
        setPrecise(false)
        fromMac = false
        follows = false
        wantsFix = false
        isPaused = false
    }

    public mutating func clear() { self = PlaceState() }
}
