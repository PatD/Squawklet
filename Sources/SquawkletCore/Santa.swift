import Foundation

/// A visitor who shows up on the radar on December 24, and on no other day.
/// He isn't real flight data, so he is never counted or logged.
public enum Santa {
    /// Seconds for one trip across the scope.
    public static let crossing: TimeInterval = 40

    public static func isAbout(on date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.dateComponents([.month, .day], from: date)
        return day.month == 12 && day.day == 24
    }

    /// Where he is on the scope: x runs west to east and y north to south, with the rim at distance 1.
    /// He flies west to east in a gentle arc north of you.
    public static func position(at date: Date, calendar: Calendar = .current) -> (x: Double, y: Double)? {
        guard isAbout(on: date, calendar: calendar) else { return nil }
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: crossing) / crossing
        return (x: -1.3 + 2.6 * t, y: -0.35 - 0.25 * sin(t * .pi))
    }
}
