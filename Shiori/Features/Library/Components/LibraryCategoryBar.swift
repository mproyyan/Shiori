import ShioriCore
import ShioriUI
import SwiftUI

/// Horizontal scrolling category filter chip bar for the Library screen.
struct LibraryCategoryBar: View {
    let categories: [ShioriCore.Category]
    let selectedCategoryID: Int64?
    let onSelect: (Int64?) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DesignTokens.Spacing.small) {
                chipButton(title: String(localized: "All"), isSelected: selectedCategoryID == nil) {
                    onSelect(nil)
                }

                ForEach(categories) { category in
                    chipButton(title: category.name, isSelected: selectedCategoryID == category.id) {
                        onSelect(category.id)
                    }
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.xSmall)
        }
        .scrollIndicators(.hidden)
    }

    private func chipButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .bold(isSelected)
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.vertical, DesignTokens.Spacing.small)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(
                    isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                    in: .capsule
                )
        }
        .buttonStyle(.plain)
        .frame(minHeight: DesignTokens.Layout.minimumTapTarget)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
