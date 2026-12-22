import CryptoKit
import Foundation
import ImageIO
import UIKit

/// Two-tier cover thumbnail cache backed by `NSCache` and `Caches/Covers/` with off-main downsampling and 100 MB LRU cap.
actor CoverCache {
    static let shared = CoverCache()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 30 * 1024 * 1024
        return cache
    }()

    private let diskDirectory: URL
    private let session: URLSession
    private let maxPixelSize: Int
    private let maxDiskBytes: Int64

    init(
        diskDirectory: URL? = nil,
        session: URLSession = .shared,
        maxPixelSize: Int = 480,
        maxDiskBytes: Int64 = 100 * 1024 * 1024
    ) {
        self.diskDirectory = diskDirectory ?? URL.cachesDirectory
            .appending(path: "Covers", directoryHint: .isDirectory)
        self.session = session
        self.maxPixelSize = maxPixelSize
        self.maxDiskBytes = maxDiskBytes
        Self.prepareDirectory(at: self.diskDirectory)
    }

    func image(for urlString: String, headers: [String: String]? = nil) async -> UIImage? {
        let key = NSString(string: urlString)
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }

        guard let url = URL(string: urlString) else { return nil }

        let rawData: Data?
        if url.isFileURL {
            rawData = try? Data(contentsOf: url, options: .mappedIfSafe)
        } else {
            let diskURL = diskFileURL(for: urlString)
            if let existing = try? Data(contentsOf: diskURL, options: .mappedIfSafe) {
                try? FileManager.default.setAttributes(
                    [.modificationDate: Date.now],
                    ofItemAtPath: diskURL.path(percentEncoded: false)
                )
                rawData = existing
            } else {
                var request = URLRequest(url: url)
                if let headers {
                    for (headerKey, value) in headers {
                        request.setValue(value, forHTTPHeaderField: headerKey)
                    }
                }
                if let (fetched, response) = try? await session.data(for: request),
                   let http = response as? HTTPURLResponse,
                   (200...299).contains(http.statusCode) {
                    Self.prepareDirectory(at: diskDirectory)
                    try? fetched.write(to: diskURL, options: .atomic)
                    try? FileManager.default.setAttributes(
                        [.modificationDate: Date.now],
                        ofItemAtPath: diskURL.path(percentEncoded: false)
                    )
                    pruneDiskCacheIfNeeded()
                    rawData = fetched
                } else {
                    rawData = nil
                }
            }
        }

        guard let data = rawData,
              let decoded = Self.downsample(data: data, maxPixelSize: maxPixelSize) else {
            return nil
        }

        let cost = decoded.cgImage.map { $0.bytesPerRow * $0.height } ?? data.count
        memoryCache.setObject(decoded, forKey: key, cost: cost)
        return decoded
    }

    func clearMemory() {
        memoryCache.removeAllObjects()
    }

    func clearAll() {
        memoryCache.removeAllObjects()
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: diskDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for url in urls {
            try? fm.removeItem(at: url)
        }
    }

    func totalDiskSizeBytes() -> Int64 {
        diskEntriesByAge().reduce(0) { $0 + $1.size }
    }

    private func pruneDiskCacheIfNeeded() {
        let entries = diskEntriesByAge()
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > maxDiskBytes else { return }

        for entry in entries {
            guard total > maxDiskBytes else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    private struct DiskEntry {
        let url: URL
        let size: Int64
        let modified: Date
    }

    private func diskEntriesByAge() -> [DiskEntry] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: diskDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.compactMap { url -> DiskEntry? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
                return nil
            }
            return DiskEntry(
                url: url,
                size: Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast
            )
        }
        .sorted { $0.modified < $1.modified }
    }

    private func diskFileURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return diskDirectory.appending(path: hex)
    }

    private static func prepareDirectory(at url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    private static func downsample(data: Data, maxPixelSize: Int) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
