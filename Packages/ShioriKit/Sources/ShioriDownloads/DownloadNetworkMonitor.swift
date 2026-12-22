import Foundation
import Network

/// Snapshot of connectivity and cellular/expensive status used to gate downloads.
public struct DownloadNetworkStatus: Sendable, Equatable {
    public let isConnected: Bool
    public let isExpensive: Bool

    public init(isConnected: Bool, isExpensive: Bool) {
        self.isConnected = isConnected
        self.isExpensive = isExpensive
    }

    public static let wifi = DownloadNetworkStatus(isConnected: true, isExpensive: false)
    public static let cellular = DownloadNetworkStatus(isConnected: true, isExpensive: true)
    public static let offline = DownloadNetworkStatus(isConnected: false, isExpensive: false)
}

/// Protocol abstracting network reachability observation for download gating and deterministic tests.
public protocol DownloadNetworkMonitoring: Sendable {
    func currentStatus() async -> DownloadNetworkStatus
    func statusUpdates() -> AsyncStream<DownloadNetworkStatus>
    func stop() async
}

/// Live `NWPathMonitor`-backed network monitor.
public actor SystemDownloadNetworkMonitor: DownloadNetworkMonitoring {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.mproyyan.Shiori.downloadNetworkMonitor")
    private var latest: DownloadNetworkStatus = .wifi
    private var continuations: [UUID: AsyncStream<DownloadNetworkStatus>.Continuation] = [:]
    private var isStarted = false

    public init() {}

    public func currentStatus() async -> DownloadNetworkStatus {
        ensureStarted()
        return latest
    }

    nonisolated public func statusUpdates() -> AsyncStream<DownloadNetworkStatus> {
        AsyncStream { continuation in
            let id = UUID()
            Task {
                await self.register(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                Task {
                    await self.unregister(id: id)
                }
            }
        }
    }

    public func stop() async {
        if isStarted {
            monitor.cancel()
            isStarted = false
        }
        for continuation in continuations.values {
            continuation.finish()
        }
        continuations.removeAll()
    }

    private func ensureStarted() {
        guard !isStarted else { return }
        isStarted = true
        monitor.pathUpdateHandler = { [weak self] path in
            let status = DownloadNetworkStatus(
                isConnected: path.status == .satisfied,
                isExpensive: path.isExpensive
            )
            Task {
                await self?.publish(status)
            }
        }
        monitor.start(queue: queue)
    }

    private func register(id: UUID, continuation: AsyncStream<DownloadNetworkStatus>.Continuation) {
        ensureStarted()
        continuations[id] = continuation
        continuation.yield(latest)
    }

    private func unregister(id: UUID) {
        continuations.removeValue(forKey: id)
    }

    private func publish(_ status: DownloadNetworkStatus) {
        guard status != latest else { return }
        latest = status
        for continuation in continuations.values {
            continuation.yield(status)
        }
    }
}

/// Controllable in-memory network monitor for tests and UI test launches.
public actor StaticDownloadNetworkMonitor: DownloadNetworkMonitoring {
    private var status: DownloadNetworkStatus
    private var continuations: [UUID: AsyncStream<DownloadNetworkStatus>.Continuation] = [:]

    public init(initialStatus: DownloadNetworkStatus = .wifi) {
        self.status = initialStatus
    }

    public func currentStatus() async -> DownloadNetworkStatus {
        status
    }

    public func setStatus(_ newStatus: DownloadNetworkStatus) {
        status = newStatus
        for continuation in continuations.values {
            continuation.yield(newStatus)
        }
    }

    nonisolated public func statusUpdates() -> AsyncStream<DownloadNetworkStatus> {
        AsyncStream { continuation in
            let id = UUID()
            Task {
                await self.register(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                Task {
                    await self.unregister(id: id)
                }
            }
        }
    }

    public func stop() async {
        for continuation in continuations.values {
            continuation.finish()
        }
        continuations.removeAll()
    }

    private func register(id: UUID, continuation: AsyncStream<DownloadNetworkStatus>.Continuation) {
        continuations[id] = continuation
        continuation.yield(status)
    }

    private func unregister(id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
