# Architecture

Shiori uses a modular **Swift Package (`Packages/ShioriKit`)** paired with an **MVVM** SwiftUI app target (`Shiori`).

## Module Graph

```text
Shiori (SwiftUI App, @MainActor @Observable ViewModels)
 ├── ShioriUI           (DesignTokens, shared styling)
 ├── ShioriCore         (Foundation-only domain models, DTOs, protocols)
 ├── ShioriPersistence  (GRDB/SQLite WAL, FTS5, migrations v1 → v3 → v4 → v2 → v6)
 ├── ShioriReader       (PageImagePipeline, DiskLRUCache, ImageMagicValidator, SpreadBuilder)
 ├── ShioriDownloads    (DownloadCoordinator actor, DownloadFileStore, DownloadedPageSource)
 ├── ShioriJSRuntime    (JavaScriptCore worker sandbox, URLValidator, HTTP/HTML/Crypto/Storage bridges)
 ├── ShioriExtensions   (ExtensionRepoService, ExtensionInstaller, SourceClientRegistry, RemotePageSource)
 ├── ShioriSync         (BackupService, TachibkDecoder, AniList/MAL/Kitsu/MangaUpdates clients, LibraryUpdater)
 └── ShioriLocalFiles   (reserved for future local archive support)
```

`ShioriCore` imports **`Foundation` only** — enforced automatically by `ModuleIsolationTests`.

## Key Design Decisions

- **Presentation:** Strict MVVM using `@MainActor @Observable` ViewModels injected from `AppEnvironment`.
- **Persistence:** `GRDB.swift` (`DatabasePool` in WAL mode with foreign keys enabled and FTS5 `unicode61 remove_diacritics 2`). Migrations are appended in deployment order: `v1_initial`, `v3_extensions`, `v4_tracking`, `v2_downloads`, `v6_indexes`.
- **Cold Launch Sequencing:** Only DB open and the Library shell run synchronously. Download recovery/orphan sweep, `MetricKit` subscription, and stale preview pruning execute inside a deferred `.task(priority: .utility)` after Frame 1. `PRAGMA optimize` runs on background entry at most once every 24 hours.
- **Image Memory:** `CoverCache` downsamples covers to `480px` with a 100 MB LRU disk cap. `PageImagePipeline` sizes its `NSCache` dynamically up to `min(140 MB, os_proc_available_memory() / 4)` and evicts off-window pages on memory warnings.
- **Offline-First Downloads:** `OfflineFirstPageSourceFactory` checks `DownloadFileStore.committedDirectoryIfValid(...)` before falling back to `CompositePageSourceFactory`. Completed chapters are stored under `Application Support/Shiori/Downloads/` with `isExcludedFromBackup = true` and SHA-256 `manifest.json`.
- **Secrets Isolation:** OAuth/session tokens live exclusively in iOS Keychain (`KeychainTrackerTokenStore`). SQLite, `.shioribk` backups, and JSON exports never contain credentials.
