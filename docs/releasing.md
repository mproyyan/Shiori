# Releasing Shiori

## Versioning

Shiori follows **Semantic Versioning** (`vMAJOR.MINOR.PATCH`, pre-releases like `v1.0.0-rc.1`).

1. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in Xcode build settings.
2. Update [CHANGELOG.md](../CHANGELOG.md).
3. Run both test suites locally:
   ```zsh
   swift test --package-path Packages/ShioriKit
   xcodebuild test -project Shiori.xcodeproj -scheme Shiori \
     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
     -collect-test-diagnostics never
   ```
4. Commit and push an annotated tag:
   ```zsh
   git tag -a v1.0.0 -m "Shiori v1.0.0"
   git push origin main --tags
   ```

## On-Device Info.plist Keys

Because `Shiori` uses `GENERATE_INFOPLIST_FILE = YES`, configure these keys in Xcode target build settings (or an `Info.plist` merge) when distributing signed device builds:

- **`CFBundleURLTypes`:** URL scheme `shiori` for AniList and MyAnimeList OAuth2 callbacks (`shiori://oauth/anilist`, `shiori://oauth/mal`).
- **`BGTaskSchedulerPermittedIdentifiers`:**
  - `com.mproyyan.Shiori.libraryRefresh`
  - `com.mproyyan.Shiori.downloadProcessing`

## Distribution Options

- **TestFlight / App Store:** Archive in Xcode (`Product → Archive`) with your Apple Developer team profile and upload via Organizer or `xcrun altool`.
- **GitHub Releases (Sideloading):** The `.github/workflows/release.yml` workflow verifies tests, builds an unsigned Release archive check, and drafts release notes on every `v*` tag.
