import ShioriCore
import ShioriDownloads
import ShioriReader
import ShioriSync
import ShioriUI
import SwiftUI

/// Full-screen SwiftUI reader shell hosting the UIKit canvas, Extra Dim veil, HUD, and settings sheet.
struct ReaderContainerView: View {
    @State private var viewModel: ReaderViewModel
    @State private var brightnessController = HardwareBrightnessController()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        item: ReaderPresentationItem,
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        historyRepository: any HistoryRepository,
        settingsStore: any AppSettingsStore,
        pageSourceFactory: any PageSourceFactory,
        pageImagePipeline: PageImagePipeline,
        trackerSyncCoordinator: TrackerSyncCoordinator? = nil,
        downloadCoordinator: DownloadCoordinator? = nil
    ) {
        _viewModel = State(
            initialValue: ReaderViewModel(
                mangaID: item.mangaID,
                chapterID: item.chapterID,
                initialPage: item.initialPage,
                mangaRepository: mangaRepository,
                chapterRepository: chapterRepository,
                historyRepository: historyRepository,
                settingsStore: settingsStore,
                pageSourceFactory: pageSourceFactory,
                pageImagePipeline: pageImagePipeline,
                trackerSyncCoordinator: trackerSyncCoordinator,
                downloadCoordinator: downloadCoordinator
            )
        )
    }

    var body: some View {
        ZStack {
            resolvedBackgroundColor
                .ignoresSafeArea()

            if viewModel.isLoading && viewModel.pages.isEmpty {
                ProgressView("Loading chapter…")
                    .tint(.white)
                    .foregroundStyle(.white)
            } else if !viewModel.pages.isEmpty {
                ReaderCanvasRepresentable(viewModel: viewModel)
                    .id(viewModel.isWebtoonMode)
                    .ignoresSafeArea()
            } else if let error = viewModel.errorMessage {
                ContentUnavailableView {
                    Label("Unable to Open Chapter", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Close", action: closeReader)
                        .buttonStyle(.borderedProminent)
                }
            }

            if viewModel.settings.extraDimAmount > 0 {
                Color.black
                    .opacity(viewModel.settings.extraDimAmount)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if viewModel.settings.showPageNumberOverlay && !viewModel.isHUDVisible && !viewModel.pages.isEmpty {
                VStack {
                    Spacer()
                    Text(viewModel.pageReadout)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, DesignTokens.Spacing.small)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.6), in: .capsule)
                        .padding(.bottom, DesignTokens.Spacing.small)
                }
                .allowsHitTesting(false)
            }

            if viewModel.isHUDVisible {
                ReaderHUDView(viewModel: viewModel, onClose: closeReader)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(reduceMotion ? .default : .easeInOut(duration: 0.2), value: viewModel.isHUDVisible)
        .statusBarHidden(!viewModel.isHUDVisible)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: viewModel.hapticsTrigger)
        .sheet(isPresented: $viewModel.isShowingSettingsSheet) {
            ReaderSettingsSheet(viewModel: viewModel, onBrightnessChange: applyBrightness)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await viewModel.handleMemoryWarning() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background || newPhase == .inactive {
                brightnessController.restore()
                UIApplication.shared.isIdleTimerDisabled = false
                Task { await viewModel.flushProgress() }
            } else if newPhase == .active {
                UIApplication.shared.isIdleTimerDisabled = viewModel.settings.keepScreenAwake
                applyBrightness(viewModel.settings)
            }
        }
        .task {
            await viewModel.loadInitialChapter()
            UIApplication.shared.isIdleTimerDisabled = viewModel.settings.keepScreenAwake
            applyBrightness(viewModel.settings)
        }
        .onDisappear {
            brightnessController.restore()
            UIApplication.shared.isIdleTimerDisabled = false
            Task { await viewModel.flushProgress() }
            viewModel.cleanup()
        }
    }

    private var resolvedBackgroundColor: Color {
        switch viewModel.settings.background {
        case .black: .black
        case .darkGray: Color(white: 0.14)
        case .gray: Color(white: 0.45)
        case .white: .white
        case .automatic: colorScheme == .dark ? .black : .white
        }
    }

    private func applyBrightness(_ settings: ReaderSettings) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        brightnessController.apply(
            level: settings.hardwareBrightnessLevel,
            enabled: settings.useHardwareBrightness,
            windowScene: scene
        )
    }

    private func closeReader() {
        Task {
            await viewModel.flushProgress()
            brightnessController.restore()
            UIApplication.shared.isIdleTimerDisabled = false
            dismiss()
        }
    }
}
