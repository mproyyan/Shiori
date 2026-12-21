import Foundation

/// Per-source isolated cookie storage persisted atomically outside iCloud backup.
public final class SourceCookieStore: @unchecked Sendable {
    private let lock = NSLock()
    private let storageDirectory: URL?
    private var jars: [String: HTTPCookieStorage] = [:]

    public init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory
        if let storageDirectory {
            try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            var mutableDir = storageDirectory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? mutableDir.setResourceValues(values)
        }
    }

    public static func makeDefault() -> SourceCookieStore {
        let dir = URL.applicationSupportDirectory
            .appending(path: "Shiori", directoryHint: .isDirectory)
            .appending(path: "Cookies", directoryHint: .isDirectory)
        return SourceCookieStore(storageDirectory: dir)
    }

    /// Returns the dedicated isolated `HTTPCookieStorage` for `sourceID`.
    public func cookieStorage(for sourceID: String) -> HTTPCookieStorage {
        lock.lock()
        defer { lock.unlock() }
        if let existing = jars[sourceID] {
            return existing
        }

        let jar = URLSessionConfiguration.ephemeral.httpCookieStorage ?? HTTPCookieStorage.shared
        if let fileURL = fileURL(for: sourceID) {
            for cookie in Self.loadCookies(from: fileURL) {
                jar.setCookie(cookie)
            }
        }
        jars[sourceID] = jar
        return jar
    }

    public func syncCookies(_ cookies: [HTTPCookie], for sourceID: String) {
        let jar = cookieStorage(for: sourceID)
        for cookie in cookies {
            jar.setCookie(cookie)
        }
        persistJar(jar, for: sourceID)
    }

    public func cookies(for url: URL, sourceID: String) -> [HTTPCookie] {
        let jar = cookieStorage(for: sourceID)
        return jar.cookies(for: url) ?? []
    }

    public func allCookies(for sourceID: String) -> [HTTPCookie] {
        let jar = cookieStorage(for: sourceID)
        return jar.cookies ?? []
    }

    public func clearCookies(for sourceID: String) {
        lock.lock()
        let jar = jars[sourceID]
        let file = fileURL(for: sourceID)
        lock.unlock()

        if let cookies = jar?.cookies {
            for cookie in cookies {
                jar?.deleteCookie(cookie)
            }
        }
        if let file {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func persistJar(_ jar: HTTPCookieStorage, for sourceID: String) {
        guard let fileURL = fileURL(for: sourceID),
              let dir = storageDirectory else {
            return
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let rawCookies = (jar.cookies ?? []).compactMap { cookie -> [String: String]? in
            guard let props = cookie.properties else { return nil }
            var serialized: [String: String] = [:]
            for (key, value) in props {
                if let date = value as? Date {
                    serialized[key.rawValue] = String(date.timeIntervalSince1970)
                } else {
                    serialized[key.rawValue] = String(describing: value)
                }
            }
            return serialized
        }

        guard let data = try? JSONEncoder().encode(rawCookies) else { return }
        try? data.write(to: fileURL, options: .atomic)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path(percentEncoded: false)
        )
        #endif
    }

    private func fileURL(for sourceID: String) -> URL? {
        storageDirectory?.appending(path: "\(ExtensionStoragePaths.sanitize(sourceID)).json")
    }

    private static func loadCookies(from fileURL: URL) -> [HTTPCookie] {
        guard let data = try? Data(contentsOf: fileURL),
              let rows = try? JSONDecoder().decode([[String: String]].self, from: data) else {
            return []
        }

        return rows.compactMap { row in
            var props: [HTTPCookiePropertyKey: Any] = [:]
            for (key, value) in row {
                let propKey = HTTPCookiePropertyKey(key)
                if propKey == .expires, let seconds = TimeInterval(value) {
                    props[propKey] = Date(timeIntervalSince1970: seconds)
                } else if propKey == .version, let version = Int(value) {
                    props[propKey] = version
                } else {
                    props[propKey] = value
                }
            }
            return HTTPCookie(properties: props)
        }
    }
}
