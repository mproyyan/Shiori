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

    private struct TaskBox: @unchecked Sendable {
        let task: BGProcessingTask
    }

    private func handle(_ task: BGProcessingTask) {
        let coordinator = self.coordinator
        let box = TaskBox(task: task)
        let worker = Task {
            await coordinator.start()
            await coordinator.resumeAll()
            box.task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = {
            worker.cancel()
            Task {
                await coordinator.pauseAll(reason: .userPaused)
            }
        }
    }
}
#endif
