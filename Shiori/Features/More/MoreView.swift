import SwiftUI

/// Settings & Library Tools root view for the More tab.
struct MoreView: View {
    @State private var viewModel: MoreViewModel
    let onNavigate: (AppRoute) -> Void

    init(
        importSampleAction: (@Sendable () async throws -> Int)?,
        onNavigate: @escaping (AppRoute) -> Void
    ) {
        _viewModel = State(initialValue: MoreViewModel(importSampleAction: importSampleAction))
        self.onNavigate = onNavigate
    }

    var body: some View {
        List {
            Section("Library") {
                Button {
                    onNavigate(.categoriesManager)
                } label: {
                    Label("Categories", systemImage: "folder")
                        .foregroundStyle(.primary)
                }

                Button(action: triggerImport) {
                    Label(
                        viewModel.isImporting ? "Importing Sample Library…" : "Import Sample Library",
                        systemImage: "square.and.arrow.down"
                    )
                }
                .disabled(viewModel.isImporting)
            }

            Section("Extensions") {
                Button {
                    onNavigate(.extensionRepos)
                } label: {
                    Label("Extension Repositories", systemImage: "shippingbox")
                        .foregroundStyle(.primary)
                }
            }

            Section("Upcoming Milestones") {
                Label("Downloads", systemImage: "arrow.down.circle")
                    .foregroundStyle(.secondary)
                Label("Backup & Restore", systemImage: "externaldrive")
                    .foregroundStyle(.secondary)
                Label("Tracking (AniList / MAL)", systemImage: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.secondary)
                Label("Local Files", systemImage: "doc.zipper")
                    .foregroundStyle(.secondary)
                Label("Diagnostics", systemImage: "stethoscope")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("More")
        .alert(
            "Sample Library",
            isPresented: Binding(
                get: { viewModel.statusMessage != nil },
                set: { if !$0 { viewModel.dismissStatus() } }
            )
        ) {
            Button("OK", action: viewModel.dismissStatus)
        } message: {
            Text(viewModel.statusMessage ?? "")
        }
    }

    private func triggerImport() {
        Task {
            await viewModel.importSampleLibrary()
        }
    }
}
