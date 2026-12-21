import Foundation

/// Per-source polite spacing rate limiter honoring HTTP `429 Retry-After` pauses.
public actor PerSourceRateLimiter {
    public let minIntervalSeconds: TimeInterval
    private var nextAllowedAt: [String: Date] = [:]

    public init(minIntervalSeconds: TimeInterval = 0.25) {
        self.minIntervalSeconds = max(0, minIntervalSeconds)
    }

    public func acquire(for sourceID: String) async throws {
        let now = Date()
        let allowed = nextAllowedAt[sourceID] ?? .distantPast
        let waitDuration = allowed.timeIntervalSince(now)
        let baseStart = waitDuration > 0 ? allowed : now
        nextAllowedAt[sourceID] = baseStart.addingTimeInterval(minIntervalSeconds)

        if waitDuration > 0 {
            try await Task.sleep(for: .seconds(waitDuration))
        }
    }

    public func recordRetryAfter(for sourceID: String, seconds: TimeInterval) {
        let clamped = max(0, min(seconds, 60))
        let target = Date().addingTimeInterval(clamped)
        if let existing = nextAllowedAt[sourceID], existing > target {
            return
        }
        nextAllowedAt[sourceID] = target
    }

    public func reset(for sourceID: String) {
        nextAllowedAt.removeValue(forKey: sourceID)
    }
}
