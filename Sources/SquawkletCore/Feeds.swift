import Foundation

/// Why a request for planes came back empty-handed.
public enum FetchFailure: Error, Equatable, Sendable {
    case offline, timedOut, unreachable, badData
    case http(Int, retryAfter: TimeInterval?)
}

public enum Feed: Hashable, Sendable {
    case internet(FlightSource)
    case receiver
}

public struct FeedRequest: Equatable, Sendable {
    public var feed: Feed
    /// Tried in order until one answers.
    public var urls: [URL]
    /// Ties the answer to the question, so late answers to old questions are ignored.
    public var ticket: Int
}

public struct FeedAnswer: Sendable {
    public var url: URL
    public var planes: [Aircraft]
    public init(url: URL, planes: [Aircraft]) { self.url = url; self.planes = planes }
}

public enum Problem: Equatable, Sendable {
    case noNetwork, servicesDown, rateLimited
}

public enum FeedStatus: Equatable, Sendable {
    case connecting
    /// `internet` is nil when only the home receiver is answering.
    case live(internet: FlightSource?, receiver: Bool)
    case down(Problem, lastData: Date?, nextTry: Date?)
}

public enum ReceiverStatus: Equatable, Sendable {
    case off, searching, unreachable
    case connected(Int)
}

/// Decides what to ask for and when, and what to make of the answers. It does no networking
/// of its own, so every way a service can fail is testable.
public struct FeedState: Sendable {
    /// Data older than this no longer counts as live.
    public static let freshFor: TimeInterval = 75
    static let primaryRetryCap: TimeInterval = 120
    static let backupRetryCap: TimeInterval = 300
    static let backupFreshPerDay = 240
    static let longestWait: TimeInterval = 3600
    /// A request that never reports back is given up on after this.
    static let abandonAfter: TimeInterval = 90

    private struct Line: Sendable {
        var notBefore = Date.distantPast
        var failures = 0
        var rateLimited = false
        var lastFailure: FetchFailure?
    }

    private struct Pending: Sendable {
        var ticket: Int
        var since: Date
    }

    public private(set) var place: Coordinate?
    public private(set) var receiverAddress: String?
    public var isOpen = false
    public var isBusy = false

    private var primary = Line(), backup = Line()
    private var backupDay = 0, backupCount = 0
    private var internetPlanes: [Aircraft] = [], receiverPlanes: [Aircraft] = []
    private var internetPending: Pending?, receiverPending: Pending?
    private var internetSuccess: (at: Date, source: FlightSource)?
    private var receiverSuccess: Date?
    private var receiverFailed = false
    private var receiverURL: URL?
    private var lastAsked = Date.distantPast
    private var nextPoll = Date.distantPast, nextReceiverPoll = Date.distantPast
    private var tickets = 0

    public init() {}

    // MARK: Changes from outside

    public mutating func setPlace(_ new: Coordinate, at now: Date) {
        let moved = place.map { Geo.miles($0, new) }
        place = new
        guard moved.map({ $0 > 1 }) ?? true else { return }
        nextPoll = now
        if let moved, moved > 20 {
            internetPlanes = []
            internetSuccess = nil
            internetPending = nil
        }
    }

    /// Drops everything heard, to start afresh after a pause. Waits after failures still count.
    public mutating func forgetPlanes() {
        internetPlanes = []
        receiverPlanes = []
        internetSuccess = nil
        receiverSuccess = nil
        internetPending = nil
        receiverPending = nil
        nextPoll = .distantPast
        nextReceiverPoll = .distantPast
    }

    /// Stops asking about anywhere, and forgets what was heard. An answer still on its way is ignored.
    public mutating func clearPlace() {
        place = nil
        internetPlanes = []
        internetSuccess = nil
        internetPending = nil
    }

    /// Nil turns the receiver off.
    public mutating func setReceiver(_ address: String?, at now: Date) {
        let typed = address?.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = typed?.isEmpty == false ? typed : nil
        guard new != receiverAddress else { return }
        receiverAddress = new
        receiverPlanes = []
        receiverPending = nil
        receiverSuccess = nil
        receiverFailed = false
        receiverURL = nil
        // Wait for a pause in typing before trying the address.
        nextReceiverPoll = now.addingTimeInterval(1)
    }

    /// The network came back, the Mac woke up, or someone pressed Try Now.
    public mutating func retryNow(at now: Date) {
        guard now.timeIntervalSince(lastAsked) >= 3 else { return }
        if !primary.rateLimited { primary = Line() }
        if !backup.rateLimited { backup = Line() }
        nextPoll = now
        nextReceiverPoll = now
    }

    /// Opening the panel asks sooner, without cutting short a wait after a failure.
    public mutating func opened(at now: Date) {
        isOpen = true
        if let success = internetSuccess { nextPoll = min(nextPoll, max(now, success.at.addingTimeInterval(Self.interval(open: true, busy: isBusy)))) }
    }

    public static func interval(open: Bool, busy: Bool) -> TimeInterval { open ? 5 : busy ? 10 : 30 }

    // MARK: Asking

