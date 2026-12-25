import Foundation

/// The keys that open the radar window from any app.
public struct Shortcut: Equatable, Sendable, Codable {
    public struct Modifiers: OptionSet, Sendable, Codable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8)
    }

    /// The key's position on the keyboard, which is what macOS registers.
    public var keyCode: Int
    /// What's printed on it, for showing.
    public var key: String
    public var modifiers: Modifiers

    public static let standard = Shortcut(keyCode: 1, key: "S", modifiers: [.control, .option])

    public init(keyCode: Int, key: String, modifiers: Modifiers) {
        self.keyCode = keyCode; self.key = key; self.modifiers = modifiers
    }

    /// Nil if the keys would get in the way of ordinary typing and shortcuts: it takes two
    /// modifiers, one of them Control or Command.
    public init?(pressed keyCode: Int, characters: String?, modifiers: Modifiers) {
        guard modifiers.rawValue.nonzeroBitCount >= 2, !modifiers.isDisjoint(with: [.control, .command]) else { return nil }
        let typed = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).uppercased()
        // Arrow and function keys report characters from a private range that can't be shown.
        let printable = typed.unicodeScalars.allSatisfy { !(0xE000...0xF8FF).contains($0.value) }
        guard let key = Self.named[keyCode] ?? (typed.isEmpty || !printable ? nil : typed) else { return nil }
        self.init(keyCode: keyCode, key: key, modifiers: modifiers)
    }

    /// Control-Option is what VoiceOver listens for, so these keys would take one of its commands.
    public var clashesWithVoiceOver: Bool { modifiers.isSuperset(of: [.control, .option]) }

    public var symbols: String { names.map(\.symbol).joined() + key }
    /// For VoiceOver, which doesn't read the symbols well.
    public var words: String { (names.map(\.word) + [key]).joined(separator: " ") }

    private var names: [(symbol: String, word: String)] {
        let all: [(Modifiers, String, String)] = [(.control, "⌃", "Control"), (.option, "⌥", "Option"), (.shift, "⇧", "Shift"), (.command, "⌘", "Command")]
        return all.filter { modifiers.contains($0.0) }.map { ($0.1, $0.2) }
    }

    private static let named: [Int: String] = [
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        123: "Left Arrow", 124: "Right Arrow", 125: "Down Arrow", 126: "Up Arrow",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}
