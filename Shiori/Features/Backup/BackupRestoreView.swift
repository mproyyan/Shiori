import ShioriCore
import ShioriSync
import SwiftUI
import UniformTypeIdentifiers

/// Backup & Restore screen supporting `.shioribk`, portable JSON, and Mihon `.tachibk` compatibility imports.
struct BackupRestoreView: View {
    @State private var viewModel: BackupRestoreViewModel
    @State private var isShowingImporter = false

    init(
        backupService: BackupService,
        settingsStore: any AppSettingsStore
    ) {
        _viewModel = State(
            initialValue: BackupRestoreViewModel(
                backupService: backupService,
                settingsStore: settingsStore
            )
        )
    }

    var body: some View {
        List {
            Section("Create Backup (.shioribk)") {
                Toggle("Library Manga", isOn: $viewModel.options.includeManga)
                Toggle("Chapters", isOn: $viewModel.options.includeChapters)
                Toggle("Categories", isOn: $viewModel.options.includeCategories)
                Toggle("Reading History", isOn: $viewModel.options.includeHistory)
                Toggle("Tracker Bindings", isOn: $viewModel.options.includeTracking)
                Toggle("Extension Repos (URLs only)", isOn: $viewModel.options.includeExtensionRepos)
                Toggle("App Settings", isOn: $viewModel.options.includeSettings)

                Button("Create Backup") {
                    Task { await viewModel.createShioriBackup() }
                }
                .disabled(viewModel.isWorking)

                Button("Export Portable JSON") {
                    Task { await viewModel.exportPortableJSON() }
                }
                .disabled(viewModel.isWorking)

                if let url = viewModel.exportedFileURL {
                    ShareLink(item: url) {
                        Label("Share \(url.lastPathComponent)", systemImage: "square.and.arrow.up")
                    }
                }
            }

            Section("Restore / Import (.shioribk, .tachibk, .json)") {
                Button("Choose Backup File") {
                    isShowingImporter = true
                }
                .disabled(viewModel.isWorking)

                Text("OAuth tokens and source cookies are never included in backups.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Automatic Local Backups") {
                Picker("Frequency", selection: $viewModel.syncSettings.autoBackupFrequency) {
                    ForEach(AutoBackupFrequency.allCases) { freq in
                        Text(freq.displayName).tag(freq)
                    }
                }
                .onChange(of: viewModel.syncSettings.autoBackupFrequency) { _, _ in
                    viewModel.saveAutoBackupSettings()
                }

                Stepper(
                    "Keep Last \(viewModel.syncSettings.autoBackupRetentionCount)",
                    value: $viewModel.syncSettings.autoBackupRetentionCount,
                    in: 1...20
                )
                .onChange(of: viewModel.syncSettings.autoBackupRetentionCount) { _, _ in
                    viewModel.saveAutoBackupSettings()
                }

                Button("Run Auto-Backup Now") {
                    Task { await viewModel.runAutoBackupNow() }
                }
                .disabled(viewModel.isWorking)
            }

            if let report = viewModel.lastReport {
                Section("Last Import Summary") {
                    LabeledContent("Format", value: report.format.rawValue)
                    LabeledContent("Manga", value: "\(report.importedManga)")
                    LabeledContent("Chapters", value: "\(report.importedChapters)")
                    LabeledContent("Categories", value: "\(report.importedCategories)")
                    LabeledContent("History", value: "\(report.importedHistory)")
                    LabeledContent("Trackers", value: "\(report.importedTrackers)")
                    if !report.unmappedSources.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Unmapped Mihon Sources (\(report.unmappedSources.count))")
                                .font(.caption.bold())
                            ForEach(report.unmappedSources, id: \.self) { src in
                                Text("• \(src)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Backup & Restore")
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.data, .json, .gzip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let didStart = url.startAccessingSecurityScopedResource()
                defer { if didStart { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    Task { await viewModel.loadImportFile(data: data) }
                }
            case .failure(let error):
                viewModel.errorMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.previewSummary != nil },
            set: { if !$0 { viewModel.cancelRestorePreview() } }
        )) {
            if let summary = viewModel.previewSummary {
                previewSheet(summary)
            }
        }
        .alert(
            "Backup",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil || viewModel.statusMessage != nil },
                set: {
                    if !$0 {
                        viewModel.dismissError()
                        viewModel.statusMessage = nil
                    }
                }
            )
        ) {
            Button("OK") {
                viewModel.dismissError()
                viewModel.statusMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? viewModel.statusMessage ?? "")
        }
    }

    private func previewSheet(_ summary: BackupPreviewSummary) -> some View {
        NavigationStack {
            List {
                Section("Backup Preview") {
                    LabeledContent("Format", value: summary.format.rawValue)
                    LabeledContent("Manga", value: "\(summary.mangaCount)")
                    LabeledContent("Chapters", value: "\(summary.chapterCount)")
                    LabeledContent("Categories", value: "\(summary.categoryCount)")
                    LabeledContent("History", value: "\(summary.historyCount)")
                    LabeledContent("Trackers", value: "\(summary.trackingCount)")
                    LabeledContent("Extension Repos", value: "\(summary.repoCount)")
                }

                Section("Restore Mode") {
                    Picker("Mode", selection: $viewModel.restoreMode) {
                        ForEach(BackupRestoreMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if !summary.unmappedSources.isEmpty {
                    Section("Unmapped Sources") {
                        ForEach(summary.unmappedSources, id: \.self) { src in
                            Text(src).font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Confirm Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { viewModel.cancelRestorePreview() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Restore") {
                        Task { await viewModel.confirmRestore() }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
