import Foundation

/// Abstraction over persistent non-secret application settings.
public protocol AppSettingsStore: Sendable {
    func loadSettings() -> AppSettings
    func saveSettings(_ settings: AppSettings)
}
