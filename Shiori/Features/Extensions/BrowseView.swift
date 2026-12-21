import ShioriCore
import ShioriExtensions
import SwiftUI

/// Root view for the Browse tab switching between enabled Sources and Extensions discovery.
struct BrowseView: View {
    @State private var selectedSegment: BrowseSegment = .sources

    let sourceRepository: any SourceRepository
    let installedRepository: any InstalledExtensionRepository
    let repoService: ExtensionRepoService
    let installer: ExtensionInstaller
    let clientRegistry: SourceClientRegistry
    let onSelectSource: (String) -> Void
    let onSelectExtension: (String) -> Void
    let onOpenRepos: () -> Void
    let onOpenGlobalSearch: () -> Void

    var body: some View {
        Group {
            switch selectedSegment {
            case .sources:
                SourcesListView(
                    sourceRepository: sourceRepository,
                    clientRegistry: clientRegistry,
                    onSelectSource: onSelectSource,
                    onOpenExtensions: { selectedSegment = .extensions }
                )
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
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: onOpenGlobalSearch) {
                    Label("Global Search", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("browse-global-search-button")

                Button(action: onOpenRepos) {
                    Label("Repositories", systemImage: "shippingbox")
                }
                .accessibilityIdentifier("browse-repos-button")
            }
        }
    }
}
