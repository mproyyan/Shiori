import Foundation

/// Lifecycle state for a chapter in the download queue.
public enum DownloadState: Int, Sendable, Codable, Hashable, CaseIterable {
    case queued = 0
    case fetchingPages = 1
    case downloading = 2
    case paused = 3
    case failed = 4
    case completed = 5
}
