import ShioriCore
import ShioriSync
import SwiftUI

/// Settings screen connecting AniList, MyAnimeList, Kitsu, and MangaUpdates accounts and managing sync conflict policy.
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
                                switch service {
                                case .anilist:
                                    Task { await viewModel.connectAniList() }
                                case .myanimelist:
                                    Task { await viewModel.connectMAL() }
                                case .kitsu, .mangaupdates:
                                    viewModel.beginCredentialLogin(for: service)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(viewModel.isWorking)
                            .accessibilityIdentifier("tracker-connect-\(service.rawValue)")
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
        .sheet(item: $viewModel.credentialLoginService) { service in
            NavigationStack {
                Form {
                    Section {
                        TextField(
                            service == .kitsu ? "Email or Username" : "Username",
                            text: $viewModel.loginUsername
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("tracker-login-username")

                        SecureField("Password", text: $viewModel.loginPassword)
                            .accessibilityIdentifier("tracker-login-password")
                    } footer: {
                        Text("Your credentials are used once to request a session token stored in the iOS Keychain and are never saved in backups.")
                    }

                    if let loginError = viewModel.loginErrorMessage {
                        Section {
                            Text(loginError)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .navigationTitle("Sign in to \(service.displayName)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            viewModel.cancelCredentialLogin()
                        }
                        .disabled(viewModel.isWorking)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sign In") {
                            Task { await viewModel.submitCredentialLogin() }
                        }
                        .disabled(viewModel.isWorking)
                        .accessibilityIdentifier("tracker-login-submit")
                    }
                }
            }
            .interactiveDismissDisabled(viewModel.isWorking)
        }
        .alert(
            "Tracking",
            isPresented: Binding(
                get: { viewModel.credentialLoginService == nil && (viewModel.errorMessage != nil || viewModel.statusMessage != nil) },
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
