import Foundation

/// A rest from checking for planes, for an hour or until resumed.
public struct UpdatePause: Equatable, Sendable {
    public static let hour: TimeInterval = 3600
    /// Nil when not paused. `.distantFuture` waits to be resumed.
    public private(set) var until: Date?

    public init() {}

    /// What was saved before quitting. A pause that has run out is forgotten.
    public init(saved: Date?, now: Date) {
        until = saved
        _ = expire(at: now)
    }

    public var isOn: Bool { until != nil }
    public var endsByItself: Bool { until.map { $0 != .distantFuture } ?? false }

    public mutating func forAnHour(from now: Date) { until = now.addingTimeInterval(Self.hour) }
    public mutating func untilResumed() { until = .distantFuture }
    public mutating func resume() { until = nil }

    /// True if a timed pause has just ended.
    public mutating func expire(at now: Date) -> Bool {
        guard endsByItself, let until else { return false }
        // More than an hour left means the clock was set back.
        guard now >= until || until.timeIntervalSince(now) > Self.hour else { return false }
        self.until = nil
        return true
    }
}
