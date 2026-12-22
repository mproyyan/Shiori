import CryptoKit
import Foundation
import ShioriCore
import ShioriReader

/// Manages atomic on-disk storage for staged and committed chapter downloads.
public final class DownloadFileStore: Sendable {
    public static let manifestFilename = "manifest.json"
    public let rootDirectory: URL

    public init(rootDirectory: URL? = nil) {
        if let rootDirectory {
            self.rootDirectory = rootDirectory
        } else {
            self.rootDirectory = URL.applicationSupportDirectory
                .appending(path: "Shiori/Downloads", directoryHint: .isDirectory)
        }
        try? ensureDirectory(self.rootDirectory)
    }

    public static func makeDefault() -> DownloadFileStore {
        DownloadFileStore(rootDirectory: nil)
    }

    /// Produces a traversal-safe, collision-resistant directory component for an arbitrary source ID.
    public static func sanitizedSourceComponent(for sourceID: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        var prefix = String()
        prefix.reserveCapacity(min(32, sourceID.count))
        for scalar in sourceID.unicodeScalars where prefix.count < 32 {
            if allowed.contains(scalar) {
                prefix.unicodeScalars.append(scalar)
            } else {
                prefix.append("_")
            }
        }
        if prefix.isEmpty || prefix == "." || prefix == ".." {
            prefix = "source"
        }
        let digest = SHA256.hash(data: Data(sourceID.utf8))
        let suffix = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return "\(prefix)-\(suffix)"
    }

    public func mangaDirectory(sourceID: String, mangaID: Int64) -> URL {
        rootDirectory
            .appending(path: Self.sanitizedSourceComponent(for: sourceID), directoryHint: .isDirectory)
            .appending(path: String(mangaID), directoryHint: .isDirectory)
    }

    public func stagingDirectory(sourceID: String, mangaID: Int64, chapterID: Int64) -> URL {
        mangaDirectory(sourceID: sourceID, mangaID: mangaID)
            .appending(path: ".tmp_\(chapterID)", directoryHint: .isDirectory)
    }

    public func committedDirectory(sourceID: String, mangaID: Int64, chapterID: Int64) -> URL {
        mangaDirectory(sourceID: sourceID, mangaID: mangaID)
            .appending(path: String(chapterID), directoryHint: .isDirectory)
    }

    public func committedDirectoryIfValid(sourceID: String, mangaID: Int64, chapterID: Int64) -> URL? {
        let dir = committedDirectory(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        let manifestURL = dir.appending(path: Self.manifestFilename)
        guard FileManager.default.fileExists(atPath: manifestURL.path(percentEncoded: false)) else {
            return nil
        }
        return dir
    }

    public func prepareStagingDirectory(sourceID: String, mangaID: Int64, chapterID: Int64) throws -> URL {
        let dir = stagingDirectory(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        try ensureDirectory(dir)
        return dir
    }

    public func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var mutableURL = url
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(resourceValues)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path(percentEncoded: false)
        )
        #endif
    }

