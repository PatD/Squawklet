import Foundation

public struct RGB: Equatable, Sendable {
    public var red, green, blue: Double
    public init(_ red: Double, _ green: Double, _ blue: Double) { self.red = red; self.green = green; self.blue = blue }

    /// This colour drawn over another at the given strength.
    public func over(_ under: RGB, _ opacity: Double) -> RGB {
        func mix(_ a: Double, _ b: Double) -> Double { a * opacity + b * (1 - opacity) }
        return RGB(mix(red, under.red), mix(green, under.green), mix(blue, under.blue))
    }

    private var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// 1 for the same colour, up to 21 for black on white. Apple asks for 4.5 for text, or 3 if it's bold.
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

public enum ColorTheme: String, CaseIterable, Identifiable, Sendable {
    case green, amber, blue, white
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

/// The scope's colours and how strongly its fainter parts are drawn.
public struct Palette: Equatable, Sendable {
    public var theme: ColorTheme
    /// Increase Contrast is on in System Settings.
    public var strong: Bool
    /// Screaming Firehawks mode, which has colours of its own whatever the theme.
    public var firehawks: Bool
    public init(_ theme: ColorTheme, strong: Bool = false, firehawks: Bool = false) { self.theme = theme; self.strong = strong; self.firehawks = firehawks }

    private func pick(_ green: RGB, _ amber: RGB, _ blue: RGB, _ white: RGB) -> RGB {
        switch theme {
        case .green: return green
        case .amber: return amber
        case .blue: return blue
        case .white: return white
        }
    }

    public var bright: RGB { firehawks ? RGB(0.98, 0.945, 0.92) : pick(RGB(0.84, 1.0, 0.89), RGB(1.0, 0.94, 0.80), RGB(0.86, 0.95, 1.0), RGB(0.97, 0.97, 0.97)) }
    /// The theme's main colour, whatever it is.
    public var main: RGB { firehawks ? RGB(1.0, 0.26, 0.345) : pick(RGB(0.30, 1.0, 0.53), RGB(1.0, 0.72, 0.20), RGB(0.35, 0.78, 1.0), RGB(0.88, 0.90, 0.92)) }
    public var soft: RGB {
        let usual = firehawks ? RGB(0.94, 0.77, 0.76) : pick(RGB(0.52, 0.79, 0.61), RGB(0.82, 0.68, 0.45), RGB(0.55, 0.72, 0.85), RGB(0.66, 0.68, 0.70))
        return strong ? bright.over(usual, 0.6) : usual
    }
    public var screen: RGB { firehawks ? RGB(0.050, 0.012, 0.027) : pick(RGB(0.016, 0.055, 0.035), RGB(0.065, 0.042, 0.010), RGB(0.012, 0.038, 0.072), RGB(0.050, 0.052, 0.058)) }

    /// Planes, and the one that's chosen, which has to stand apart from the rest.
    public var plane: RGB { firehawks ? RGB(1.0, 0.64, 0.627) : main }
    public var chosen: RGB { firehawks ? RGB(0.75, 0.90, 1.0) : theme == .amber ? RGB(0.55, 0.90, 1.0) : RGB(1.0, 0.78, 0.33) }
    /// Emergencies. Red is the everyday colour in Screaming Firehawks mode, so there they're amber.
    public var trouble: RGB { firehawks ? RGB(1.0, 0.71, 0.11) : RGB(1.0, 0.36, 0.32) }
    /// How much of the screen colour covers what's behind the panel when it's see-through.
    public static let glass = 0.76

    public var line: Double { strong ? (firehawks ? 0.85 : 0.6) : 0.22 }
    public var town: Double { strong ? 1 : 0.8 }
    public var road: Double { strong ? (firehawks ? 0.95 : 0.6) : 0.42 }
    public var runway: Double { strong ? 0.9 : 0.6 }
    /// Planes beyond the overhead distance.
    public var distant: Double { strong ? 0.9 : 0.65 }
    /// How far a plane fades between sweeps.
    public var faded: Double { strong ? 0.85 : 0.62 }
    public var sweep: Double { strong ? 0.2 : 0.42 }
    /// The middle of the dial, the lightest background the radar's text sits on.
    public var dial: RGB { main.over(screen, glow) }
    public var glow: Double { firehawks ? (strong ? 0.12 : 0.36) : 0.13 }
}
