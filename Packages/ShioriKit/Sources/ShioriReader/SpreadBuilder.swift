import Foundation

/// Groups page indices into single-page or landscape dual-page spreads.
public enum SpreadBuilder {
    /// Wide source images (`width / height > 1.1`) always render solo.
    public static let widePageAspectThreshold: Double = 1.1

    public static func buildSpreads(
        pageCount: Int,
        aspectRatios: [Int: Double],
        dualPageEnabled: Bool,
        shiftFirstPage: Bool
    ) -> [ReaderSpreadItem] {
        guard pageCount > 0 else { return [] }

        guard dualPageEnabled else {
            return (0..<pageCount).map { .single(pageIndex: $0) }
        }

        var items: [ReaderSpreadItem] = []
        var index = 0

        if shiftFirstPage && pageCount > 0 {
            items.append(.single(pageIndex: 0))
            index = 1
        }

        while index < pageCount {
            let currentIsWide = (aspectRatios[index] ?? 0.7) > widePageAspectThreshold
            if currentIsWide || index + 1 >= pageCount {
                items.append(.single(pageIndex: index))
                index += 1
                continue
            }

            let nextIsWide = (aspectRatios[index + 1] ?? 0.7) > widePageAspectThreshold
            if nextIsWide {
                items.append(.single(pageIndex: index))
                index += 1
            } else {
                items.append(.double(leadingIndex: index, trailingIndex: index + 1))
                index += 2
            }
        }

        return items
    }

    /// Finds the spread index containing `pageIndex`.
    public static func spreadIndex(containing pageIndex: Int, in spreads: [ReaderSpreadItem]) -> Int? {
        spreads.firstIndex { $0.pageIndices.contains(pageIndex) }
    }
}
