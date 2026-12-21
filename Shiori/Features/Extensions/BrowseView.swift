import ShioriCore
import ShioriExtensions
import SwiftUI

/// Root view for the Browse tab switching between enabled Sources and Extensions discovery.
struct BrowseView: View {
    @State private var selectedSegment: BrowseSegment = .sources
    @State private var sources: [MangaSource] = []

    let sourceRepository: any SourceRepository
    let installedRepository: any InstalledExtensionRepository
    let repoService: ExtensionRepoService
    let installer: ExtensionInstaller
    let onSelectSource: (String) -> Void
    let onSelectExtension: (String) -> Void
    let onOpenRepos: () -> Void

    var body: some View {
        Group {
            switch selectedSegment {
            case .sources:
                sourcesList
            case .extensions:
                ExtensionsView(
                    installedRepository: installedRepository,
                    repoService: repoService,
                    installer: installer,
                    onSelectInstalled: onSelectExtension,
                    onOpenRepos: onOpenRepos
                )
            }
        }
        .navigationTitle("Browse")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Browse Section", selection: $selectedSegment) {
                    ForEach(BrowseSegment.allCases) { segment in
                        Text(segment.title).tag(segment)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: onOpenRepos) {
                    Label("Repositories", systemImage: "shippingbox")
                }
                .accessibilityIdentifier("browse-repos-button")
            }
        }
        .task {
            do {
                for try await snapshot in sourceRepository.observeSources(includeDisabled: false) {
                    sources = snapshot
                }
            } catch {
                // Keep current list on transient observation errors.
            }
        }
    }

    private var sourcesList: some View {
        List {
            if sources.isEmpty {
                ContentUnavailableView {
                    Label("No Sources Enabled", systemImage: "globe")
                } description: {
                    Text("Add a repository and install extensions to browse online sources.")
                } actions: {
                    Button("Open Extensions") {
                        selectedSegment = .extensions
                    }
                    .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            } else {
                ForEach(sources) { source in
                    Button {
                        onSelectSource(source.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.name)
                                    .font(.body.weight(.medium))
                                Text("\(source.lang.uppercased()) · v\(source.versionName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if source.isNSFW {
                                Text("18+")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(.red)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
    }
}
