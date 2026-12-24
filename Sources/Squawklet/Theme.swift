import SwiftUI

enum ColorTheme: String, CaseIterable, Identifiable {
    case green, amber, blue, white
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// The scope's colours, in whichever theme is chosen. `green` is the theme's main colour.
enum Phosphor {
    static var theme = ColorTheme.green

    private static func color(_ green: (Double, Double, Double), _ amber: (Double, Double, Double),
                              _ blue: (Double, Double, Double), _ white: (Double, Double, Double)) -> Color {
        let c: (Double, Double, Double)
        switch theme {
        case .green: c = green
        case .amber: c = amber
        case .blue: c = blue
        case .white: c = white
        }
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    static var bright: Color { color((0.84, 1.0, 0.89), (1.0, 0.94, 0.80), (0.86, 0.95, 1.0), (0.97, 0.97, 0.97)) }
    static var green: Color { color((0.30, 1.0, 0.53), (1.0, 0.72, 0.20), (0.35, 0.78, 1.0), (0.88, 0.90, 0.92)) }
    static var soft: Color { color((0.52, 0.79, 0.61), (0.82, 0.68, 0.45), (0.55, 0.72, 0.85), (0.66, 0.68, 0.70)) }
    static var line: Color { green.opacity(0.22) }
    static var tile: Color { green.opacity(0.13) }
    static var screen: Color { color((0.016, 0.055, 0.035), (0.065, 0.042, 0.010), (0.012, 0.038, 0.072), (0.050, 0.052, 0.058)) }
    /// The chosen plane, which has to stand apart from the theme colour.
    static var pick: Color { theme == .amber ? Color(red: 0.55, green: 0.90, blue: 1.0) : Color(red: 1.0, green: 0.78, blue: 0.33) }
    static let red = Color(red: 1.0, green: 0.36, blue: 0.32)
}
