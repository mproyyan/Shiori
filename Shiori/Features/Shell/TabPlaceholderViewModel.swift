import Foundation
import Observation

/// ViewModel backing each placeholder tab in the Milestone 0 navigation shell.
@MainActor
@Observable
final class TabPlaceholderViewModel {
    let tab: AppTab

    var title: String { tab.title }
    var systemImage: String { tab.systemImage }

    var emptyTitle: String {
        switch tab {
        case .library: String(localized: "Your library is empty")
        case .updates: String(localized: "No chapter updates yet")
        case .history: String(localized: "No reading history yet")
        case .browse: String(localized: "No sources installed")
        case .more: String(localized: "Settings & tools")
        }
    }

    var emptyDescription: String {
        switch tab {
        case .library:
            String(localized: "Local library management arrives in Milestone 1.")
        case .updates:
            String(localized: "Automatic chapter update checks arrive in Milestone 7.")
        case .history:
            String(localized: "Reading session history arrives in Milestone 1.")
        case .browse:
            String(localized: "Shiori ships with zero bundled sources. Extensions arrive in Milestones 4–6.")
        case .more:
            String(localized: "Categories, downloads, backups, local files, and diagnostics will live here.")
        }
    }

    init(tab: AppTab) {
        self.tab = tab
    }
}
