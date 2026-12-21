import Foundation

/// Per-source namespaced key-value store backed by memory or an atomic JSON file.
public final class StorageBridge: @unchecked Sendable {
    public let sourceID: String
    public let maxStorageBytes: Int

    private let lock = NSLock()
    private let fileURL: URL?
    private var entries: [String: String] = [:]

    public init(
        sourceID: String,
        maxStorageBytes: Int = 1 * 1024 * 1024,
        storageDirectory: URL? = nil
    ) {
        self.sourceID = sourceID
        self.maxStorageBytes = max(1, maxStorageBytes)

        if let storageDirectory {
            let sanitized = Self.sanitizeFilename(sourceID)
            self.fileURL = storageDirectory.appending(path: "\(sanitized).json")
            self.entries = Self.loadFromDisk(fileURL: self.fileURL!)
        } else {
            self.fileURL = nil
        }
    }

    public func get(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]
    }

    public func set(_ key: String, value: String) throws {
        lock.lock()
        defer { lock.unlock() }

        var next = entries
        next[key] = value

        let totalBytes = Self.encodedSize(of: next)
        guard totalBytes <= maxStorageBytes else {
            throw RuntimeError.resourceLimitExceeded(
                "Extension storage for '\(sourceID)' exceeds maximum of \(maxStorageBytes) bytes."
            )
        }

        if let fileURL {
            try Self.saveToDisk(next, fileURL: fileURL)
        }
        entries = next
    }

    public func remove(_ key: String) throws {
        lock.lock()
        defer { lock.unlock() }

        guard entries[key] != nil else { return }
        var next = entries
        next.removeValue(forKey: key)

        if let fileURL {
            try Self.saveToDisk(next, fileURL: fileURL)
        }
        entries = next
    }

    public func keys() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries.keys.sorted()
    }

    public func currentByteCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return Self.encodedSize(of: entries)
    }

    private static func encodedSize(of dict: [String: String]) -> Int {
        guard let data = try? JSONEncoder().encode(dict) else {
            return dict.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
        }
        return data.count
    }

    private static func sanitizeFilename(_ sourceID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scalars = sourceID.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let name = String(scalars)
        return name.isEmpty ? "default" : name
    }

    private static func loadFromDisk(fileURL: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func saveToDisk(_ dict: [String: String], fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(dict)
        try data.write(to: fileURL, options: .atomic)
    }
}
