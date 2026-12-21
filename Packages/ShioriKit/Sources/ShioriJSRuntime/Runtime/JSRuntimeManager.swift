import Foundation
import ShioriCore

/// Central actor managing isolated JavaScript extension workers, lifecycle transitions, logs, and idle eviction.
public actor JSRuntimeManager {
    public let configuration: RuntimeConfiguration

    private var workers: [String: ExtensionWorker] = [:]
    private var states: [String: ExtensionLifecycleState] = [:]
    private var logBuffers: [String: ExtensionLogBuffer] = [:]

    public init(configuration: RuntimeConfiguration = RuntimeConfiguration()) {
        self.configuration = configuration
    }

    public func load(
        manifest: ExtensionManifestDTO,
        script: String,
        allowInsecureHTTPByUser: Bool = false
    ) async throws {
        states[manifest.id] = .validating
        do {
            try ExtensionAPIVersionValidator.validate(
                manifest: manifest,
                hostAPIVersion: configuration.supportedAPIVersion
            )
        } catch {
            states[manifest.id] = .rejected
            throw error
        }

        if let existing = workers.removeValue(forKey: manifest.id) {
            states[manifest.id] = .unloading
            await existing.unload()
        }

        let logBuffer = logBuffers[manifest.id] ?? {
            let created = ExtensionLogBuffer(sourceID: manifest.id, maxEntries: configuration.maxLogEntries)
            logBuffers[manifest.id] = created
            return created
        }()

        states[manifest.id] = .loading
        let worker = ExtensionWorker(
            manifest: manifest,
            config: configuration,
            logBuffer: logBuffer,
            allowInsecureHTTPByUser: allowInsecureHTTPByUser
        )

        do {
            try await worker.load(script: script)
            workers[manifest.id] = worker
            states[manifest.id] = .ready
        } catch {
            states[manifest.id] = .faulted
            throw error
        }
    }

    public func load(
        manifest: ExtensionManifestDTO,
        bundleURL: URL,
        allowInsecureHTTPByUser: Bool = false
    ) async throws {
        let data = try Data(contentsOf: bundleURL)
        guard let script = String(data: data, encoding: .utf8) else {
            states[manifest.id] = .rejected
            throw RuntimeError.invalidManifest("Extension bundle at '\(bundleURL.lastPathComponent)' is not valid UTF-8.")
        }
        try await load(manifest: manifest, script: script, allowInsecureHTTPByUser: allowInsecureHTTPByUser)
    }

    public func unload(extensionID: String) async {
        guard let worker = workers.removeValue(forKey: extensionID) else {
            if states[extensionID] != .rejected {
                states[extensionID] = .unloaded
            }
            return
        }
        states[extensionID] = .unloading
        await worker.unload()
        states[extensionID] = .unloaded
    }

    public func reload(
        manifest: ExtensionManifestDTO,
        script: String,
        allowInsecureHTTPByUser: Bool = false
    ) async throws {
        await unload(extensionID: manifest.id)
        try await load(manifest: manifest, script: script, allowInsecureHTTPByUser: allowInsecureHTTPByUser)
    }

    public func state(for extensionID: String) -> ExtensionLifecycleState {
        if let worker = workers[extensionID] {
            let liveState = worker.state
            states[extensionID] = liveState
            return liveState
        }
        return states[extensionID] ?? .unloaded
    }

    public func invoke(
        extensionID: String,
        method: String,
        argumentsJSON: String,
        timeoutSeconds: TimeInterval? = nil
    ) async throws -> Data {
        guard let worker = workers[extensionID] else {
            if states[extensionID] == .faulted {
                throw RuntimeError.workerFaulted(extensionID: extensionID)
            }
            throw RuntimeError.notLoaded(extensionID: extensionID)
        }

        do {
            let data = try await worker.invoke(
                method: method,
                argumentsJSON: argumentsJSON,
                timeoutSeconds: timeoutSeconds
            )
            states[extensionID] = worker.state
            return data
        } catch {
            states[extensionID] = worker.state
            throw error
        }
    }

    public func logs(for extensionID: String) -> [ExtensionLogEntry] {
        logBuffers[extensionID]?.entries() ?? []
    }

    public func loadedExtensionIDs() -> [String] {
        workers.keys.sorted()
    }

    public func activeDOMCounts(for extensionID: String) -> (documents: Int, elements: Int)? {
        guard let worker = workers[extensionID] else { return nil }
        return (worker.activeDOMDocumentCount, worker.activeDOMElementCount)
    }

    /// Creates a typed API v1.0 `SourceClient` backed by this runtime manager.
    public func makeClient(
        for extensionID: String,
        timeoutSeconds: TimeInterval? = nil
    ) -> JSExtensionClient {
        JSExtensionClient(
            sourceID: extensionID,
            runtime: self,
            timeoutSeconds: timeoutSeconds
        )
    }

    /// Evicts `ready` extensions unused longer than `interval` (defaults to `configuration.idleEvictionSeconds`).
    @discardableResult
    public func evictIdleExtensions(
        olderThan interval: TimeInterval? = nil,
        now: Date = Date()
    ) async -> [String] {
        let threshold = interval ?? configuration.idleEvictionSeconds
        let candidates = workers.compactMap { id, worker -> String? in
            guard worker.state == .ready else { return nil }
            return now.timeIntervalSince(worker.lastUsedAt) >= threshold ? id : nil
        }

        for id in candidates {
            await unload(extensionID: id)
        }
        return candidates.sorted()
    }
}
