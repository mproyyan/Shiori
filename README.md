# Shiori

A native iOS and iPadOS manga reader built with **Swift 6**, **SwiftUI** (MVVM), **UIKit** (reader canvas), **GRDB/SQLite**, and a sandboxed **JavaScriptCore** extension runtime — inspired by [Mihon](https://github.com/mihonapp/mihon).

> **Zero Bundled Content Sources:** Shiori ships with zero pre-installed third-party extension repositories or manga sources. Users explicitly opt in to any repository URL they choose to trust.

## Features

- **Core Library:** Compact Grid, Comfortable Grid, and List layouts, custom categories, status/unread/downloaded filters, FTS5 instant search, and History grouped by day.
- **Native Reader:** UIKit-backed RTL, LTR, Continuous Vertical, and Webtoon modes, dual-page spread support, pinch/double-tap zoom, tap-zone layouts, brightness/extra-dim veil, and sliding-window image preloading with memory-aware `NSCache` + `DiskLRUCache`.
- **Download Manager (`ShioriDownloads`):** Persistent SQLite download queue, drag-to-reorder priority, configurable concurrency (max 1 active chapter per source), crash-safe page-level resume, magic-byte validation, Wi-Fi-only gating, storage safety reserve, Storage Management screen, and offline-first reader playback.
- **Sandboxed Extensions (`ShioriJSRuntime` & `ShioriExtensions`):** Dedicated ES2020 `JavaScriptCore` worker threads, SSRF/redirect guards, isolated cookie jars, SHA-256 verification, dry-run install/rollback, and API v1.0 contract validation.
  - Companion repository: `https://mproyyan.github.io/Shiori-Extensions/index.min.json` (offered as an opt-in quick-fill button gated behind a trust confirmation alert).
- **Online Browsing & Global Search:** Popular/Latest/Search feeds, infinite pagination with deduplication, dynamic filter sheets, multi-source Global Search, and manual `WKWebView` challenge verification.
- **Backup, Tracking & Smart Updates (`ShioriSync`):**
  - `.shioribk` (gzipped Protobuf), portable JSON export/import, and Mihon `.tachibk` compatibility import.
  - External tracking for **AniList**, **MyAnimeList**, **Kitsu**, and **MangaUpdates** with Keychain-only tokens and offline retry queue.
  - Smart Library Updates, `Updates` tab, `BGAppRefreshTask`, and Duplicate Manga Detection & Merge.
- **Privacy-First Diagnostics:** Apple-native `MetricKit` + structured `OSLog`, SQLite integrity/optimize/prune tools, and redacted diagnostics export.

## Requirements

- **iOS 18.0+ / iPadOS 18.0+**
- **Xcode 27.0+** / **Swift 6**

## Building & Testing

Run the modular Swift Package suite:

```zsh
swift test --package-path Packages/ShioriKit
```

Run the iOS Simulator unit and UI tests:

```zsh
xcodebuild test -project Shiori.xcodeproj -scheme Shiori \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -collect-test-diagnostics never
```

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md) — Module graph, concurrency model, and storage layout
- [CHANGELOG.md](CHANGELOG.md) — Release history
- [SECURITY.md](SECURITY.md) — Security model & vulnerability reporting
- [docs/user-guide.md](docs/user-guide.md) — End-user guide
- [docs/backups-and-mihon.md](docs/backups-and-mihon.md) — `.shioribk`, JSON, and `.tachibk` compatibility
- [docs/troubleshooting.md](docs/troubleshooting.md) — Common issues & diagnostics export
- [docs/releasing.md](docs/releasing.md) — SemVer, signing, and device configuration
