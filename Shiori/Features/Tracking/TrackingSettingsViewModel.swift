import Foundation
import Observation
import ShioriCore
import ShioriSync

/// ViewModel managing AniList & MyAnimeList connections, OAuth client IDs, conflict policy, and pending queue flush.
@MainActor
@Observable
final class TrackingSettingsViewModel {
    private(set) var accounts: [TrackerAccount] = []
    private(set) var pendingCount = 0
    private(set) var isWorking = false
    var syncSettings: SyncSettings
    var statusMessage: String?
    var errorMessage: String?

    private let trackerRepository: any TrackerRepository
    private let coordinator: TrackerSyncCoordinator
    private let settingsStore: any AppSettingsStore
    private let oauthPresenter = TrackingOAuthPresenter()
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    init(
        trackerRepository: any TrackerRepository,
        coordinator: TrackerSyncCoordinator,
        settingsStore: any AppSettingsStore
    ) {
        self.trackerRepository = trackerRepository
        self.coordinator = coordinator
        self.settingsStore = settingsStore
        self.syncSettings = settingsStore.loadSettings().syncSettings
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            self.pendingCount = (try? await trackerRepository.fetchPendingSyncCount()) ?? 0
            do {
                for try await batch in trackerRepository.observeAccounts() {
                    if Task.isCancelled { break }
                    self.accounts = batch
                }
            } catch {
                if !Task.isCancelled { self.errorMessage = error.localizedDescription }
            }
        }
    }

    func stopObserving() {
        observationTask?.cancel()
        observationTask = nil
    }

    func account(for service: TrackerServiceID) -> TrackerAccount? {
        accounts.first(where: { $0.serviceID == service })
    }

    func saveSettings() {
        var appSettings = settingsStore.loadSettings()
        appSettings.syncSettings = syncSettings
        settingsStore.saveSettings(appSettings)
    }

    func connectAniList() async {
        saveSettings()
        let clientID = syncSettings.anilistClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty, let url = PKCEHelper.anilistAuthorizeURL(clientID: clientID) else {
            errorMessage = TrackerError.clientNotConfigured(.anilist).localizedDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let callback = try await oauthPresenter.authenticate(url: url, callbackScheme: "shiori")
            guard let token = PKCEHelper.extractAniListToken(from: callback) else {
                throw TrackerError.invalidCredentials
            }
            let account = try await coordinator.connectAccount(serviceID: .anilist, token: token)
            statusMessage = "Connected AniList as \(account.username)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func connectMAL() async {
        saveSettings()
        let clientID = syncSettings.malClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let verifier = PKCEHelper.generateCodeVerifier()
        guard !clientID.isEmpty, let url = PKCEHelper.malAuthorizeURL(clientID: clientID, codeVerifier: verifier) else {
            errorMessage = TrackerError.clientNotConfigured(.myanimelist).localizedDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let callback = try await oauthPresenter.authenticate(url: url, callbackScheme: "shiori")
            guard let code = PKCEHelper.extractAuthorizationCode(from: callback),
                  let malClient = try await coordinator.client(for: .myanimelist) as? MALClient else {
                throw TrackerError.invalidCredentials
            }
            let token = try await malClient.exchangeAuthorizationCode(code: code, codeVerifier: verifier)
            let account = try await coordinator.connectAccount(serviceID: .myanimelist, token: token)
            statusMessage = "Connected MyAnimeList as \(account.username)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disconnect(_ service: TrackerServiceID) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await coordinator.disconnectAccount(serviceID: service)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func flushQueue() async {
        isWorking = true
        defer { isWorking = false }
        let synced = await coordinator.flushPendingQueue()
        pendingCount = (try? await trackerRepository.fetchPendingSyncCount()) ?? 0
        statusMessage = synced > 0 ? "Synced \(synced) pending update(s)." : "No pending updates due."
    }

    func dismissError() { errorMessage = nil }
}