    public mutating func due(at now: Date) -> [FeedRequest] {
        forgetImpossibleWaits(at: now)
        var requests: [FeedRequest] = []
        if let pending = internetPending, now.timeIntervalSince(pending.since) > Self.abandonAfter { internetPending = nil }
        if let pending = receiverPending, now.timeIntervalSince(pending.since) > Self.abandonAfter { receiverPending = nil }

        if let place, internetPending == nil, now >= nextPoll, let source = nextSource(at: now) {
            tickets += 1
            internetPending = Pending(ticket: tickets, since: now)
            lastAsked = now
            if source == .adsblol { countBackup(at: now) }
            requests.append(FeedRequest(feed: .internet(source), urls: [source.url(near: place)], ticket: tickets))
        }
        if let receiverAddress, receiverPending == nil, now >= nextReceiverPoll {
            let urls = receiverURL.map { [$0] } ?? HomeReceiver.candidates(receiverAddress)
            if urls.isEmpty {
                receiverFailed = true
            } else {
                tickets += 1
                receiverPending = Pending(ticket: tickets, since: now)
                requests.append(FeedRequest(feed: .receiver, urls: urls, ticket: tickets))
            }
        }
        return requests
    }

    /// adsb.fi unless it's failing, then adsb.lol.
    private func nextSource(at now: Date) -> FlightSource? {
        if now >= primary.notBefore { return .adsbfi }
        return now >= backup.notBefore ? .adsblol : nil
    }

    /// adsb.lol allows 500 requests a day.
    private mutating func countBackup(at now: Date) {
        let day = Int(now.timeIntervalSince1970 / 86400)
        if day != backupDay { backupDay = day; backupCount = 0 }
        backupCount += 1
    }

    /// A clock that jumps backwards must not leave us waiting for days.
    private mutating func forgetImpossibleWaits(at now: Date) {
        let limit = now.addingTimeInterval(Self.longestWait)
        if primary.notBefore > limit { primary.notBefore = now }
        if backup.notBefore > limit { backup.notBefore = now }
        if nextPoll > limit { nextPoll = now }
        if nextReceiverPoll > limit { nextReceiverPoll = now }
    }

    // MARK: Answers

    public mutating func finish(_ request: FeedRequest, _ result: Result<FeedAnswer, FetchFailure>, at now: Date) {
        switch request.feed {
        case .receiver:
            guard receiverPending?.ticket == request.ticket else { return }
            receiverPending = nil
            switch result {
            case .success(let answer):
                receiverURL = answer.url
                receiverPlanes = answer.planes
                receiverSuccess = now
                receiverFailed = false
                nextReceiverPoll = now.addingTimeInterval(isOpen ? 1 : 5)
            case .failure:
                receiverURL = nil
                receiverPlanes = []
                receiverSuccess = nil
                receiverFailed = true
                nextReceiverPoll = now.addingTimeInterval(30)
            }
        case .internet(let source):
            guard internetPending?.ticket == request.ticket else { return }
            internetPending = nil
            switch result {
            case .success(let answer):
                internetPlanes = answer.planes
                internetSuccess = (now, source)
                if source == .adsbfi {
                    primary = Line()
                    backup = Line()
                } else {
                    backup = Line()
                    backup.notBefore = now.addingTimeInterval(backupCount < Self.backupFreshPerDay ? 20 : 360)
                }
                nextPoll = now.addingTimeInterval(Self.interval(open: isOpen, busy: isBusy))
            case .failure(let failure):
                if source == .adsbfi { record(failure, on: &primary, first: 30, cap: Self.primaryRetryCap, at: now) }
                else { record(failure, on: &backup, first: 20, cap: Self.backupRetryCap, at: now) }
                if source == .adsblol, backupCount >= Self.backupFreshPerDay {
                    backup.notBefore = max(backup.notBefore, now.addingTimeInterval(360))
                }
                // The other source may still answer, so look again on the next tick.
                nextPoll = now
            }
        }
    }

    private func record(_ failure: FetchFailure, on line: inout Line, first: TimeInterval, cap: TimeInterval, at now: Date) {
        line.failures += 1
        line.lastFailure = failure
        line.rateLimited = false
        var wait = min(first * pow(2, Double(min(line.failures, 10) - 1)), cap)
        if case .http(429, let retryAfter) = failure {
            line.rateLimited = true
            wait = min(max(retryAfter ?? 60, wait), Self.longestWait)
        }
        line.notBefore = now.addingTimeInterval(wait)
    }

    // MARK: What we know

    /// Everything heard from either feed. `Sky` drops positions once they're a minute old.
    public var planes: [Aircraft] { FeedParser.merge(internetPlanes, receiverPlanes) }

    public var receiver: ReceiverStatus {
        guard receiverAddress != nil else { return .off }
        if receiverSuccess != nil { return .connected(receiverPlanes.count) }
        return receiverFailed ? .unreachable : .searching
    }

    public var lastData: Date? { [internetSuccess?.at, receiverSuccess].compactMap { $0 }.max() }

    public func status(at now: Date) -> FeedStatus {
        func fresh(_ date: Date?) -> Bool { date.map { now.timeIntervalSince($0) < Self.freshFor } ?? false }
        let internet = fresh(internetSuccess?.at), home = fresh(receiverSuccess)
        if internet || home { return .live(internet: internet ? internetSuccess?.source : nil, receiver: home) }

        let lines = [primary, backup], failed = lines.filter { $0.failures > 0 }
        // Nothing has gone wrong yet, or the backup hasn't had its turn.
        if failed.isEmpty || (lastData == nil && failed.count < lines.count) { return .connecting }
        let problem: Problem
        if failed.contains(where: { $0.rateLimited }) { problem = .rateLimited }
        else if failed.allSatisfy({ $0.lastFailure == .offline }) { problem = .noNetwork }
        else { problem = .servicesDown }
        let nextTry = internetPending == nil ? max(nextPoll, min(primary.notBefore, backup.notBefore)) : nil
        return .down(problem, lastData: lastData, nextTry: nextTry)
    }
}
