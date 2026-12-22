import SwiftUI

/// Multi-row wrapping horizontal layout used for genre tags and chips.
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width.flatMap { $0 > 0 ? $0 : nil } ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for subview in subviews {
            let natural = subview.sizeThatFits(.unspecified)
            let itemSize = CGSize(
                width: min(natural.width, maxWidth),
                height: natural.height
            )

            if currentX > 0 && currentX + itemSize.width > maxWidth {
                maxRowWidth = max(maxRowWidth, currentX - horizontalSpacing)
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            currentX += itemSize.width + horizontalSpacing
            rowHeight = max(rowHeight, itemSize.height)
        }

        if !subviews.isEmpty {
            maxRowWidth = max(maxRowWidth, currentX - horizontalSpacing)
        }

        let resolvedWidth = maxWidth.isFinite ? maxWidth : maxRowWidth
        return CGSize(width: resolvedWidth, height: currentY + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let maxWidth = bounds.width > 0 ? bounds.width : .infinity
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let natural = subview.sizeThatFits(.unspecified)
            let itemWidth = min(natural.width, maxWidth)
            let itemSize = CGSize(width: itemWidth, height: natural.height)

            if currentX > bounds.minX && (currentX - bounds.minX) + itemWidth > maxWidth {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(itemSize)
            )
            currentX += itemWidth + horizontalSpacing
            rowHeight = max(rowHeight, itemSize.height)
        }
    }
}
