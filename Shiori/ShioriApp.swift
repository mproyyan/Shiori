import SwiftUI

@main
struct ShioriApp: App {
    @State private var appEnvironment = AppEnvironment.makeLive()

    var body: some Scene {
        WindowGroup {
            if let errorMessage = appEnvironment.databaseInitError {
                DatabaseRecoveryView(message: errorMessage, onRetry: retryDatabaseOpen)
            } else {
                RootTabView()
                    .environment(\.appEnvironment, appEnvironment)
            }
        }
    }

    private func retryDatabaseOpen() {
        appEnvironment = AppEnvironment.makeLive()
    }
}
