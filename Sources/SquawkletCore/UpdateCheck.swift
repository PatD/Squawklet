import Foundation

/// What GitHub's "latest release" answer means for the version that's running.
public enum UpdateCheck: Equatable, Sendable {
    case upToDate, newer(String), noneReleased, failed

    public static let ask = URL(string: "https://api.github.com/repos/PatD/Squawklet/releases/latest")!
    /// Where to download from. Never an address taken from the reply.
    public static let page = URL(string: "https://github.com/PatD/Squawklet/releases/latest")!

    /// `status` is nil when nothing answered.
    public static func read(status: Int?, body: Data?, current: String) -> UpdateCheck {
        if status == 404 { return .noneReleased }
        struct Release: Decodable { var tag_name: String }
        guard status == 200, let body, body.count < 1_000_000,
              let release = try? JSONDecoder().decode(Release.self, from: body),
              let latest = numbers(release.tag_name), let mine = numbers(current) else { return .failed }
        guard mine.lexicographicallyPrecedes(latest) else { return .upToDate }
        let tag = release.tag_name
        return .newer(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag)
    }

    /// "v1.2" is [1, 2, 0, 0]. Nil for anything that isn't a plain version number.
    static func numbers(_ version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? version.dropFirst() : version[...]
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil
        }
        guard (1...4).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 } + Array(repeating: 0, count: 4 - parts.count)
    }
}
