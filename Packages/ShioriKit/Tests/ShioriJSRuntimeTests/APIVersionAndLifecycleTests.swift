import Foundation
import ShioriCore
import ShioriJSRuntime
import Testing

@Suite("API Version and Lifecycle")
struct APIVersionAndLifecycleTests {
    @Test func compatibleAPIVersionLoads() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest(apiVersion: "1.0")

        try await runtime.load(
            manifest: manifest,
            script: "globalThis.ShioriExtension = { ping: () => 'pong' };"
        )

        #expect(await runtime.state(for: manifest.id) == .ready)
        let data = try await runtime.invoke(extensionID: manifest.id, method: "ping", argumentsJSON: "[]")
        #expect(String(data: data, encoding: .utf8) == "\"pong\"")
        await runtime.unload(extensionID: manifest.id)
        #expect(await runtime.state(for: manifest.id) == .unloaded)
    }

    @Test func incompatibleAndMalformedAPIVersionsRejected() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())

        let majorMismatch = TestFixtures.makeManifest(apiVersion: "2.0")
        await #expect(throws: RuntimeError.incompatibleAPIVersion(required: "2.0", supported: "1.0")) {
            try await runtime.load(manifest: majorMismatch, script: "globalThis.ShioriExtension = {};")
        }
        #expect(await runtime.state(for: majorMismatch.id) == .rejected)

        let minorMismatch = TestFixtures.makeManifest(apiVersion: "1.1")
        await #expect(throws: RuntimeError.incompatibleAPIVersion(required: "1.1", supported: "1.0")) {
            try await runtime.load(manifest: minorMismatch, script: "globalThis.ShioriExtension = {};")
        }
        #expect(await runtime.state(for: minorMismatch.id) == .rejected)

        let malformed = TestFixtures.makeManifest(apiVersion: "abc")
        do {
            try await runtime.load(manifest: malformed, script: "globalThis.ShioriExtension = {};")
            Issue.record("Expected invalidManifest error")
        } catch let error as RuntimeError {
            if case .invalidManifest = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        #expect(await runtime.state(for: malformed.id) == .rejected)
    }

    @Test func loadInvokeUnloadReloadCycle20Times() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest(id: "cycle.test")

        for i in 1...20 {
            let script = """
            globalThis.ShioriExtension = {
              step: function() {
                ShioriHost.html.parse("<div class='item'>\(i)</div>", "https://example.test");
                return \(i);
              }
            };
            """
            try await runtime.reload(manifest: manifest, script: script)
            #expect(await runtime.state(for: manifest.id) == .ready)

            let result = try await runtime.invoke(extensionID: manifest.id, method: "step", argumentsJSON: "[]")
            #expect(String(data: result, encoding: .utf8) == "\(i)")

            let counts = await runtime.activeDOMCounts(for: manifest.id)
            #expect(counts?.documents == 0)
            #expect(counts?.elements == 0)

            await runtime.unload(extensionID: manifest.id)
            #expect(await runtime.state(for: manifest.id) == .unloaded)
        }
    }

    @Test func idleEvictionPreservesDiskStorage() async throws {
        let tempDir = try TestFixtures.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let runtime = JSRuntimeManager(
            configuration: TestFixtures.makeConfig(
                idleEvictionSeconds: 300,
                storageDirectory: tempDir
            )
        )
        let manifestA = TestFixtures.makeManifest(id: "idle.alpha")
        let manifestB = TestFixtures.makeManifest(id: "idle.beta")

        let script = """
        globalThis.ShioriExtension = {
          save: (k, v) => { ShioriHost.storage.set(k, v); return true; },
          read: (k) => ShioriHost.storage.get(k)
        };
        """
        try await runtime.load(manifest: manifestA, script: script)
        try await runtime.load(manifest: manifestB, script: script)

        _ = try await runtime.invoke(
            extensionID: manifestA.id,
            method: "save",
            argumentsJSON: #"["token","secret-alpha"]"#
        )

        // Evict everything idle at +301 seconds.
        let future = Date().addingTimeInterval(301)
        let evicted = await runtime.evictIdleExtensions(olderThan: 300, now: future)
        #expect(evicted.contains(manifestA.id))
        #expect(evicted.contains(manifestB.id))
        #expect(await runtime.state(for: manifestA.id) == .unloaded)

        // Reload and confirm KV persisted.
        try await runtime.load(manifest: manifestA, script: script)
        let restored = try await runtime.invoke(
            extensionID: manifestA.id,
            method: "read",
            argumentsJSON: #"["token"]"#
        )
        #expect(String(data: restored, encoding: .utf8) == "\"secret-alpha\"")
        await runtime.unload(extensionID: manifestA.id)
    }

    @Test func runtimeInfoIsFrozenAndCommonJSExportsWork() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest()

        let script = """
        module.exports = {
          info: function() {
            "use strict";
            let mutated = false;
            try {
              ShioriHost.runtimeInfo.apiVersion = "9.9";
              mutated = ShioriHost.runtimeInfo.apiVersion === "9.9";
            } catch (_) {
              mutated = false;
            }
            return {
              hostVersion: ShioriHost.runtimeInfo.hostVersion,
              apiVersion: ShioriHost.runtimeInfo.apiVersion,
              platform: ShioriHost.runtimeInfo.platform,
              mutated: mutated
            };
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)
        let data = try await runtime.invoke(extensionID: manifest.id, method: "info", argumentsJSON: "[]")
        let decoded = try JSONDecoder().decode([String: AnyCodableValue].self, from: data)
        #expect(decoded["hostVersion"] == .string("1.0.0"))
        #expect(decoded["apiVersion"] == .string("1.0"))
        #expect(decoded["platform"] == .string("ios"))
        #expect(decoded["mutated"] == .bool(false))
        await runtime.unload(extensionID: manifest.id)
    }
}

private enum AnyCodableValue: Decodable, Equatable {
    case string(String)
    case bool(Bool)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else {
            self = .string(try container.decode(String.self))
        }
    }
}
