import Testing
@testable import ShioriCore
@testable import ShioriReader

@Suite("ChapterNavigator")
struct ChapterNavigatorTests {
    @Test("Resolves next/previous chapters and flags missing chapter gaps")
    func transitionsAndGapWarning() {
        let ch1 = Chapter(id: 1, mangaID: 1, url: "/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0)
        let ch2 = Chapter(id: 2, mangaID: 1, url: "/2", name: "Ch 2", chapterNumber: 2, sourceOrder: 1)
        let ch4 = Chapter(id: 4, mangaID: 1, url: "/4", name: "Ch 4", chapterNumber: 4, sourceOrder: 2)
        let list = [ch4, ch1, ch2]

        let nextFrom1 = ChapterNavigator.nextTransition(from: ch1, in: list)
        #expect(nextFrom1.targetChapter?.id == 2)
        #expect(nextFrom1.missingChapterWarning == nil)

        let nextFrom2 = ChapterNavigator.nextTransition(from: ch2, in: list)
        #expect(nextFrom2.targetChapter?.id == 4)
        #expect(nextFrom2.missingChapterWarning == "Jump: Ch. 2 → Ch. 4")

        let prevFrom4 = ChapterNavigator.previousTransition(from: ch4, in: list)
        #expect(prevFrom4.targetChapter?.id == 2)
        #expect(prevFrom4.missingChapterWarning == "Jump: Ch. 2 → Ch. 4")

        let end = ChapterNavigator.nextTransition(from: ch4, in: list)
        #expect(end.targetChapter == nil)

        let start = ChapterNavigator.previousTransition(from: ch1, in: list)
        #expect(start.targetChapter == nil)
    }

    @Test("Handles fractional and unnumbered (-1.0) chapters without false gap warnings")
    func fractionalAndUnnumbered() {
        let ch1 = Chapter(id: 1, mangaID: 1, url: "/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0)
        let ch1_5 = Chapter(id: 2, mangaID: 1, url: "/1.5", name: "Ch 1.5", chapterNumber: 1.5, sourceOrder: 1)
        let extra = Chapter(id: 3, mangaID: 1, url: "/extra", name: "Extra", chapterNumber: -1, sourceOrder: 2)

        let next1 = ChapterNavigator.nextTransition(from: ch1, in: [ch1, ch1_5, extra])
        #expect(next1.targetChapter?.id == 2)
        #expect(next1.missingChapterWarning == nil)

        let nextExtra = ChapterNavigator.nextTransition(from: ch1_5, in: [ch1, ch1_5, extra])
        #expect(nextExtra.targetChapter?.id == 3)
        #expect(nextExtra.missingChapterWarning == nil)
    }
}
