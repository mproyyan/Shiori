import CryptoKit
import Foundation
import ImageIO
import UIKit

/// Two-tier cover thumbnail cache backed by `NSCache` and `Caches/Covers/` with off-main downsampling.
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

    init(
        diskDirectory: URL? = nil,
        session: URLSession = .shared,
        maxPixelSize: Int = 480
    ) {
        self.diskDirectory = diskDirectory ?? URL.cachesDirectory
            .appending(path: "Covers", directoryHint: .isDirectory)
        self.session = session
        self.maxPixelSize = maxPixelSize
        try? FileManager.default.createDirectory(at: self.diskDirectory, withIntermediateDirectories: true)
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
                    try? fetched.write(to: diskURL, options: .atomic)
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

    private func diskFileURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return diskDirectory.appending(path: hex)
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
