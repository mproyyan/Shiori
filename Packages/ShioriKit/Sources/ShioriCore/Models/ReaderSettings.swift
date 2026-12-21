import Foundation

/// Global reader configuration persisted in `AppSettings`.
public struct ReaderSettings: Sendable, Equatable, Hashable, Codable {
    public var readingMode: ReadingMode
    public var scaleType: ScaleType
    public var background: ReaderBackground
    public var tapZoneLayout: TapZoneLayout
    public var invertTapZones: Bool
    public var sidePaddingPercent: Double
    public var webtoonGapPoints: Double
    public var showPageNumberOverlay: Bool
    public var keepScreenAwake: Bool
    public var useHardwareBrightness: Bool
    public var hardwareBrightnessLevel: Double
    public var extraDimAmount: Double
    public var enableDualPageLandscape: Bool
    public var shiftFirstPageForSpread: Bool
    public var animatePageTransitions: Bool

    public init(
        readingMode: ReadingMode = .rightToLeft,
        scaleType: ScaleType = .fitScreen,
        background: ReaderBackground = .black,
        tapZoneLayout: TapZoneLayout = .defaultThreeZone,
        invertTapZones: Bool = false,
        sidePaddingPercent: Double = 0,
        webtoonGapPoints: Double = 10,
        showPageNumberOverlay: Bool = true,
        keepScreenAwake: Bool = true,
        useHardwareBrightness: Bool = false,
        hardwareBrightnessLevel: Double = 0.5,
        extraDimAmount: Double = 0,
        enableDualPageLandscape: Bool = true,
        shiftFirstPageForSpread: Bool = true,
        animatePageTransitions: Bool = true
    ) {
        self.readingMode = readingMode
        self.scaleType = scaleType
        self.background = background
        self.tapZoneLayout = tapZoneLayout
        self.invertTapZones = invertTapZones
        self.sidePaddingPercent = sidePaddingPercent
        self.webtoonGapPoints = webtoonGapPoints
        self.showPageNumberOverlay = showPageNumberOverlay
        self.keepScreenAwake = keepScreenAwake
        self.useHardwareBrightness = useHardwareBrightness
        self.hardwareBrightnessLevel = hardwareBrightnessLevel
        self.extraDimAmount = extraDimAmount
        self.enableDualPageLandscape = enableDualPageLandscape
        self.shiftFirstPageForSpread = shiftFirstPageForSpread
        self.animatePageTransitions = animatePageTransitions
    }
}
