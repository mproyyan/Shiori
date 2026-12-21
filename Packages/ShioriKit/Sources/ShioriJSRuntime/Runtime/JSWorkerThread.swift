import Foundation

/// Dedicated serial worker thread owning a single `JSVirtualMachine` + `JSContext`.
/// Isolates synchronous JavaScript execution from `@MainActor` and Swift's cooperative thread pool.
final class JSWorkerThread: @unchecked Sendable {
    private let condition = NSCondition()
    private var queue: [@Sendable () -> Void] = []
    private var isStopped = false
    private var hasStarted = false
    private var thread: Thread?

    init(name: String) {
        let newThread = Thread { [weak self] in
            self?.runLoop()
        }
        newThread.name = name
        newThread.qualityOfService = .userInitiated
        self.thread = newThread
    }

    func start() {
        condition.lock()
        defer { condition.unlock() }
        guard !hasStarted, !isStopped else { return }
        hasStarted = true
        thread?.start()
    }

    @discardableResult
    func enqueue(_ work: @escaping @Sendable () -> Void) -> Bool {
        condition.lock()
        defer { condition.unlock() }
        guard !isStopped else { return false }
        queue.append(work)
        condition.signal()
        return true
    }

    func stop() {
        condition.lock()
        isStopped = true
        queue.removeAll(keepingCapacity: false)
        condition.signal()
        thread = nil
        condition.unlock()
    }

    private func runLoop() {
        while true {
            var nextWork: (@Sendable () -> Void)?

            condition.lock()
            while queue.isEmpty && !isStopped {
                condition.wait()
            }
            if isStopped {
                condition.unlock()
                return
            }
            nextWork = queue.removeFirst()
            condition.unlock()

            if let nextWork {
                autoreleasepool {
                    nextWork()
                }
            }
        }
    }
}
