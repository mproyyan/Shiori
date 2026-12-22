import Foundation
import ShioriCore

/// Date-grouped section of newly fetched chapters shown on the Updates tab.
struct UpdateDaySection: Identifiable, Sendable {
    let id: String
    let title: String
    let entries: [UpdateEntry]
}
