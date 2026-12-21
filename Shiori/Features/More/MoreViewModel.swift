import Foundation
import Observation

/// MVVM ViewModel for the More / Settings & Tools tab.
@MainActor
@Observable
final class MoreViewModel {
    private let importSampleAction: (@Sendable () async throws -> Int)?

    var isImporting = false
    var statusMessage: String?

    init(importSampleAction: (@Sendable () async throws -> Int)? = nil) {
        self.importSampleAction = importSampleAction
    }

    func importSampleLibrary() async {
        guard let importSampleAction, !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let count = try await importSampleAction()
            if count > 0 {
                statusMessage = String(localized: "Imported \(count) sample manga.")
            } else {
                statusMessage = String(localized: "Sample library is already imported.")
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func dismissStatus() {
        statusMessage = nil
    }
}
