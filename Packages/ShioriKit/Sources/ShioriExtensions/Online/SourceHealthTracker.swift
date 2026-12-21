import Foundation
import ShioriCore

/// Passive rolling-window health tracker computing availability status from real source requests.
public actor SourceHealthTracker {
    private enum Outcome: Sendable {
        case success
        case challengeRequired
        case transientFailure
        case unreachableFailure
    }

    private let windowSize: Int
    private var history: [String: [Outcome]] = [:]

    public init(windowSize: Int = 10) {
        self.windowSize = max(3, windowSize)
    }

    public func recordSuccess(sourceID: String) {
        append(.success, for: sourceID)
    }

    public func recordFailure(sourceID: String, error: SourceError) {
        switch error {
        case .challengeRequired:
            append(.challengeRequired, for: sourceID)
        case .offline, .timeout:
            append(.unreachableFailure, for: sourceID)
        case .httpStatus(let code, _) where code >= 500:
            append(.unreachableFailure, for: sourceID)
        default:
            append(.transientFailure, for: sourceID)
        }
    }

    public func status(for sourceID: String) -> SourceHealthStatus {
        guard let events = history[sourceID], !events.isEmpty else {
            return .unknown
        }
        return Self.computeStatus(from: events)
    }

    public func allStatuses() -> [String: SourceHealthStatus] {
        var result: [String: SourceHealthStatus] = [:]
        for (sourceID, events) in history {
            result[sourceID] = Self.computeStatus(from: events)
        }
        return result
    }

    public func reset(sourceID: String) {
        history.removeValue(forKey: sourceID)
    }

    private func append(_ outcome: Outcome, for sourceID: String) {
        var list = history[sourceID] ?? []
        list.append(outcome)
        if list.count > windowSize {
            list.removeFirst(list.count - windowSize)
        }
        history[sourceID] = list
    }

    private static func computeStatus(from events: [Outcome]) -> SourceHealthStatus {
        guard let latest = events.last else { return .unknown }
        if latest == .challengeRequired {
            return .challengeRequired
        }

        if events.count >= 3 && events.suffix(3).allSatisfy({ $0 != .success }) {
            return .unreachable
        }

        let successCount = events.filter { $0 == .success }.count
        let rate = Double(successCount) / Double(events.count)
        if latest == .success && rate >= 0.8 {
            return .healthy
        }
        return .degraded
    }
}
