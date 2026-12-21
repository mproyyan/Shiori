import ShioriCore
import ShioriExtensions
import SwiftUI

/// Extensions discovery list grouping Updates Available, Installed, and Available by language.
struct ExtensionsView: View {
    @State private var viewModel: ExtensionsViewModel
    let onSelectInstalled: (String) -> Void
    let onOpenRepos: () -> Void

    init(
        installedRepository: any InstalledExtensionRepository,
        repoService: ExtensionRepoService,
        installer: ExtensionInstaller,
        onSelectInstalled: @escaping (String) -> Void,
        onOpenRepos: @escaping () -> Void
    ) {
        _viewModel = State(
            initialValue: ExtensionsViewModel(
                installedRepository: installedRepository,
                repoService: repoService,
                installer: installer
            )
        )
        self.onSelectInstalled = onSelectInstalled
        self.onOpenRepos = onOpenRepos
    }

    var body: some View {
        List {
            filterSection

            if !viewModel.updatesAvailable.isEmpty {
                Section {
                    ForEach(viewModel.updatesAvailable) { pair in
                        catalogRow(pair.catalog, actionTitle: "Update")
                    }
                } header: {
                    HStack {
                        Text("Updates Available")
                        Spacer()
                        Button("Update All") {
                            Task { await viewModel.updateAll() }
                        }
                        .font(.caption.bold())
                        .textCase(nil)
                    }
                }
            }

            if !viewModel.filteredInstalled.isEmpty {
                Section("Installed") {
                    ForEach(viewModel.filteredInstalled) { ext in
                        Button {
                            onSelectInstalled(ext.id)
                        } label: {
                            installedRow(ext)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }

            ForEach(viewModel.availableByLanguage) { group in
                Section(group.lang.uppercased()) {
                    ForEach(group.items) { item in
                        catalogRow(item, actionTitle: "Install")
                    }
                }
            }

            if viewModel.updatesAvailable.isEmpty
                && viewModel.filteredInstalled.isEmpty
                && viewModel.availableByLanguage.isEmpty {
                ContentUnavailableView {
                    Label("No Extensions Found", systemImage: "puzzlepiece.extension")
                } description: {
                    Text("Add an extension repository or adjust your filters to discover extensions.")
                } actions: {
                    Button("Manage Repositories", action: onOpenRepos)
                        .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "Search extensions")
        .refreshable {
            await viewModel.refreshCatalog()
        }
        .task {
            viewModel.startObserving()
            await viewModel.loadCachedCatalog()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
        .alert(
            "Extension Error",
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

    private var filterSection: some View {
        Section {
            Picker("Status", selection: $viewModel.statusFilter) {
                ForEach(ExtensionStatusFilter.allCases) { status in
                    Text(status.title).tag(status)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Show NSFW", isOn: $viewModel.showNSFW)
                .accessibilityIdentifier("show-nsfw-toggle")

            if !viewModel.availableLanguages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(viewModel.availableLanguages, id: \.self) { lang in
                            let selected = viewModel.selectedLanguages.contains(lang)
                            Button {
                                if selected {
                                    viewModel.selectedLanguages.remove(lang)
                                } else {
                                    viewModel.selectedLanguages.insert(lang)
                                }
                            } label: {
                                Text(lang.uppercased())
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(selected ? Color.accentColor : Color.secondary.opacity(0.18), in: Capsule())
                                    .foregroundStyle(selected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func installedRow(_ ext: InstalledExtension) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "puzzlepiece.extension.fill")
                .foregroundStyle(ext.isEnabled ? Color.accentColor : .secondary)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(ext.name)
                        .font(.body.weight(.medium))
                    if ext.isNSFW {
                        nsfwBadge
                    }
                }
                Text("\(ext.lang.uppercased()) · v\(ext.versionName)\(ext.isEnabled ? "" : " · Disabled")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func catalogRow(_ item: CatalogExtensionItem, actionTitle: String) -> some View {
        let isBusy = viewModel.busyExtensionIDs.contains(item.manifest.id)
        return HStack(spacing: 12) {
            Image(systemName: "puzzlepiece.extension")
                .foregroundStyle(item.isCompatible ? Color.accentColor : .orange)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.manifest.name)
                        .font(.body.weight(.medium))
                    if item.manifest.nsfw {
                        nsfwBadge
                    }
                }
                Text("v\(item.manifest.versionName) · \(item.repoName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !item.isCompatible {
                    Text(item.incompatibilityReason ?? "Incompatible")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()

            if isBusy {
                ProgressView()
            } else {
                Button(actionTitle) {
                    Task { await viewModel.installOrUpdate(item) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!item.isCompatible)
            }
        }
    }

    private var nsfwBadge: some View {
        Text("18+")
            .font(.caption2.bold())
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
            .foregroundStyle(.red)
    }
}
