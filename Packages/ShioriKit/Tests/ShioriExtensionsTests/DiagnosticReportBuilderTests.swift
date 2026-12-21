import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import Testing

@Suite("DiagnosticReportBuilder")
struct DiagnosticReportBuilderTests {
    @Test func redactsCookiesAuthTokensAndSearchTerms() {
        let ext = InstalledExtension(
            id: "en.mangadex",
            name: "MangaDex",
            versionName: "1.0.0",
            versionCode: 10000,
            apiVersion: "1.0",
            lang: "en",
            sha256: String(repeating: "a", count: 64),
            bundleRelativePath: "en.mangadex/index.js"
        )

        let runtimeLogs = [
            ExtensionLogEntry(
                sourceID: "en.mangadex",
                level: .error,
                message: "GET https://api.example.test/search?q=secretmanga&token=abc123&sig=xyz789"
            ),
            ExtensionLogEntry(
                sourceID: "en.mangadex",
                level: .warn,
                message: "Authorization: Bearer super-secret-jwt\nCookie: session=mycookie"
            )
        ]

        let report = DiagnosticReportBuilder.buildReport(
            appVersion: "1.0.0",
            osVersion: "iOS 18.0",
            extensionInfo: ext,
            repoName: "Shiori Official Extensions",
            lastError: "Set-Cookie: sid=99999; HttpOnly",
            runtimeLogs: runtimeLogs,
            persistedLogs: [],
            redactedSearchTerms: ["secretmanga"]
        )

        #expect(report.contains("App: Shiori 1.0.0 (iOS 18.0)"))
        #expect(report.contains("en.mangadex v1.0.0"))
        #expect(report.contains("Shiori Official Extensions"))
        #expect(!report.contains("abc123"))
        #expect(!report.contains("xyz789"))
        #expect(!report.contains("super-secret-jwt"))
        #expect(!report.contains("mycookie"))
        #expect(!report.contains("99999"))
        #expect(!report.contains("secretmanga"))
        #expect(report.contains("[REDACTED]"))
    }
}
