import Foundation
import ShioriCore

/// Thread-safe `AppSettingsStore` implementation backed by `UserDefaults`.
final class UserDefaultsSettingsStore: AppSettingsStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageKey = "com.mproyyan.Shiori.appSettings.v1"
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults
    }

    func loadSettings() -> AppSettings {
        guard let data = defaults.data(forKey: storageKey),
              let settings = try? decoder.decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func saveSettings(_ settings: AppSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
