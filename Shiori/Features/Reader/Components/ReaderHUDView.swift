import ShioriCore
import ShioriReader
import ShioriUI
import SwiftUI

/// Minimal top and bottom overlay controls shown when the user toggles the reader HUD.
struct ReaderHUDView: View {
    @Bindable var viewModel: ReaderViewModel
    let onClose: () -> Void

    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        VStack {
            topBar
            Spacer()
            bottomBar
        }
        .onAppear {
            scrubValue = Double(viewModel.currentPageIndex)
        }
        .onChange(of: viewModel.currentPageIndex) {
            if !isScrubbing {
                scrubValue = Double(viewModel.currentPageIndex)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Button("Close", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)

            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.manga?.title ?? String(localized: "Reader"))
                    .font(.headline)
                    .lineLimit(1)
                if let chapter = viewModel.currentChapter {
                    Text(chapter.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Button(
                viewModel.isCurrentChapterBookmarked ? "Remove Bookmark" : "Bookmark Chapter",
                systemImage: viewModel.isCurrentChapterBookmarked ? "bookmark.fill" : "bookmark",
                action: toggleBookmark
            )
            .labelStyle(.iconOnly)
            .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)

            Button("Reader Settings", systemImage: "gearshape", action: openSettings)
                .labelStyle(.iconOnly)
                .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)
        }
        .padding(.horizontal, DesignTokens.Spacing.medium)
        .padding(.vertical, DesignTokens.Spacing.small)
        .background(.ultraThinMaterial)
    }

    private var bottomBar: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            HStack(spacing: DesignTokens.Spacing.small) {
                Button("Previous Chapter", systemImage: "chevron.backward.to.line", action: goPrevious)
                    .labelStyle(.iconOnly)
                    .disabled(viewModel.previousTransition?.targetChapter == nil)
                    .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)

                if viewModel.pages.count > 1 {
                    Slider(
                        value: $scrubValue,
                        in: 0...Double(viewModel.pages.count - 1),
                        step: 1
                    ) { editing in
                        isScrubbing = editing
                        if !editing {
                            viewModel.jumpToPage(Int(scrubValue.rounded()))
                        }
                    }
                    .environment(
                        \.layoutDirection,
                        viewModel.effectiveReadingMode == .rightToLeft ? .rightToLeft : .leftToRight
                    )
                    .accessibilityLabel("Page scrubber")
                } else {
                    Spacer()
                }

                Button("Next Chapter", systemImage: "chevron.forward.to.line", action: goNext)
                    .labelStyle(.iconOnly)
                    .disabled(viewModel.nextTransition?.targetChapter == nil)
                    .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)
            }

            Text(isScrubbing ? "\(Int(scrubValue.rounded()) + 1) / \(viewModel.pages.count)" : viewModel.pageReadout)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, DesignTokens.Spacing.medium)
        .padding(.vertical, DesignTokens.Spacing.small)
        .background(.ultraThinMaterial)
    }

    private func toggleBookmark() {
        Task { await viewModel.toggleCurrentChapterBookmark() }
    }

    private func openSettings() {
        viewModel.isShowingSettingsSheet = true
    }

    private func goPrevious() {
        Task { await viewModel.goToPreviousChapter() }
    }

    private func goNext() {
        Task { await viewModel.goToNextChapter() }
    }
}
