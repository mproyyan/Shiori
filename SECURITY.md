# Security Policy

## Reporting a Vulnerability

Please report security issues privately via GitHub Security Advisories on the repository instead of opening a public issue. Include reproduction steps, affected version, and impact.

## Security Model

- **Zero Bundled Third-Party Sources:** Shiori never ships with pre-installed external sources or repositories. Adding a repository requires explicit user confirmation.
- **Extension Sandboxing:** Third-party JavaScript extensions execute inside isolated `JavaScriptCore` workers with no filesystem, Keychain, or native UI access.
- **SSRF & Redirect Protection:** `URLValidator` blocks private/loopback IP literals, non-HTTP(S) schemes, and unsafe redirects before network requests leave the device.
- **Isolated Cookies & Storage:** Each source uses an isolated cookie jar (`SourceCookieStore`) and key-value storage directory. Challenge verification runs inside a non-persistent `WKWebsiteDataStore`.
- **Credential Hygiene:** Tracker OAuth/session tokens (AniList, MyAnimeList, Kitsu, MangaUpdates) are stored exclusively in the iOS Keychain — never in SQLite, `UserDefaults`, or backups.
- **Diagnostics Privacy:** All diagnostics remain on-device (`MetricKit` + `OSLog`). Cookies and tokens are always stripped from exported diagnostics bundles, and manga titles/history redaction defaults to **ON**.
