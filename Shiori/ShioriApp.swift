import SwiftUI

@main
struct ShioriApp: App {
    @State private var appEnvironment = AppEnvironment.makeLive()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            if let errorMessage = appEnvironment.databaseInitError {
                DatabaseRecoveryView(message: errorMessage, onRetry: retryDatabaseOpen)
            } else {
                RootTabView()
                    .environment(\.appEnvironment, appEnvironment)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                appEnvironment.performBackgroundMaintenanceIfNeeded()
            }
        }
    }

    private func retryDatabaseOpen() {
        appEnvironment = AppEnvironment.makeLive()
    }
}
