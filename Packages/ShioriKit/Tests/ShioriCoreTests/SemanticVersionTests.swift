import Testing
@testable import ShioriCore

@Suite("SemanticVersion & API Compatibility")
struct SemanticVersionTests {
    @Test(
        "Parses valid version strings",
        arguments: [
            ("1.0", SemanticVersion(major: 1, minor: 0, patch: 0)),
            ("1.2.3", SemanticVersion(major: 1, minor: 2, patch: 3)),
            ("2.0.0-rc.1", SemanticVersion(major: 2, minor: 0, patch: 0, prerelease: "rc.1"))
        ]
    )
    func parseValid(input: String, expected: SemanticVersion) {
        #expect(SemanticVersion.parse(input) == expected)
    }

    @Test(
        "Rejects malformed version strings",
        arguments: ["", "1", "1.2.3.4", "a.b.c", "-1.0", "1.0-"]
    )
    func parseInvalid(input: String) {
        #expect(SemanticVersion.parse(input) == nil)
    }

    @Test("Computes monotonic versionCode using major*10000 + minor*100 + patch")
    func versionCodeFormula() {
        #expect(SemanticVersion(major: 1, minor: 0, patch: 0).versionCode == 10_000)
        #expect(SemanticVersion(major: 1, minor: 2, patch: 3).versionCode == 10_203)
        #expect(SemanticVersion(major: 2, minor: 15, patch: 4).versionCode == 21_504)
    }

    @Test("Orders versions including prerelease tags")
    func comparableOrdering() throws {
        let alpha = try #require(SemanticVersion.parse("1.0.0-alpha"))
        let beta = try #require(SemanticVersion.parse("1.0.0-beta"))
        let release = try #require(SemanticVersion.parse("1.0.0"))
        let minor = try #require(SemanticVersion.parse("1.1.0"))
        let major = try #require(SemanticVersion.parse("2.0.0"))

        #expect(alpha < beta)
        #expect(beta < release)
        #expect(release < minor)
        #expect(minor < major)
    }

    @Test(
        "Enforces SemVer API compatibility rules",
        arguments: [
            ("1.0", "1.0", true),
            ("1.0", "1.1", true),
            ("1.1", "1.0", false),
            ("2.0", "1.5", false),
            ("0.9", "1.0", false)
        ]
    )
    func apiCompatibility(required: String, host: String, expected: Bool) throws {
        let req = try #require(SemanticVersion.parse(required))
        let hostVer = try #require(SemanticVersion.parse(host))
        #expect(req.isAPICompatible(withHost: hostVer) == expected)
    }

    @Test("ExtensionContractError provides user-readable descriptions")
    func errorDescriptions() {
        let invalid = ExtensionContractError.invalidAPIVersion("bad")
        let incompatible = ExtensionContractError.incompatibleAPIVersion(required: "2.0", supported: "1.0")
        let missing = ExtensionContractError.missingPublishedArtifactFields(extensionID: "en.demo")

        #expect(invalid.errorDescription?.contains("bad") == true)
        #expect(incompatible.errorDescription?.contains("2.0") == true)
        #expect(missing.errorDescription?.contains("en.demo") == true)
    }
}
