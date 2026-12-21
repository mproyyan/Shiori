import SwiftUI

/// Recoverable error screen displayed when the local GRDB database fails to open or migrate.
struct DatabaseRecoveryView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Database Unavailable", systemImage: "externaldrive.badge.exclamationmark")
            } description: {
                Text("Shiori could not open your local library database. Your existing files were not deleted.\n\n\(message)")
            } actions: {
                Button("Try Again", systemImage: "arrow.clockwise", action: onRetry)
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle("Shiori")
        }
    }
}
