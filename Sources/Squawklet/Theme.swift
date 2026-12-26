import SquawkletCore
import SwiftUI

/// How big the app's own text is. macOS has no such setting for apps to follow, so this is the app's.
enum TextSize: Double, CaseIterable, Identifiable {
    case standard = 1, large = 1.25, larger = 1.5, largest = 2
    var id: Double { rawValue }
    var title: String {
        switch self {
        case .standard: return "Standard"
        case .large: return "Large"
        case .larger: return "Larger"
        case .largest: return "Largest"
        }
    }
    static var now = TextSize.standard
}

/// A length or font size that grows with the chosen text size.
func pt(_ size: CGFloat) -> CGFloat { size * CGFloat(TextSize.now.rawValue) }

/// The scope's colours, in whichever theme is chosen. `green` is the theme's main colour.
enum Phosphor {
    static var palette = Palette(.green)

    private static func color(_ c: RGB) -> Color { Color(red: c.red, green: c.green, blue: c.blue) }

    static var bright: Color { color(palette.bright) }
    static var green: Color { color(palette.main) }
    static var soft: Color { color(palette.soft) }
    static var line: Color { green.opacity(palette.line) }
    static var tile: Color { green.opacity(palette.firehawks ? 0.22 : 0.13) }
    /// Buttons that open something, such as Today.
    static var action: Color { palette.firehawks ? green.opacity(0.5) : tile }
    static var plane: Color { color(palette.plane) }
    static var screen: Color { color(palette.screen) }
    /// The chosen plane, which has to stand apart from the theme colour.
    static var pick: Color { color(palette.chosen) }
    static var red: Color { color(palette.trouble) }
}

/// As tall as its contents up to a limit, then it scrolls. At larger text sizes the panel could otherwise run off the screen.
struct Capped<Content: View>: View {
    var limit: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        Cap(limit: limit) { ScrollView { content } }
    }

    private struct Cap: Layout {
        var limit: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            // Offered any height, a scroll view asks for all of its contents'.
            let whole = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            return CGSize(width: whole.width, height: min(whole.height, limit))
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}
