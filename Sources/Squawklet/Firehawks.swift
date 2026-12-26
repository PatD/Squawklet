import CoreText
import SquawkletCore
import SwiftUI

// What Screaming Firehawks mode changes outside the radar. With it off, everything here gives the usual look.

/// The app's typeface: the system's, or Saira in Screaming Firehawks mode.
func face(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
    guard Phosphor.palette.firehawks, Saira.ready else { return .system(size: size, weight: weight, design: design) }
    // It draws a little smaller than the system's typeface at the same size.
    return .custom("SairaSemiCondensed-" + (weight == .bold ? "Bold" : weight == .semibold ? "SemiBold" : "Medium"), fixedSize: size * 1.08)
}

/// The space between two lines of text. Saira's lines are taller, so they sit closer.
func snug(_ space: CGFloat) -> CGFloat { pt(Phosphor.palette.firehawks ? space - 5 : space) }

private enum Saira {
    /// Loads the files that come with the app, the first time they're needed.
    static let ready: Bool = {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Fonts")
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Fonts")
        for folder in [bundled, local].compactMap({ $0 }) {
            let files = ["Medium", "SemiBold", "Bold"].map { folder.appendingPathComponent("SairaSemiCondensed-\($0).ttf") }
            guard files.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { continue }
            return files.allSatisfy { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) }
        }
        return false
    }()
}

extension Phosphor {
    private static var square: Bool { palette.firehawks }
    static func box(_ radius: CGFloat) -> AnyShape { square ? AnyShape(Rectangle()) : AnyShape(RoundedRectangle(cornerRadius: pt(radius))) }
    static var pill: AnyShape { square ? AnyShape(Rectangle()) : AnyShape(Capsule()) }
    static var round: AnyShape { square ? AnyShape(Rectangle()) : AnyShape(Circle()) }
}

/// What the panel and the radar window are drawn on: the screen colour, or dark glass that lets a little of the desktop through.
struct Backdrop: View {
    /// For pictures, which can't show what's behind a window.
    var solid = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if Phosphor.palette.firehawks, !solid, !reduceTransparency, !Phosphor.palette.strong {
            Glass().overlay(Phosphor.screen.opacity(Palette.glass)).ignoresSafeArea()
        } else {
            Phosphor.screen
        }
    }

    private struct Glass: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.blendingMode = .behindWindow
            // The panel would otherwise turn flat grey whenever another app is in front.
            view.state = .active
            view.appearance = NSAppearance(named: .darkAqua)
            return view
        }
        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

/// The box around the chosen plane's details.
struct ChosenFrame: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if Phosphor.palette.firehawks {
            content.padding(pt(10))
                .background(Phosphor.screen.opacity(0.45))
                .overlay(Rectangle().strokeBorder(Phosphor.pick, lineWidth: 1.5))
        } else {
            content
        }
    }
}

/// The line over each reading.
struct ReadingRule: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if Phosphor.palette.firehawks {
            content.padding(.top, pt(6)).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Phosphor.green.frame(height: 2) }
        } else {
            content
        }
    }
}

/// How far along its route a plane is, in blocks.
struct ProgressBlocks: View {
    var done: Double
    private static let count = 16

    var body: some View {
        HStack(spacing: pt(3)) {
            ForEach(0..<Self.count, id: \.self) { i in
                (Double(i) + 0.5) / Double(Self.count) < done ? Phosphor.pick : Phosphor.soft.opacity(0.25)
            }
        }
        .frame(height: pt(8))
    }
}
