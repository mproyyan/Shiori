import Foundation
import GRDB

/// Bridges a GRDB `ValueObservation` async sequence into a cancellable `AsyncThrowingStream`.
enum ValueObservationStream {
    static func make<R: ValueReducer>(
        from writer: any DatabaseWriter,
        observation: ValueObservation<R>
    ) -> AsyncThrowingStream<R.Value, Error> where R.Value: Sendable {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await value in observation.values(in: writer) {
                        continuation.yield(value)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
