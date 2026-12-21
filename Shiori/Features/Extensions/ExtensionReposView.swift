import ShioriCore
import ShioriExtensions
import SwiftUI

/// Management screen for adding, refreshing, inspecting, and removing extension repositories.
struct ExtensionReposView: View {
    @State private var viewModel: ExtensionReposViewModel

    init(
        repoRepository: any ExtensionRepoRepository,
        repoService: ExtensionRepoService,
        installer: ExtensionInstaller
    ) {
        _viewModel = State(
            initialValue: ExtensionReposViewModel(
                repoRepository: repoRepository,
                repoService: repoService,
                installer: installer
            )
        )
    }

    var body: some View {
        List {
            if viewModel.repos.isEmpty {
                ContentUnavailableView(
                    "No Extension Repositories",
                    systemImage: "shippingbox",
                    description: Text("Add a trusted HTTPS index.min.json repository URL to discover extensions.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.repos) { repo in
                    repoRow(repo)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                viewModel.repoPendingRemoval = repo
                            } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .navigationTitle("Extension Repositories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    viewModel.isShowingAddSheet = true
                } label: {
                    Label("Add Repository", systemImage: "plus")
                }
                .accessibilityIdentifier("add-repo-button")
            }
        }
        .refreshable {
            await viewModel.refreshAll()
        }
        .task {
            viewModel.startObserving()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
        .sheet(isPresented: $viewModel.isShowingAddSheet) {
            addRepoSheet
        }
        .confirmationDialog(
            "Remove Repository",
            isPresented: Binding(
                get: { viewModel.repoPendingRemoval != nil },
                set: { if !$0 { viewModel.repoPendingRemoval = nil } }
            ),
            presenting: viewModel.repoPendingRemoval
        ) { repo in
            Button("Keep Installed Extensions") {
                Task { await viewModel.removeRepository(repo, uninstallExtensions: false) }
            }
            Button("Remove & Uninstall Extensions", role: .destructive) {
                Task { await viewModel.removeRepository(repo, uninstallExtensions: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { repo in
            Text("Choose whether to keep extensions installed from \(repo.name ?? repo.url) or uninstall them.")
        }
        .alert(
            "Repository Error",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.dismissError() } }
            )
        ) {
            Button("OK", action: viewModel.dismissError)
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private func repoRow(_ repo: ExtensionRepo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(repo.name ?? "Unnamed Repository")
                    .font(.headline)
                Spacer()
                Text("\(repo.extensionCount)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
            Text(repo.url)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 8) {
                if let fetched = repo.lastFetchedAt {
                    Text("Updated \(fetched.formatted(.relative(presentation: .named)))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let lastError = repo.lastError, !lastError.isEmpty {
                    Label("Error", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var addRepoSheet: some View {
        NavigationStack {
            Form {
                Section("Repository Index URL") {
                    TextField("https://example.com/index.min.json", text: $viewModel.newRepoURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("repo-url-field")

                    Button("Use Shiori Official Extensions") {
                        viewModel.newRepoURL = ExtensionDefaults.officialRepositoryURL
                    }
                    .accessibilityIdentifier("use-official-repo-button")
                }

                Section {
                    Text("Third-party repositories host JavaScript extensions that execute inside Shiori's runtime sandbox. Shiori ships with zero pre-bundled sources.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add Repository")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.isShowingAddSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task { await viewModel.requestAddRepository() }
                    }
                    .disabled(viewModel.isWorking || viewModel.newRepoURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("confirm-add-repo-button")
                }
            }
            .alert(
                "Third-Party Extension Warning",
                isPresented: $viewModel.isShowingTrustConfirmation
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Trust & Add") {
                    Task { await viewModel.confirmAddRepository() }
                }
            } message: {
                Text("Third-party extensions run JavaScript code and are not audited by Shiori. Only add repositories you trust.")
            }
        }
        .presentationDetents([.medium])
    }
}
