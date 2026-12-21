import Foundation

/// Disk-backed LRU cache for raw reader page bytes (`Caches/ReaderPages/`), excluded from backups.
public actor DiskLRUCache {
    public let directoryURL: URL
    public let maxBytes: Int64

    public init(directoryURL: URL? = nil, maxBytes: Int64 = 500 * 1024 * 1024) {
        self.directoryURL = directoryURL ?? URL.cachesDirectory
            .appending(path: "ReaderPages", directoryHint: .isDirectory)
        self.maxBytes = maxBytes
        Self.prepareDirectory(at: self.directoryURL)
    }

    public func read(key: PageCacheKey) -> Data? {
        let fileURL = directoryURL.appending(path: key.storageFilename)
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return nil
        }
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: fileURL.path(percentEncoded: false))
        return try? Data(contentsOf: fileURL, options: .mappedIfSafe)
    }

    public func write(_ data: Data, for key: PageCacheKey) {
        let fileURL = directoryURL.appending(path: key.storageFilename)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: fileURL.path(percentEncoded: false))
        pruneIfNeeded()
    }

    public func totalSizeBytes() -> Int64 {
        entriesByAge().reduce(0) { $0 + $1.size }
    }

    public func clear() {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for url in contents {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public func pruneIfNeeded() {
        let entries = entriesByAge()
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > maxBytes else { return }

        // Oldest modificationDate first (LRU).
        for entry in entries {
            guard total > maxBytes else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    private struct FileEntry {
        let url: URL
        let size: Int64
        let modified: Date
    }

    private func entriesByAge() -> [FileEntry] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.compactMap { url -> FileEntry? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
                return nil
            }
            return FileEntry(
                url: url,
                size: Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast
            )
        }
        .sorted { $0.modified < $1.modified }
    }

    private static func prepareDirectory(at url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }
}
