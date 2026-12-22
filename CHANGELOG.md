# Changelog

All notable changes to Shiori are documented in this file. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-22

### Added
- **Foundation & Library (M0–M1):** Modular `ShioriKit` SPM architecture, GRDB/SQLite WAL + FTS5 library, Compact/Comfortable Grid & List views, custom categories, history grouped by day, and zero bundled third-party sources.
- **Native Reader (M2):** UIKit-backed RTL/LTR/Vertical/Webtoon reader canvas, spread pairing, zoom, tap zones, Extra Dim / brightness controls, and sliding-window image preloading.
- **Download Manager (M3):** `ShioriDownloads` queue (`v2_downloads`), drag-to-reorder priority, per-source concurrency cap (`1`), crash-safe page-level resume, magic-byte validation, Wi-Fi-only gating, storage safety reserve, Storage Management UI, and offline-first playback via `DownloadedPageSource`.
- **JavaScript Extension Runtime & Ecosystem (M4–M5):** Sandboxed ES2020 `JavaScriptCore` workers, SSRF/redirect guards, isolated cookie jars, SHA-256 verification, dry-run install/rollback, and repository manager (`v3_extensions`).
- **Online Manga Integration (M6):** `SourceCatalogView`, dynamic filters, infinite pagination, multi-source Global Search, manual `WKWebView` challenge sheet, and opt-in official repo quick-fill.
- **Backup, Tracking & Sync (M7 + Kitsu/MangaUpdates):** `.shioribk` (gzipped Protobuf), portable JSON, Mihon `.tachibk` compatibility import, Smart Library Updates, Duplicate Finder & Merge, and tracking for **AniList**, **MyAnimeList**, **Kitsu**, and **MangaUpdates** (`v4_tracking`).
- **Polish, Diagnostics & Release Readiness (M9):** `v6_indexes` covering/partial SQLite indexes, `DatabaseMaintenance` (`quick_check`, `optimize`, stale preview pruning), `CoverCache` 100 MB LRU cap, deferred cold-launch sequencing, privacy-first `MetricKit` + `OSLog` Diagnostics screen with redacted export, Dynamic Type typography polish, documentation, and GitHub Actions CI/CD workflows.

### Changed
- Refined `MangaDetailHeaderView` with larger vertically centered cover metadata, wrapping `FlowLayout` genres, and a single-row 4-button action bar (**Continue/Read**, **Library**, **Categories**, **WebView**).
- Enforced rigid `2:3` aspect-ratio clipping in `CoverImageView` to prevent cover overlap and uneven card heights across grids.
- Removed the user-facing **Import Sample Library** feature in favor of browsing sources directly.
