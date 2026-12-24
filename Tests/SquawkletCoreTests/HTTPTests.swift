import XCTest
@testable import SquawkletCore
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// A real server on this machine that misbehaves on request.
final class FakeServer: @unchecked Sendable {
    enum Reply { case send(String), hang, close }
    private let listener: Int32
    let url: URL

    init(_ reply: Reply) {
        #if canImport(Glibc)
        let stream = Int32(SOCK_STREAM.rawValue)
        #else
        let stream = SOCK_STREAM
        #endif
        let fd = socket(AF_INET, stream, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = bind(fd, $0, length); _ = listen(fd, 4); _ = getsockname(fd, $0, &length)
            }
        }
        listener = fd
        url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/data/aircraft.json")!
        Thread.detachNewThread {
            var held: [Int32] = []
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { break }
                var buffer = [UInt8](repeating: 0, count: 4096)
                _ = recv(client, &buffer, buffer.count, 0)
                switch reply {
                case .send(let text):
                    _ = text.withCString { send(client, $0, strlen($0), 0) }
                    _ = close(client)
                case .close: _ = close(client)
                case .hang: held.append(client)
                }
            }
            held.forEach { _ = close($0) }
        }
    }

    deinit { _ = shutdown(listener, Int32(SHUT_RDWR)); _ = close(listener) }

    static func response(_ status: String, _ body: String, headers: String = "") -> Reply {
        .send("HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\(headers)\r\n\(body)")
    }
}

final class HTTPTests: XCTestCase {
    let fetcher = HTTPFetcher(timeout: 1, limit: 2)

    func failure(_ urls: [URL]) async -> FetchFailure? {
        if case .failure(let f) = await fetcher.load(urls) { return f }
        return nil
    }

    func testGoodReply() async throws {
        let server = FakeServer(FakeServer.response("200 OK", #"{"aircraft":[{"hex":"abc","lat":1,"lon":2}]}"#))
        let answer = try await fetcher.load([server.url]).get()
        XCTAssertEqual(answer.planes.map(\.hex), ["abc"])
    }

    func testServerErrors() async {
        let broken = FakeServer(FakeServer.response("503 Service Unavailable", "down"))
        let a = await failure([broken.url])
        XCTAssertEqual(a, .http(503, retryAfter: nil))
        let limited = FakeServer(FakeServer.response("429 Too Many Requests", "", headers: "Retry-After: 45\r\n"))
        let b = await failure([limited.url])
        XCTAssertEqual(b, .http(429, retryAfter: 45))
    }

    func testCaptivePortalPageIsBadData() async {
        let portal = FakeServer(FakeServer.response("200 OK", "<html>Accept our terms</html>"))
        let f = await failure([portal.url])
        XCTAssertEqual(f, .badData)
    }

    func testSilentServerTimesOut() async {
        let server = FakeServer(.hang)
        let began = Date()
        let f = await failure([server.url])
        XCTAssertEqual(f, .timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(began), 8)
    }

    func testDroppedAndRefusedConnections() async {
        let dropper = FakeServer(.close)
        let a = await failure([dropper.url])
        XCTAssertNotNil(a)
        let b = await failure([URL(string: "http://127.0.0.1:1/")!])
        XCTAssertEqual(b, .unreachable)
        let c = await failure([URL(string: "http://no-such-host.invalid/")!])
        XCTAssertNotNil(c)
    }

    func testFallsThroughToTheAddressThatWorks() async throws {
        let good = FakeServer(FakeServer.response("200 OK", #"{"ac":[]}"#))
        let answer = try await fetcher.load([URL(string: "http://127.0.0.1:1/")!, good.url]).get()
        XCTAssertEqual(answer.url, good.url)
    }
}
