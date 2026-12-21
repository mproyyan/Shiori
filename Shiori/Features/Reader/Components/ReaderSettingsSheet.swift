import ShioriCore
import SwiftUI

/// Quick-settings sheet for per-manga reading mode override and global reader preferences.
struct ReaderSettingsSheet: View {
    @Bindable var viewModel: ReaderViewModel
    let onBrightnessChange: (ReaderSettings) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("This Manga") {
                    Picker("Reading Mode", selection: Binding(
                        get: { viewModel.manga?.readingModeOverride },
                        set: { newMode in
                            Task { await viewModel.setPerMangaReadingMode(newMode) }
                        }
                    )) {
                        Text("Default (\(modeLabel(viewModel.settings.readingMode)))").tag(Optional<ReadingMode>.none)
                        ForEach(ReadingMode.allCases, id: \.self) { mode in
                            Text(modeLabel(mode)).tag(Optional(mode))
                        }
                    }
                }

                Section("Global Defaults") {
                    Picker("Default Mode", selection: settingsBinding(\.readingMode)) {
                        ForEach(ReadingMode.allCases, id: \.self) { mode in
                            Text(modeLabel(mode)).tag(mode)
                        }
                    }

                    Picker("Scale Type", selection: settingsBinding(\.scaleType)) {
                        Text("Fit Screen").tag(ScaleType.fitScreen)
                        Text("Fit Width").tag(ScaleType.fitWidth)
                        Text("Fit Height").tag(ScaleType.fitHeight)
                        Text("Original").tag(ScaleType.original)
                        Text("Smart Fit").tag(ScaleType.smartFit)
                    }

                    Picker("Background", selection: settingsBinding(\.background)) {
                        Text("Black (OLED)").tag(ReaderBackground.black)
                        Text("Dark Gray").tag(ReaderBackground.darkGray)
                        Text("Gray").tag(ReaderBackground.gray)
                        Text("White").tag(ReaderBackground.white)
                        Text("Automatic").tag(ReaderBackground.automatic)
                    }

                    Picker("Tap Zones", selection: settingsBinding(\.tapZoneLayout)) {
                        Text("Default (3-Zone)").tag(TapZoneLayout.defaultThreeZone)
                        Text("L-Shaped").tag(TapZoneLayout.lShaped)
                        Text("Kindlish").tag(TapZoneLayout.kindlish)
                        Text("Edge").tag(TapZoneLayout.edge)
                        Text("Disabled").tag(TapZoneLayout.disabled)
                    }

                    Toggle("Invert Tap Zones", isOn: settingsBinding(\.invertTapZones))
                }

                Section("Brightness & Display") {
                    LabeledContent("Extra Dim") {
                        Slider(value: settingsBinding(\.extraDimAmount), in: 0...0.75)
                    }
                    Toggle("Custom Screen Brightness", isOn: settingsBinding(\.useHardwareBrightness))
                    if viewModel.settings.useHardwareBrightness {
                        LabeledContent("Brightness") {
                            Slider(value: settingsBinding(\.hardwareBrightnessLevel), in: 0.05...1.0)
                        }
                    }
                    Toggle("Keep Screen Awake", isOn: settingsBinding(\.keepScreenAwake))
                    Toggle("Show Page Number", isOn: settingsBinding(\.showPageNumberOverlay))
                    Toggle("Animate Page Turns", isOn: settingsBinding(\.animatePageTransitions))
                }

                Section("Layout & Spreads") {
                    LabeledContent("Side Padding") {
                        Slider(value: settingsBinding(\.sidePaddingPercent), in: 0...20, step: 1)
                    }
                    LabeledContent("Continuous Gap") {
                        Slider(value: settingsBinding(\.webtoonGapPoints), in: 0...24, step: 2)
                    }
                    Toggle("Dual-Page in Landscape", isOn: settingsBinding(\.enableDualPageLandscape))
                    Toggle("Shift First Page (Cover Alone)", isOn: settingsBinding(\.shiftFirstPageForSpread))
                }
            }
            .navigationTitle("Reader Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: closeSheet)
                }
            }
        }
    }

    private func settingsBinding<Value>(_ keyPath: WritableKeyPath<ReaderSettings, Value>) -> Binding<Value> {
        Binding(
            get: { viewModel.settings[keyPath: keyPath] },
            set: { newValue in
                var copy = viewModel.settings
                copy[keyPath: keyPath] = newValue
                viewModel.updateGlobalSettings(copy)
                onBrightnessChange(copy)
            }
        )
    }

    private func modeLabel(_ mode: ReadingMode) -> String {
        switch mode {
        case .rightToLeft: String(localized: "Right to Left")
        case .leftToRight: String(localized: "Left to Right")
        case .vertical: String(localized: "Vertical Paged")
        case .webtoon: String(localized: "Webtoon")
        case .continuousVertical: String(localized: "Continuous Vertical")
        }
    }

    private func closeSheet() {
        dismiss()
    }
}
