import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches planes over HTTP and sorts every way that can go wrong into a `FetchFailure`.
public struct HTTPFetcher: Sendable {
    static let maxBytes = 8_000_000
    private let session: URLSession

    /// `timeout` is the longest a silent server is waited for, `limit` the longest a whole reply may take.
    public init(timeout: TimeInterval = 10, limit: TimeInterval = 15) {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = timeout
        // Without this, a server that trickles bytes can hold a request open for days.
        settings.timeoutIntervalForResource = limit
        settings.httpAdditionalHeaders = ["User-Agent": "Squawklet/1.0 (macOS menu bar app)"]
        session = URLSession(configuration: settings)
    }

    public func load(_ urls: [URL]) async -> Result<FeedAnswer, FetchFailure> {
        var last = FetchFailure.unreachable
        for url in urls {
            switch await load(url) {
            case .success(let answer): return .success(answer)
            case .failure(let failure): last = failure
            }
        }
        return .failure(last)
    }

    /// A small text reply, for the space stations' orbit data.
    public func text(_ url: URL) async -> String? {
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200,
              data.count < 100_000 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func load(_ url: URL) async -> Result<FeedAnswer, FetchFailure> {
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse else { return .failure(.badData) }
            guard http.statusCode == 200 else {
                let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
                return .failure(.http(http.statusCode, retryAfter: retry))
            }
            guard data.count <= Self.maxBytes, let planes = try? FeedParser.parse(data, receivedAt: Date()) else { return .failure(.badData) }
            return .success(FeedAnswer(url: url, planes: planes))
        } catch {
            return .failure(Self.failure(error))
        }
    }

    static func failure(_ error: Error) -> FetchFailure {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: return .offline
        case .timedOut: return .timedOut
        default: return .unreachable
        }
    }
}
