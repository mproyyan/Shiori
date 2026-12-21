import ShioriCore
import ShioriExtensions
import SwiftUI

/// Lists enabled online sources grouped by language with pinned favorites and health badges.
struct SourcesListView: View {
    @State private var viewModel: SourcesListViewModel
    let onSelectSource: (String) -> Void
    let onOpenExtensions: () -> Void

    init(
        sourceRepository: any SourceRepository,
        clientRegistry: SourceClientRegistry,
        onSelectSource: @escaping (String) -> Void,
        onOpenExtensions: @escaping () -> Void
    ) {
        _viewModel = State(
            initialValue: SourcesListViewModel(
                sourceRepository: sourceRepository,
                clientRegistry: clientRegistry
            )
        )
        self.onSelectSource = onSelectSource
        self.onOpenExtensions = onOpenExtensions
    }

    var body: some View {
        List {
            if viewModel.onlineSources.isEmpty {
                ContentUnavailableView {
                    Label("No Sources Enabled", systemImage: "globe")
                } description: {
                    Text("Add a repository and install extensions to browse online manga.")
                } actions: {
                    Button("Open Extensions", action: onOpenExtensions)
                        .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            } else {
                if !viewModel.pinnedSources.isEmpty {
                    Section("Pinned") {
                        ForEach(viewModel.pinnedSources) { source in
                            sourceRow(source)
                        }
                    }
                }

                ForEach(viewModel.groupedByLanguage) { group in
                    Section(group.lang.uppercased()) {
                        ForEach(group.sources) { source in
                            sourceRow(source)
                        }
                    }
                }
            }
        }
        .refreshable {
            await viewModel.refreshHealth()
        }
        .task {
            viewModel.startObserving()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
    }

    private func sourceRow(_ source: MangaSource) -> some View {
        Button {
            onSelectSource(source.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(source.name)
                            .font(.body.weight(.medium))
                        healthBadge(viewModel.healthBySourceID[source.id] ?? .unknown)
                    }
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
        .swipeActions(edge: .leading) {
            Button {
                Task { await viewModel.togglePinned(source) }
            } label: {
                Label(
                    source.isPinned ? "Unpin" : "Pin",
                    systemImage: source.isPinned ? "pin.slash" : "pin"
                )
            }
            .tint(.orange)
        }
    }

    @ViewBuilder
    private func healthBadge(_ status: SourceHealthStatus) -> some View {
        switch status {
        case .unknown:
            EmptyView()
        case .healthy:
            Circle().fill(.green).frame(width: 8, height: 8)
                .accessibilityLabel("Healthy")
        case .degraded:
            Circle().fill(.yellow).frame(width: 8, height: 8)
                .accessibilityLabel("Degraded")
        case .challengeRequired:
            Image(systemName: "shield.lefthalf.filled")
                .font(.caption2)
                .foregroundStyle(.orange)
                .accessibilityLabel("Verification Required")
        case .unreachable:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
                .accessibilityLabel("Unreachable")
        }
    }
}
