import Foundation

/// Abstraction returning available disk capacity in bytes for a target directory.
public protocol StorageCapacityProvider: Sendable {
    func availableCapacityBytes(at url: URL) -> Int64?
}

/// Live filesystem implementation querying `volumeAvailableCapacityForImportantUsageKey`.
public struct SystemStorageCapacityProvider: StorageCapacityProvider, Sendable {
    public init() {}

    public func availableCapacityBytes(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        if let standard = values?.volumeAvailableCapacity {
            return Int64(standard)
        }
        return nil
    }
}

/// Checks free disk space against the user's configured safety reserve before writing downloads.
public struct StorageGuard: Sendable {
    private let capacityProvider: any StorageCapacityProvider

    public init(capacityProvider: any StorageCapacityProvider = SystemStorageCapacityProvider()) {
        self.capacityProvider = capacityProvider
    }

    public func availableBytes(at directory: URL) -> Int64? {
        capacityProvider.availableCapacityBytes(at: directory)
    }

    public func checkCapacity(at directory: URL, minimumReserveBytes: Int64) throws {
        guard minimumReserveBytes > 0,
              let available = capacityProvider.availableCapacityBytes(at: directory) else {
            return
        }
        if available < minimumReserveBytes {
            throw DownloadError.insufficientStorage(
                availableBytes: available,
                requiredBytes: minimumReserveBytes
            )
        }
    }
}
