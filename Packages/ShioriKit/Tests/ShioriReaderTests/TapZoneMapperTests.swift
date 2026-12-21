import Testing
@testable import ShioriCore
@testable import ShioriReader

@Suite("TapZoneMapper")
struct TapZoneMapperTests {
    @Test("Default three-zone layout respects LTR, RTL, and invert")
    func defaultThreeZone() {
        #expect(TapZoneMapper.action(normalizedX: 0.1, normalizedY: 0.5, layout: .defaultThreeZone, readingMode: .leftToRight, invertTapZones: false) == .previous)
        #expect(TapZoneMapper.action(normalizedX: 0.5, normalizedY: 0.5, layout: .defaultThreeZone, readingMode: .leftToRight, invertTapZones: false) == .toggleHUD)
        #expect(TapZoneMapper.action(normalizedX: 0.9, normalizedY: 0.5, layout: .defaultThreeZone, readingMode: .leftToRight, invertTapZones: false) == .next)

        // RTL flips left/right.
        #expect(TapZoneMapper.action(normalizedX: 0.1, normalizedY: 0.5, layout: .defaultThreeZone, readingMode: .rightToLeft, invertTapZones: false) == .next)
        #expect(TapZoneMapper.action(normalizedX: 0.9, normalizedY: 0.5, layout: .defaultThreeZone, readingMode: .rightToLeft, invertTapZones: false) == .previous)

        // Invert flips again back to LTR semantics.
        #expect(TapZoneMapper.action(normalizedX: 0.1, normalizedY: 0.5, layout: .defaultThreeZone, readingMode: .rightToLeft, invertTapZones: true) == .previous)
    }

    @Test("All 5 layouts map center and edge coordinates cleanly")
    func allLayouts() {
        #expect(TapZoneMapper.action(normalizedX: 0.1, normalizedY: 0.5, layout: .disabled, readingMode: .leftToRight, invertTapZones: false) == .toggleHUD)
        #expect(TapZoneMapper.action(normalizedX: 0.1, normalizedY: 0.5, layout: .edge, readingMode: .leftToRight, invertTapZones: false) == .previous)
        #expect(TapZoneMapper.action(normalizedX: 0.5, normalizedY: 0.5, layout: .edge, readingMode: .leftToRight, invertTapZones: false) == .toggleHUD)
        #expect(TapZoneMapper.action(normalizedX: 0.9, normalizedY: 0.5, layout: .edge, readingMode: .leftToRight, invertTapZones: false) == .next)

        // Kindlish: top band toggles HUD, bottom-left prev, bottom-right next.
        #expect(TapZoneMapper.action(normalizedX: 0.5, normalizedY: 0.1, layout: .kindlish, readingMode: .leftToRight, invertTapZones: false) == .toggleHUD)
        #expect(TapZoneMapper.action(normalizedX: 0.1, normalizedY: 0.6, layout: .kindlish, readingMode: .leftToRight, invertTapZones: false) == .previous)
        #expect(TapZoneMapper.action(normalizedX: 0.6, normalizedY: 0.6, layout: .kindlish, readingMode: .leftToRight, invertTapZones: false) == .next)

        // L-shaped: top-left previous, bottom/right next, center toggle.
        #expect(TapZoneMapper.action(normalizedX: 0.2, normalizedY: 0.2, layout: .lShaped, readingMode: .leftToRight, invertTapZones: false) == .previous)
        #expect(TapZoneMapper.action(normalizedX: 0.5, normalizedY: 0.5, layout: .lShaped, readingMode: .leftToRight, invertTapZones: false) == .toggleHUD)
        #expect(TapZoneMapper.action(normalizedX: 0.8, normalizedY: 0.8, layout: .lShaped, readingMode: .leftToRight, invertTapZones: false) == .next)
    }
}
