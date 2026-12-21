import Foundation
import Observation
import ShioriCore

/// MVVM ViewModel observing, grouping, searching, and deleting reading history records.
@MainActor
@Observable
final class HistoryViewModel {
    private let historyRepository: any HistoryRepository

    var entries: [HistoryEntry] = []
    var searchText: String = ""
    var errorMessage: String?

    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var searchDebounceTask: Task<Void, Never>?

    var sections: [HistoryDaySection] {
        let calendar = Calendar.current
        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var earlier: [HistoryEntry] = []

        for entry in entries {
            if calendar.isDateInToday(entry.lastReadAt) {
                today.append(entry)
            } else if calendar.isDateInYesterday(entry.lastReadAt) {
                yesterday.append(entry)
            } else {
                earlier.append(entry)
            }
        }

        var result: [HistoryDaySection] = []
        if !today.isEmpty {
            result.append(HistoryDaySection(id: "today", title: String(localized: "Today"), entries: today))
        }
        if !yesterday.isEmpty {
            result.append(HistoryDaySection(id: "yesterday", title: String(localized: "Yesterday"), entries: yesterday))
        }
        if !earlier.isEmpty {
            result.append(HistoryDaySection(id: "earlier", title: String(localized: "Earlier"), entries: earlier))
        }
        return result
    }

    var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(historyRepository: any HistoryRepository) {
        self.historyRepository = historyRepository
    }

    func startObserving() {
        restartObservation()
    }

    func stopObserving() {
        observationTask?.cancel()
        searchDebounceTask?.cancel()
    }

    func handleSearchTextChanged() {
        searchDebounceTask?.cancel()
        searchDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            restartObservation()
        }
    }

    func deleteEntry(_ entry: HistoryEntry) async {
        do {
            try await historyRepository.deleteEntry(id: entry.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearAll() async {
        do {
            try await historyRepository.clearAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func restartObservation() {
        observationTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        observationTask = Task {
            do {
                for try await batch in historyRepository.observeHistory(
                    search: query.isEmpty ? nil : query,
                    limit: 200
                ) {
                    guard !Task.isCancelled else { return }
                    entries = batch
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
