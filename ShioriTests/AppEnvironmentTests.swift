import Foundation
import ShioriCore
import Testing
@testable import Shiori

@MainActor
@Suite("AppEnvironment & Settings Store")
struct AppEnvironmentTests {
    @Test("Ships with zero pre-bundled third-party sources")
    func zeroBundledSources() {
        let suiteName = "com.mproyyan.ShioriTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let env = AppEnvironment(settingsStore: UserDefaultsSettingsStore(userDefaults: defaults))
        #expect(env.bundledSourceCount == 0)
    }

    @Test("UserDefaultsSettingsStore returns defaults and persists updates")
    func settingsPersistenceRoundTrip() {
        let suiteName = "com.mproyyan.ShioriTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsSettingsStore(userDefaults: defaults)
        #expect(store.loadSettings() == AppSettings())

        let updated = AppSettings(
            defaultReadingMode: .webtoon,
            libraryDisplayMode: .comfortableGrid,
            downloadsWiFiOnly: false,
            showNSFWExtensions: true,
            storageSafetyReserveBytes: 1_024 * 1_024 * 1_024
        )
        store.saveSettings(updated)

        let reloaded = UserDefaultsSettingsStore(userDefaults: defaults).loadSettings()
        #expect(reloaded == updated)
    }
}
