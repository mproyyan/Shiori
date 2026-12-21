import SwiftUI

/// Adaptive 5-tab root shell with independent `NavigationStack` hierarchies per tab.
struct RootTabView: View {
    @State private var coordinator = NavigationCoordinator()

    var body: some View {
        TabView(selection: $coordinator.selectedTab) {
            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                NavigationStack(path: $coordinator.libraryPath) {
                    TabPlaceholderView(tab: .library)
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.library.accessibilityIdentifier)

            Tab(AppTab.updates.title, systemImage: AppTab.updates.systemImage, value: AppTab.updates) {
                NavigationStack(path: $coordinator.updatesPath) {
                    TabPlaceholderView(tab: .updates)
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.updates.accessibilityIdentifier)

            Tab(AppTab.history.title, systemImage: AppTab.history.systemImage, value: AppTab.history) {
                NavigationStack(path: $coordinator.historyPath) {
                    TabPlaceholderView(tab: .history)
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.history.accessibilityIdentifier)

            Tab(AppTab.browse.title, systemImage: AppTab.browse.systemImage, value: AppTab.browse) {
                NavigationStack(path: $coordinator.browsePath) {
                    TabPlaceholderView(tab: .browse)
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.browse.accessibilityIdentifier)

            Tab(AppTab.more.title, systemImage: AppTab.more.systemImage, value: AppTab.more) {
                NavigationStack(path: $coordinator.morePath) {
                    TabPlaceholderView(tab: .more)
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.more.accessibilityIdentifier)
        }
        .tabViewStyle(.sidebarAdaptable)
        .fullScreenCover(item: $coordinator.activeReaderItem, content: ReaderPlaceholderView.init)
    }
}

#Preview {
    RootTabView()
        .environment(\.appEnvironment, AppEnvironment())
}
