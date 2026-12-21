import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import SwiftUI
import UIKit

/// Extension metadata, controls, changelog, sanitized diagnostic export, and uninstall screen.
struct ExtensionDetailView: View {
    @State private var viewModel: ExtensionDetailViewModel
    private let sourceCookieStore: SourceCookieStore?
    @Environment(\.dismiss) private var dismiss

    init(
        extensionID: String,
        installedRepository: any InstalledExtensionRepository,
        repoRepository: any ExtensionRepoRepository,
        repoService: ExtensionRepoService,
        installer: ExtensionInstaller,
        runtimeManager: JSRuntimeManager,
        storagePaths: ExtensionStoragePaths,
        clientRegistry: SourceClientRegistry? = nil,
        sourceCookieStore: SourceCookieStore? = nil
    ) {
        _viewModel = State(
            initialValue: ExtensionDetailViewModel(
                extensionID: extensionID,
                installedRepository: installedRepository,
                repoRepository: repoRepository,
                repoService: repoService,
                installer: installer,
                runtimeManager: runtimeManager,
                storagePaths: storagePaths,
                clientRegistry: clientRegistry
            )
        )
        self.sourceCookieStore = sourceCookieStore
    }

    var body: some View {
        List {
            if let ext = viewModel.installed {
                headerSection(ext)
                controlsSection(ext)
                metadataSection(ext)

                if let update = viewModel.availableUpdate {
                    Section("Update Available (v\(update.manifest.versionName))") {
                        if !update.manifest.changelog.isEmpty {
                            Text(update.manifest.changelog)
                                .font(.callout)
                        }
                        Button("Update Now") {
                            Task { await viewModel.installUpdate() }
                        }
                        .disabled(viewModel.isWorking || !update.isCompatible)
                    }
                }

                if let changelog = ext.changelog, !changelog.isEmpty {
                    Section("Changelog") {
                        Text(changelog)
                            .font(.callout)
                    }
                }

                logsSection(ext)

                Section {
                    Button("Uninstall Extension", role: .destructive) {
                        viewModel.isShowingUninstallConfirmation = true
                    }
                    .disabled(viewModel.isWorking)
                }
            } else {
                ContentUnavailableView(
                    "Extension Not Found",
                    systemImage: "puzzlepiece.extension",
                    description: Text("This extension is no longer installed.")
                )
            }
        }
        .navigationTitle(viewModel.installed?.name ?? "Extension Detail")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.load()
        }
        .onChange(of: viewModel.didUninstall) { _, uninstalled in
            if uninstalled { dismiss() }
        }
        .confirmationDialog(
            "Uninstall Extension",
            isPresented: $viewModel.isShowingUninstallConfirmation
        ) {
            Button("Uninstall", role: .destructive) {
                Task { await viewModel.uninstall() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if viewModel.libraryMangaCount > 0 {
                Text("You have \(viewModel.libraryMangaCount) library manga from this source. Your manga and reading history will be kept as \"Missing Extension\".")
            } else {
                Text("This will remove the extension bundle from this device.")
            }
        }
        .sheet(isPresented: $viewModel.isShowingWebView) {
            if let base = viewModel.installed?.baseURL,
               let url = URL(string: base),
               let cookieStore = sourceCookieStore {
                ChallengeWebViewSheet(
                    sourceID: viewModel.extensionID,
                    initialURL: url,
                    cookieStore: cookieStore
                ) {
                    Task { await viewModel.load() }
                }
            }
        }
        .alert(
            "Extension",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil || viewModel.statusBanner != nil },
                set: {
                    if !$0 {
                        viewModel.dismissError()
                        viewModel.statusBanner = nil
                    }
                }
            )
        ) {
            Button("OK") {
                viewModel.dismissError()
                viewModel.statusBanner = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? viewModel.statusBanner ?? "")
        }
    }

    private func headerSection(_ ext: InstalledExtension) -> some View {
        Section {
            HStack(spacing: 14) {
                iconView
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(ext.name)
                            .font(.headline)
                        if ext.isNSFW {
                            Text("18+")
                                .font(.caption2.bold())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.red)
                        }
                    }
                    Text(ext.id)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("v\(ext.versionName) (code \(ext.versionCode))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var iconView: some View {
        if let url = viewModel.iconURL,
           let uiImage = UIImage(contentsOfFile: url.path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color.accentColor.opacity(0.12)
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
        }
    }

    private func controlsSection(_ ext: InstalledExtension) -> some View {
        Section("Controls") {
            Toggle(
                "Enabled",
                isOn: Binding(
                    get: { ext.isEnabled },
                    set: { next in Task { await viewModel.setEnabled(next) } }
                )
            )
            .disabled(viewModel.isWorking)

            Button("Clear Source Cookies & Storage") {
                Task { await viewModel.clearSourceData() }
            }
            .disabled(viewModel.isWorking)

            Button("Test Source") {
                Task { await viewModel.testSource() }
            }
            .disabled(viewModel.isWorking || !ext.isEnabled)

            if let base = ext.baseURL, URL(string: base) != nil, sourceCookieStore != nil {
                Button("Open in WebView") {
                    viewModel.isShowingWebView = true
                }
            }
        }
    }

    private func metadataSection(_ ext: InstalledExtension) -> some View {
        Section("Details") {
            LabeledContent("Repository", value: viewModel.repoName ?? "Local / Unmanaged")
            LabeledContent("Language", value: ext.lang.uppercased())
            LabeledContent("API Version", value: ext.apiVersion)
            if !ext.authors.isEmpty {
                LabeledContent("Authors", value: ext.authors.joined(separator: ", "))
            }
            if let baseURL = ext.baseURL {
                LabeledContent("Base URL", value: baseURL)
            }
            LabeledContent("Library Manga", value: "\(viewModel.libraryMangaCount)")
            LabeledContent("Health", value: viewModel.healthStatus.rawValue.capitalized)
        }
    }

    private func logsSection(_ ext: InstalledExtension) -> some View {
        Section("Logs & Diagnostics") {
            Button("Copy Diagnostic Report") {
                let report = viewModel.buildDiagnosticReport()
                UIPasteboard.general.string = report
                viewModel.statusBanner = "Copied redacted diagnostic report."
            }

            if let issue = ext.issueURL,
               let url = URL(string: issue),
               url.scheme?.lowercased() == "https" {
                Link("Report Issue", destination: url)
            }

            if viewModel.persistedLogs.isEmpty && viewModel.runtimeLogs.isEmpty {
                Text("No logs recorded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.persistedLogs.prefix(20)) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("[\(entry.level.uppercased())] \(entry.message)")
                            .font(.caption.monospaced())
                        if let stack = entry.stackTrace, !stack.isEmpty {
                            Text(stack)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(viewModel.runtimeLogs.suffix(20)) { entry in
                    Text("[\(entry.level.rawValue.uppercased())] \(entry.message)")
                        .font(.caption.monospaced())
                }
            }
        }
    }
}
