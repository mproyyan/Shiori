import Observation
import SwiftUI

/// Scene-owned MVVM coordinator managing selected tab, per-tab stacks, and reader presentation.
@MainActor
@Observable
final class NavigationCoordinator {
    var selectedTab: AppTab
    var libraryPath: [AppRoute] = []
    var updatesPath: [AppRoute] = []
    var historyPath: [AppRoute] = []
    var browsePath: [AppRoute] = []
    var morePath: [AppRoute] = []
    var activeReaderItem: ReaderPresentationItem?

    init(initialTab: AppTab = .library) {
        self.selectedTab = initialTab
    }

    func path(for tab: AppTab) -> [AppRoute] {
        switch tab {
        case .library: libraryPath
        case .updates: updatesPath
        case .history: historyPath
        case .browse: browsePath
        case .more: morePath
        }
    }

    func push(_ route: AppRoute, in tab: AppTab? = nil) {
        let target = tab ?? selectedTab
        switch target {
        case .library: libraryPath.append(route)
        case .updates: updatesPath.append(route)
        case .history: historyPath.append(route)
        case .browse: browsePath.append(route)
        case .more: morePath.append(route)
        }
    }

    func pop(in tab: AppTab? = nil) {
        let target = tab ?? selectedTab
        switch target {
        case .library: _ = libraryPath.popLast()
        case .updates: _ = updatesPath.popLast()
        case .history: _ = historyPath.popLast()
        case .browse: _ = browsePath.popLast()
        case .more: _ = morePath.popLast()
        }
    }

    func popToRoot(in tab: AppTab? = nil) {
        let target = tab ?? selectedTab
        switch target {
        case .library: libraryPath.removeAll()
        case .updates: updatesPath.removeAll()
        case .history: historyPath.removeAll()
        case .browse: browsePath.removeAll()
        case .more: morePath.removeAll()
        }
    }

    func openReader(mangaID: Int64, chapterID: Int64, initialPage: Int? = nil) {
        activeReaderItem = ReaderPresentationItem(
            mangaID: mangaID,
            chapterID: chapterID,
            initialPage: initialPage
        )
    }

    func dismissReader() {
        activeReaderItem = nil
    }
}
