import Testing
@testable import ShioriReader

@Suite("SpreadBuilder")
struct SpreadBuilderTests {
    @Test("Builds single-page items when dual-page is disabled")
    func singlePageMode() {
        let spreads = SpreadBuilder.buildSpreads(pageCount: 4, aspectRatios: [:], dualPageEnabled: false, shiftFirstPage: true)
        #expect(spreads == [.single(pageIndex: 0), .single(pageIndex: 1), .single(pageIndex: 2), .single(pageIndex: 3)])
    }

    @Test("Pairs portrait pages and honors cover page shift")
    func coverShiftAndPairs() {
        let shifted = SpreadBuilder.buildSpreads(pageCount: 6, aspectRatios: [:], dualPageEnabled: true, shiftFirstPage: true)
        #expect(shifted == [
            .single(pageIndex: 0),
            .double(leadingIndex: 1, trailingIndex: 2),
            .double(leadingIndex: 3, trailingIndex: 4),
            .single(pageIndex: 5)
        ])

        let unshifted = SpreadBuilder.buildSpreads(pageCount: 4, aspectRatios: [:], dualPageEnabled: true, shiftFirstPage: false)
        #expect(unshifted == [
            .double(leadingIndex: 0, trailingIndex: 1),
            .double(leadingIndex: 2, trailingIndex: 3)
        ])
    }

    @Test("Keeps wide landscape pages solo automatically")
    func widePageStaysSolo() {
        let ratios: [Int: Double] = [2: 1.5]
        let spreads = SpreadBuilder.buildSpreads(pageCount: 5, aspectRatios: ratios, dualPageEnabled: true, shiftFirstPage: false)
        #expect(spreads == [
            .double(leadingIndex: 0, trailingIndex: 1),
            .single(pageIndex: 2),
            .double(leadingIndex: 3, trailingIndex: 4)
        ])
        #expect(SpreadBuilder.spreadIndex(containing: 4, in: spreads) == 2)
    }
}
