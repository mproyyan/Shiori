import BackgroundTasks
import Foundation
import ShioriCore
import ShioriSync
import UserNotifications

/// Registers and schedules best-effort `BGAppRefreshTask` library updates and grouped notifications.
@MainActor
enum LibraryBackgroundRefreshManager {
    static let taskIdentifier = "com.mproyyan.Shiori.libraryRefresh"

    static func register(
        libraryUpdater: LibraryUpdater,
        settingsStore: any AppSettingsStore
    ) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }

            let work = Task {
                let settings = settingsStore.loadSettings().syncSettings
                let summary = await libraryUpdater.updateLibrary(settings: settings)
                if settings.updateNotificationsEnabled && summary.newChaptersCount > 0 {
                    await postGroupedNotification(
                        mangaCount: summary.updatedMangaCount,
                        newChaptersCount: summary.newChaptersCount
                    )
                }
                refreshTask.setTaskCompleted(success: !summary.wasCancelled)
                scheduleNextRefresh()
            }

            refreshTask.expirationHandler = {
                work.cancel()
            }
        }
    }

    static func scheduleNextRefresh(hoursFromNow: Double = 12) {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: max(1, hoursFromNow) * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func requestNotificationPermissionIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        return granted ?? false
    }

    static func postGroupedNotification(mangaCount: Int, newChaptersCount: Int) async {
        let content = UNMutableNotificationContent()
        content.title = "Shiori Library Updates"
        content.body = "\(mangaCount) manga have \(newChaptersCount) new chapter(s)."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "shiori.library.update.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}
