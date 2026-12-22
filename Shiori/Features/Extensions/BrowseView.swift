import ShioriCore
import ShioriExtensions
import SwiftUI

/// Root view for the Browse tab switching between Sources, Extensions discovery, and Source Migration.
struct BrowseView: View {
    @State private var selectedSegment: BrowseSegment = .sources

    let sourceRepository: any SourceRepository
    let mangaRepository: any MangaRepository
    let installedRepository: any InstalledExtensionRepository
    let migrationRepository: any MigrationRepository
    let repoService: ExtensionRepoService
    let installer: ExtensionInstaller
    let clientRegistry: SourceClientRegistry
    let cookieStore: SourceCookieStore
    let onSelectSource: (String) -> Void
    let onSelectManga: (Int64) -> Void
    let onSelectExtension: (String) -> Void
    let onSelectMigrateSource: (String) -> Void
    let onOpenRepos: () -> Void
    let onOpenGlobalSearch: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("Browse Section", selection: $selectedSegment) {
                ForEach(BrowseSegment.allCases) { segment in
                    Text(segment.title).tag(segment)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            Group {
                switch selectedSegment {
                case .sources:
                    SourcesListView(
                        sourceRepository: sourceRepository,
                        mangaRepository: mangaRepository,
                        clientRegistry: clientRegistry,
                        cookieStore: cookieStore,
                        onSelectSource: onSelectSource,
                        onSelectManga: onSelectManga,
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
                case .migrate:
                    MigrateSourcesView(
                        migrationRepository: migrationRepository,
                        onSelectSource: onSelectMigrateSource
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Browse")
        .toolbar {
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