    public static func detectImageExtension(for data: Data) -> String {
        guard data.count >= 12 else { return "img" }
        let bytes = [UInt8](data.prefix(12))
        if bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "jpg"
        }
        if bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "png"
        }
        if bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38 {
            return "gif"
        }
        if bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "webp"
        }
        if bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 {
            let brand = String(bytes: bytes[8..<12], encoding: .ascii) ?? ""
            if brand == "avif" || brand == "avis" { return "avif" }
            if ["heic", "heix", "hevc", "heif", "mif1", "msf1"].contains(brand) { return "heic" }
        }
        return "img"
    }

    /// Returns a verified manifest entry for an already-completed staged page, or `nil` if missing/corrupt.
    public func existingValidPage(index: Int, in stagingDir: URL) -> DownloadedPageManifestEntry? {
        let fm = FileManager.default
        let prefix = String(format: "%04d.", index)
        guard let contents = try? fm.contentsOfDirectory(
            at: stagingDir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        for fileURL in contents {
            let name = fileURL.lastPathComponent
            guard name.hasPrefix(prefix), !name.hasSuffix(".part") else { continue }
            guard let data = try? Data(contentsOf: fileURL),
                  !data.isEmpty,
                  ImageMagicValidator.isValidImage(data: data) else {
                try? fm.removeItem(at: fileURL)
                continue
            }
            return DownloadedPageManifestEntry(
                index: index,
                filename: name,
                byteSize: Int64(data.count),
                sha256: Self.sha256Hex(of: data)
            )
        }
        return nil
    }

    /// Validates image bytes, writes via `.part`, and atomically renames into its final extension.
    public func writeValidatedPage(
        index: Int,
        data: Data,
        in stagingDir: URL
    ) throws -> DownloadedPageManifestEntry {
        guard !data.isEmpty, ImageMagicValidator.isValidImage(data: data) else {
            throw DownloadError.invalidImageData(index)
        }

        let fm = FileManager.default
        let ext = Self.detectImageExtension(for: data)
        let stem = String(format: "%04d", index)
        let partURL = stagingDir.appending(path: "\(stem).part")
        let finalFilename = "\(stem).\(ext)"
        let finalURL = stagingDir.appending(path: finalFilename)

        try? fm.removeItem(at: partURL)
        try data.write(to: partURL, options: [.atomic])
        applyFileAttributes(to: partURL)

        if fm.fileExists(atPath: finalURL.path(percentEncoded: false)) {
            try? fm.removeItem(at: finalURL)
        }
        try fm.moveItem(at: partURL, to: finalURL)
        applyFileAttributes(to: finalURL)

        return DownloadedPageManifestEntry(
            index: index,
            filename: finalFilename,
            byteSize: Int64(data.count),
            sha256: Self.sha256Hex(of: data)
        )
    }

    /// Writes `manifest.json` inside staging and atomically moves staging to the committed chapter directory.
    public func promoteStagingToCommitted(
        sourceID: String,
        mangaID: Int64,
        chapterID: Int64,
        pages: [DownloadedPageManifestEntry]
    ) throws -> Int64 {
        let sortedPages = pages.sorted { $0.index < $1.index }
        let manifest = DownloadedChapterManifest(
            sourceID: sourceID,
            mangaID: mangaID,
            chapterID: chapterID,
            completedAt: .now,
            pages: sortedPages
        )
        let stagingDir = stagingDirectory(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        let committedDir = committedDirectory(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try encoder.encode(manifest)
        let manifestURL = stagingDir.appending(path: Self.manifestFilename)
        try manifestData.write(to: manifestURL, options: [.atomic])
        applyFileAttributes(to: manifestURL)

        let fm = FileManager.default
        if fm.fileExists(atPath: committedDir.path(percentEncoded: false)) {
            try fm.removeItem(at: committedDir)
        }
        try fm.moveItem(at: stagingDir, to: committedDir)
        try ensureDirectory(committedDir)
        return manifest.totalBytes
    }

    public func readManifest(in chapterDirectory: URL) throws -> DownloadedChapterManifest {
        let manifestURL = chapterDirectory.appending(path: Self.manifestFilename)
        do {
            let data = try Data(contentsOf: manifestURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(DownloadedChapterManifest.self, from: data)
        } catch {
            throw DownloadError.manifestCorrupted(error.localizedDescription)
        }
    }

    public func removeStaging(sourceID: String, mangaID: Int64, chapterID: Int64) {
        let dir = stagingDirectory(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        try? FileManager.default.removeItem(at: dir)
    }

    public func removeCommitted(sourceID: String, mangaID: Int64, chapterID: Int64) {
        let dir = committedDirectory(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        try? FileManager.default.removeItem(at: dir)
        cleanupEmptyParentIfNeeded(mangaDirectory(sourceID: sourceID, mangaID: mangaID))
    }

    public func removeMangaDirectory(sourceID: String, mangaID: Int64) {
        let dir = mangaDirectory(sourceID: sourceID, mangaID: mangaID)
        try? FileManager.default.removeItem(at: dir)
        cleanupEmptyParentIfNeeded(dir.deletingLastPathComponent())
    }

    public func removeAllDownloads() {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for child in children {
            try? fm.removeItem(at: child)
        }
    }

    public func totalDiskUsageBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    /// Removes orphaned `.tmp_*` staging folders and returns downloaded chapter IDs missing their committed directory.
    public func sweepOrphans(
        activeStagingChapterIDs: Set<Int64>,
        downloadedChapters: [(sourceID: String, mangaID: Int64, chapterID: Int64)]
    ) -> [Int64] {
        let fm = FileManager.default
        if let sourceDirs = try? fm.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: nil) {
            for sourceDir in sourceDirs {
                guard let mangaDirs = try? fm.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil) else {
                    continue
                }
                for mangaDir in mangaDirs {
                    guard let entries = try? fm.contentsOfDirectory(at: mangaDir, includingPropertiesForKeys: nil) else {
                        continue
                    }
                    for entry in entries where entry.lastPathComponent.hasPrefix(".tmp_") {
                        let rawID = entry.lastPathComponent.dropFirst(".tmp_".count)
                        if let chapterID = Int64(rawID), !activeStagingChapterIDs.contains(chapterID) {
                            try? fm.removeItem(at: entry)
                        }
                    }
                    cleanupEmptyParentIfNeeded(mangaDir)
                }
                cleanupEmptyParentIfNeeded(sourceDir)
            }
        }

        var missing: [Int64] = []
        for item in downloadedChapters {
            if committedDirectoryIfValid(
                sourceID: item.sourceID,
                mangaID: item.mangaID,
                chapterID: item.chapterID
            ) == nil {
                missing.append(item.chapterID)
            }
        }
        return missing
    }

    private func cleanupEmptyParentIfNeeded(_ url: URL) {
        let fm = FileManager.default
        guard url != rootDirectory,
              let contents = try? fm.contentsOfDirectory(atPath: url.path(percentEncoded: false)),
              contents.isEmpty else {
            return
        }
        try? fm.removeItem(at: url)
    }

    private func applyFileAttributes(to url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path(percentEncoded: false)
        )
        #endif
    }

    private static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
