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

                Button {
                    onNavigate(.duplicateFinder)
                } label: {
                    Label("Duplicate Finder", systemImage: "doc.on.doc")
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

            Section("Data & Sync") {
                Button {
                    onNavigate(.downloadQueue)
                } label: {
                    Label("Downloads", systemImage: "arrow.down.circle")
                        .foregroundStyle(.primary)
                }

                Button {
                    onNavigate(.downloadStorage)
                } label: {
                    Label("Download Storage", systemImage: "internaldrive")
                        .foregroundStyle(.primary)
                }

                Button {
                    onNavigate(.backupSettings)
                } label: {
                    Label("Backup & Restore", systemImage: "externaldrive")
                        .foregroundStyle(.primary)
                }

                Button {
                    onNavigate(.trackingSettings)
                } label: {
                    Label("Tracking", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.primary)
                }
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
