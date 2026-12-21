import Testing
@testable import ShioriJSRuntime

@Suite("ShioriJSRuntime Placeholder")
struct ShioriJSRuntimePlaceholderTests {
    @Test func moduleLoads() {
        #expect(ExtensionLifecycleState.unloaded.rawValue == "unloaded")
    }
}
