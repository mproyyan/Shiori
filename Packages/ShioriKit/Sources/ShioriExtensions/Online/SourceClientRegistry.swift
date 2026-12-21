import Foundation
import ShioriCore

/// Resolves enabled installed extensions into rate-limited, health-tracked `ExtensionSourceClient` instances.
public actor SourceClientRegistry {
    public let installer: ExtensionInstaller
    public let installedRepository: any InstalledExtensionRepository
    public let rateLimiter: PerSourceRateLimiter
    public let healthTracker: SourceHealthTracker

    public init(
        installer: ExtensionInstaller,
        installedRepository: any InstalledExtensionRepository,
        rateLimiter: PerSourceRateLimiter = PerSourceRateLimiter(),
        healthTracker: SourceHealthTracker = SourceHealthTracker()
    ) {
        self.installer = installer
        self.installedRepository = installedRepository
        self.rateLimiter = rateLimiter
        self.healthTracker = healthTracker
    }

    public func client(for sourceID: String) async throws -> ExtensionSourceClient {
        guard let installed = try await installedRepository.fetchInstalledExtension(id: sourceID) else {
            throw SourceError.sourceUnavailable(sourceID: sourceID)
        }
        guard installed.isEnabled else {
            throw SourceError.sourceDisabled(sourceID: sourceID)
        }

        let inner = try await installer.ensureLoaded(extensionID: sourceID)
        let baseURL = installed.baseURL.flatMap(URL.init(string:))
        return ExtensionSourceClient(
            inner: inner,
            rateLimiter: rateLimiter,
            healthTracker: healthTracker,
            installedRepository: installedRepository,
            baseURL: baseURL
        )
    }

    public func testSource(sourceID: String) async -> Result<Int, SourceError> {
        do {
            let sourceClient = try await client(for: sourceID)
            let page = try await sourceClient.getPopularManga(page: 1)
            return .success(page.entries.count)
        } catch let error as SourceError {
            return .failure(error)
        } catch {
            return .failure(SourceErrorClassifier.classify(error))
        }
    }

    public func healthStatus(for sourceID: String) async -> SourceHealthStatus {
        await healthTracker.status(for: sourceID)
    }

    public func allHealthStatuses() async -> [String: SourceHealthStatus] {
        await healthTracker.allStatuses()
    }
}
