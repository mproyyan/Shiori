import ShioriCore
import ShioriSync
import SwiftUI

/// Settings screen connecting AniList and MyAnimeList accounts and managing sync conflict policy.
struct TrackingSettingsView: View {
    @State private var viewModel: TrackingSettingsViewModel

    init(
        trackerRepository: any TrackerRepository,
        coordinator: TrackerSyncCoordinator,
        settingsStore: any AppSettingsStore
    ) {
        _viewModel = State(
            initialValue: TrackingSettingsViewModel(
                trackerRepository: trackerRepository,
                coordinator: coordinator,
                settingsStore: settingsStore
            )
        )
    }

    var body: some View {
        List {
            Section("Connected Trackers") {
                ForEach(TrackerServiceID.allCases) { service in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(service.displayName)
                                .font(.body.weight(.medium))
                            if let account = viewModel.account(for: service) {
                                Text("Connected as \(account.username)")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            } else {
                                Text("Not connected")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if viewModel.account(for: service) != nil {
                            Button("Disconnect", role: .destructive) {
                                Task { await viewModel.disconnect(service) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button("Connect") {
                                Task {
                                    if service == .anilist {
                                        await viewModel.connectAniList()
                                    } else {
                                        await viewModel.connectMAL()
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(viewModel.isWorking)
                        }
                    }
                }
            }

            Section("OAuth2 Client IDs") {
                TextField("AniList Client ID", text: $viewModel.syncSettings.anilistClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("MyAnimeList Client ID", text: $viewModel.syncSettings.malClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save Client IDs") {
                    viewModel.saveSettings()
                    viewModel.statusMessage = "Saved OAuth client IDs."
                }
            }

            Section("Sync Policy") {
                Picker("Progress Conflicts", selection: $viewModel.syncSettings.trackerConflictPolicy) {
                    ForEach(TrackerConflictPolicy.allCases) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                .onChange(of: viewModel.syncSettings.trackerConflictPolicy) { _, _ in
                    viewModel.saveSettings()
                }

                LabeledContent("Pending Offline Pushes", value: "\(viewModel.pendingCount)")
                Button("Sync Pending Now") {
                    Task { await viewModel.flushQueue() }
                }
                .disabled(viewModel.isWorking)
            }
        }
        .navigationTitle("Tracking")
        .task { viewModel.startObserving() }
        .onDisappear { viewModel.stopObserving() }
        .alert(
            "Tracking",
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
}
