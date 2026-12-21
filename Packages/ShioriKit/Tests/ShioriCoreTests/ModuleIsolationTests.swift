import Foundation
import Testing

@Suite("ShioriCore Module Isolation")
struct ModuleIsolationTests {
    @Test("ShioriCore imports only Foundation (zero UI/DB/JS framework coupling)")
    func foundationOnlyImports() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let coreSourcesURL = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Sources/ShioriCore")

        let forbiddenImports = ["SwiftUI", "UIKit", "AppKit", "GRDB", "JavaScriptCore", "WebKit", "SwiftData"]
        let enumerator = try #require(FileManager.default.enumerator(at: coreSourcesURL, includingPropertiesForKeys: nil))

        var scannedFiles = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            scannedFiles += 1
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            for forbidden in forbiddenImports {
                #expect(
                    !content.contains("import \(forbidden)"),
                    "Forbidden import \(forbidden) found in \(fileURL.lastPathComponent)"
                )
            }
        }

        #expect(scannedFiles >= 30)
    }
}
