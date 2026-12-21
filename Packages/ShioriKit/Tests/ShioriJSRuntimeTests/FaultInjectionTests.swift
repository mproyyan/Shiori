import Foundation
import ShioriCore
import ShioriJSRuntime
import Testing

@Suite("Fault Injection and Isolation")
struct FaultInjectionTests {
    @Test func syntaxErrorMarksWorkerFaulted() async {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest(id: "fault.syntax")

        do {
            try await runtime.load(manifest: manifest, script: "globalThis.ShioriExtension = { bad: ( };")
            Issue.record("Expected jsException for syntax error")
        } catch let error as RuntimeError {
            if case .jsException = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
        #expect(await runtime.state(for: manifest.id) == .faulted)
    }

    @Test func syncThrowAndRejectedPromiseCaptureStack() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest()
        let script = """
        globalThis.ShioriExtension = {
          syncBoom: function() { throw new Error("sync boom"); },
          asyncBoom: async function() { return Promise.reject(new Error("async boom")); }
        };
        """
        try await runtime.load(manifest: manifest, script: script)

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "syncBoom", argumentsJSON: "[]")
            Issue.record("Expected jsException for syncThrow")
        } catch let error as RuntimeError {
            if case .jsException(let message, let stack, _) = error {
                #expect(message.contains("sync boom"))
                #expect(stack != nil && !stack!.isEmpty)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "asyncBoom", argumentsJSON: "[]")
            Issue.record("Expected jsException for asyncBoom")
        } catch let error as RuntimeError {
            if case .jsException(let message, let stack, _) = error {
                #expect(message.contains("async boom"))
                #expect(stack != nil && !stack!.isEmpty)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "doesNotExist", argumentsJSON: "[]")
            Issue.record("Expected missingExport")
        } catch let error as RuntimeError {
            #expect(error == .missingExport(method: "doesNotExist"))
        }

        await runtime.unload(extensionID: manifest.id)
    }

    @Test func malformedDTOReturnReportsFieldPath() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest()
        let script = """
        globalThis.ShioriExtension = {
          getPopularManga: () => ({
            hasNextPage: false,
            entries: [
              { url: "/ok", title: "Valid" },
              { title: "Missing URL" }
            ]
          })
        };
        """
        try await runtime.load(manifest: manifest, script: script)
        let client = await runtime.makeClient(for: manifest.id)

        do {
            _ = try await client.getPopularManga(page: 1)
            Issue.record("Expected decodingFailed")
        } catch let error as RuntimeError {
            if case .decodingFailed(let method, let detail) = error {
                #expect(method == "getPopularManga")
                #expect(detail.contains("entries[1].url"))
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        await runtime.unload(extensionID: manifest.id)
    }

    @Test func infiniteLoopTimesOutWithoutBlockingOtherExtensions() async throws {
        let runtime = JSRuntimeManager(
            configuration: TestFixtures.makeConfig(defaultTimeoutSeconds: 0.4, maxTimeoutSeconds: 2.0)
        )
        let runaway = TestFixtures.makeManifest(id: "fault.runaway")
        let healthy = TestFixtures.makeManifest(id: "fault.healthy")

        try await runtime.load(
            manifest: runaway,
            script: "globalThis.ShioriExtension = { spin: () => { while (true) {} } };"
        )
        try await runtime.load(
            manifest: healthy,
            script: "globalThis.ShioriExtension = { ok: () => 'still-alive' };"
        )

        let start = Date()
        do {
            _ = try await runtime.invoke(extensionID: runaway.id, method: "spin", argumentsJSON: "[]")
            Issue.record("Expected timeout error")
        } catch let error as RuntimeError {
            if case .timeout = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 2.0)
        #expect(await runtime.state(for: runaway.id) == .faulted)

        // Healthy extension must remain completely responsive.
        let healthyData = try await runtime.invoke(extensionID: healthy.id, method: "ok", argumentsJSON: "[]")
        #expect(String(data: healthyData, encoding: .utf8) == "\"still-alive\"")

        await runtime.unload(extensionID: healthy.id)
        await runtime.unload(extensionID: runaway.id)
    }

    @Test func hangingPromiseTimesOutCleanly() async throws {
        let runtime = JSRuntimeManager(
            configuration: TestFixtures.makeConfig(defaultTimeoutSeconds: 0.3, maxTimeoutSeconds: 2.0)
        )
        let manifest = TestFixtures.makeManifest(id: "fault.hang")
        try await runtime.load(
            manifest: manifest,
            script: "globalThis.ShioriExtension = { hang: () => new Promise(() => {}) };"
        )

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "hang", argumentsJSON: "[]")
            Issue.record("Expected timeout error")
        } catch let error as RuntimeError {
            if case .timeout = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        #expect(await runtime.state(for: manifest.id) == .faulted)
        await runtime.unload(extensionID: manifest.id)
    }
}
