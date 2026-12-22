import Foundation

#if canImport(BackgroundTasks) && os(iOS)
import BackgroundTasks

/// Coordinates optional `BGProcessingTask` registration for best-effort background download continuation.
public final class DownloadBackgroundTaskManager: Sendable {
    public static let taskIdentifier = "com.mproyyan.Shiori.downloadProcessing"
    private let coordinator: DownloadCoordinator

    public init(coordinator: DownloadCoordinator) {
        self.coordinator = coordinator
    }

    public func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskIdentifier, using: nil) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handle(processingTask)
        }
    }

    public func scheduleProcessingIfNeeded() {
        let request = BGProcessingTaskRequest(identifier: Self.taskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handle(_ task: BGProcessingTask) {
        let worker = Task {
            await coordinator.start()
            await coordinator.resumeAll()
        }
        task.expirationHandler = {
            worker.cancel()
            Task {
                await self.coordinator.pauseAll(reason: .userPaused)
            }
        }
        Task {
            await worker.value
            task.setTaskCompleted(success: true)
        }
    }
}
#endif
