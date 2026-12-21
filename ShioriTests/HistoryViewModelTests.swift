import Foundation
import ShioriCore
import Testing
@testable import Shiori

@MainActor
@Suite("HistoryViewModel")
struct HistoryViewModelTests {
    @Test("Groups reading history entries into Today, Yesterday, and Earlier")
    func dayGroupingAndClear() async {
        let repo = InMemoryHistoryRepository()
        let now = Date.now
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let earlier = Calendar.current.date(byAdding: .day, value: -5, to: now)!

        await repo.seed([
            HistoryEntry(id: 1, mangaID: 1, mangaTitle: "Today Series", chapterID: 10, chapterName: "Ch 1", lastReadAt: now),
            HistoryEntry(id: 2, mangaID: 2, mangaTitle: "Yesterday Series", chapterID: 20, chapterName: "Ch 2", lastReadAt: yesterday),
            HistoryEntry(id: 3, mangaID: 3, mangaTitle: "Older Series", chapterID: 30, chapterName: "Ch 3", lastReadAt: earlier)
        ])

        let vm = HistoryViewModel(historyRepository: repo)
        vm.startObserving()
        try? await Task.sleep(for: .milliseconds(50))

        #expect(vm.sections.map(\.title) == ["Today", "Yesterday", "Earlier"])

        await vm.clearAll()
        #expect(await repo.cleared == true)
        vm.stopObserving()
    }
}
