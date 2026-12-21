import Foundation
import ShioriCore

/// Date-grouped section displayed in the History tab (`Today`, `Yesterday`, `Earlier`).
struct HistoryDaySection: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let entries: [HistoryEntry]
}
