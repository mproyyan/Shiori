import Foundation
import OSLog

/// Thread-safe bounded ring buffer capturing extension logs and forwarding them to `OSLog`.
public final class ExtensionLogBuffer: @unchecked Sendable {
    public let sourceID: String
    public let maxEntries: Int

    private let lock = NSLock()
    private let logger: Logger
    private var buffer: [ExtensionLogEntry] = []

    public init(sourceID: String, maxEntries: Int = 500) {
        self.sourceID = sourceID
        self.maxEntries = max(1, maxEntries)
        self.logger = Logger(subsystem: "com.mproyyan.Shiori.js", category: sourceID)
    }

    public func append(level: ExtensionLogLevel, message: String) {
        let entry = ExtensionLogEntry(sourceID: sourceID, level: level, message: message)

        lock.lock()
        buffer.append(entry)
        if buffer.count > maxEntries {
            buffer.removeFirst(buffer.count - maxEntries)
        }
        lock.unlock()

        switch level {
        case .debug:
            logger.debug("\(message, privacy: .public)")
        case .log, .info:
            logger.info("\(message, privacy: .public)")
        case .warn:
            logger.warning("\(message, privacy: .public)")
        case .error:
            logger.error("\(message, privacy: .public)")
        }
    }

    public func entries() -> [ExtensionLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        buffer.removeAll(keepingCapacity: false)
    }
}
