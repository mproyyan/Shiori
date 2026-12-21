import Foundation
import Observation
import ShioriCore

/// Root dependency container injected via SwiftUI environment.
@MainActor
@Observable
final class AppEnvironment {
    let settingsStore: any AppSettingsStore
    /// Invariant: Shiori ships with zero pre-bundled third-party content sources.
    let bundledSourceCount: Int

    init(
        settingsStore: any AppSettingsStore = UserDefaultsSettingsStore(),
        bundledSourceCount: Int = 0
    ) {
        self.settingsStore = settingsStore
        self.bundledSourceCount = bundledSourceCount
    }
}
