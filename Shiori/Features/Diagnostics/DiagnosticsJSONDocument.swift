import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// `FileDocument` wrapper for exporting sanitized Diagnostics JSON snapshots via `.fileExporter`.
struct DiagnosticsJSONDocument: FileDocument, Sendable {
    static let readableContentTypes: [UTType] = [.json]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
