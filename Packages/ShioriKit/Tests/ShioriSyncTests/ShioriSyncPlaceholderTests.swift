import Testing
@testable import ShioriSync

@Suite("ShioriSync Placeholder")
struct ShioriSyncPlaceholderTests {
    @Test func moduleLoads() {
        #expect(GzipCodec.isGzipped(try! GzipCodec.compress("hello".data(using: .utf8)!)))
    }
}
