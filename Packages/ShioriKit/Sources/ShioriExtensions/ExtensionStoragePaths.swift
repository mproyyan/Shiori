import Foundation
import ShioriCore

/// Central filesystem path helper for extension bundles, staging, backups, index caches, and KV storage.
public struct ExtensionStoragePaths: Sendable {
    public let extensionsRoot: URL
    public let indexCacheDirectory: URL
    public let kvStorageDirectory: URL

    public init(
        extensionsRoot: URL,
        indexCacheDirectory: URL,
        kvStorageDirectory: URL
    ) {
        self.extensionsRoot = extensionsRoot
        self.indexCacheDirectory = indexCacheDirectory
        self.kvStorageDirectory = kvStorageDirectory
    }

    public static func makeDefault() -> ExtensionStoragePaths {
        let appSupport = URL.applicationSupportDirectory.appending(path: "Shiori", directoryHint: .isDirectory)
        let caches = URL.cachesDirectory.appending(path: "Shiori", directoryHint: .isDirectory)
        return ExtensionStoragePaths(
            extensionsRoot: appSupport.appending(path: "Extensions", directoryHint: .isDirectory),
            indexCacheDirectory: caches.appending(path: "ExtensionIndexes", directoryHint: .isDirectory),
            kvStorageDirectory: appSupport.appending(path: "ExtensionStorage", directoryHint: .isDirectory)
        )
    }

    public var stagingRoot: URL {
        extensionsRoot.appending(path: ".staging", directoryHint: .isDirectory)
    }

    public var backupRoot: URL {
        extensionsRoot.appending(path: ".backup", directoryHint: .isDirectory)
    }

    public func extensionDirectory(for extensionID: String) -> URL {
        extensionsRoot.appending(path: Self.sanitize(extensionID), directoryHint: .isDirectory)
    }

    public func stagingDirectory(token: String = UUID().uuidString.lowercased()) -> URL {
        stagingRoot.appending(path: token, directoryHint: .isDirectory)
    }

    public func backupDirectory(for extensionID: String) -> URL {
        backupRoot.appending(path: Self.sanitize(extensionID), directoryHint: .isDirectory)
    }

    public func bundleURL(for installed: InstalledExtension) -> URL {
        extensionsRoot.appending(path: installed.bundleRelativePath)
    }

    public func iconURL(for installed: InstalledExtension) -> URL? {
        guard let iconRelativePath = installed.iconRelativePath else { return nil }
        return extensionsRoot.appending(path: iconRelativePath)
    }

    public func relativeBundlePath(for extensionID: String) -> String {
        "\(Self.sanitize(extensionID))/index.js"
    }

    public func relativeIconPath(for extensionID: String) -> String {
        "\(Self.sanitize(extensionID))/icon.png"
    }

    public func cachedIndexURL(forRepoID repoID: Int64) -> URL {
        indexCacheDirectory.appending(path: "\(repoID).json")
    }

    public func kvStorageFileURL(for extensionID: String) -> URL {
        kvStorageDirectory.appending(path: "\(Self.sanitize(extensionID)).json")
    }

    /// Creates required directories and excludes re-installable extension bundles from iCloud backups.
    public func prepareDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: extensionsRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: indexCacheDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: kvStorageDirectory, withIntermediateDirectories: true)

        var mutableRoot = extensionsRoot
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? mutableRoot.setResourceValues(resourceValues)
    }

    public static func sanitize(_ identifier: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scalars = identifier.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let name = String(scalars)
        return name.isEmpty ? "default" : name
    }
}
