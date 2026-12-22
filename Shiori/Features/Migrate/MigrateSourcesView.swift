import ShioriCore
import SwiftUI

/// Browse → Migrate view listing sources containing library manga, highlighting unmapped Mihon imports first.
struct MigrateSourcesView: View {
    @State private var viewModel: MigrateSourcesViewModel
    let onSelectSource: (String) -> Void

    init(
        migrationRepository: any MigrationRepository,
        onSelectSource: @escaping (String) -> Void
    ) {
        _viewModel = State(
            initialValue: MigrateSourcesViewModel(migrationRepository: migrationRepository)
        )
        self.onSelectSource = onSelectSource
    }

    var body: some View {
        List {
            if viewModel.isLoaded && viewModel.sources.isEmpty {
                ContentUnavailableView(
                    "No Library Manga to Migrate",
                    systemImage: "arrow.left.arrow.right",
                    description: Text("Add manga to your library or import a Mihon .tachibk backup to migrate titles across extensions.")
                )
                .listRowSeparator(.hidden)
            } else {
                if !viewModel.unmappedSources.isEmpty {
                    Section {
                        ForEach(viewModel.unmappedSources) { source in
                            sourceRow(source)
                        }
                    } header: {
                        Text("Unmapped / Disabled Sources")
                    } footer: {
                        Text("Imported Mihon entries and disabled sources appear here until mapped to an installed Shiori extension.")
                    }
                }

                if !viewModel.mappedSources.isEmpty {
                    Section("Library Sources") {
                        ForEach(viewModel.mappedSources) { source in
                            sourceRow(source)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .task { viewModel.startObserving() }
        .onDisappear { viewModel.stopObserving() }
    }

    private func sourceRow(_ source: MigrationSourceSummary) -> some View {
        Button {
            onSelectSource(source.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: source.isUnmapped ? "exclamationmark.triangle.fill" : "shippingbox")
                    .font(.title3)
                    .foregroundStyle(source.isUnmapped ? Color.orange : Color.accentColor)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(source.sourceName)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(source.lang.uppercased())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if source.isUnmapped {
                            Text("Needs Migration")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                }

                Spacer()

                Text("\(source.mangaCount)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("migrate-source-\(source.id)")
    }
}
