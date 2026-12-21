import Testing
@testable import ShioriCore

@Suite("ShioriCore Bootstrap")
struct ShioriCoreBootstrapTests {
    @Test("Exposes v1.0 extension API contract constant")
    func apiVersionConstant() {
        #expect(ShioriContract.extensionAPIVersion == "1.0")
        #expect(ShioriContract.localSourceID == "local")
    }
}
