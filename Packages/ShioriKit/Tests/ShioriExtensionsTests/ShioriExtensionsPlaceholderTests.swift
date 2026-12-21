import Testing
@testable import ShioriExtensions

@Suite("ShioriExtensions Placeholder")
struct ShioriExtensionsPlaceholderTests {
    @Test func moduleLoads() {
        #expect(ExtensionStoragePaths.sanitize("en.mangadex") == "en.mangadex")
    }
}
