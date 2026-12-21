import Foundation
import ShioriCore

/// Maps normalized `(x, y)` coordinates in `[0, 1]²` to navigation or HUD actions.
public enum TapZoneMapper {
    public static func action(
        normalizedX x: Double,
        normalizedY y: Double,
        layout: TapZoneLayout,
        readingMode: ReadingMode,
        invertTapZones: Bool
    ) -> TapZoneAction {
        guard layout != .disabled else { return .toggleHUD }

        let clampedX = min(max(x, 0), 1)
        let clampedY = min(max(y, 0), 1)

        var raw: TapZoneAction = switch layout {
        case .disabled:
            .toggleHUD
        case .defaultThreeZone:
            if clampedX < 0.33 {
                .previous
            } else if clampedX > 0.67 {
                .next
            } else {
                .toggleHUD
            }
        case .lShaped:
            if clampedY < 0.33 && clampedX < 0.67 {
                .previous
            } else if clampedX < 0.33 && clampedY < 0.67 {
                .previous
            } else if clampedX > 0.67 || clampedY > 0.67 {
                .next
            } else {
                .toggleHUD
            }
        case .kindlish:
            if clampedY < 0.25 {
                .toggleHUD
            } else if clampedX < 0.25 {
                .previous
            } else {
                .next
            }
        case .edge:
            if clampedX < 0.2 {
                .previous
            } else if clampedX > 0.8 {
                .next
            } else {
                .toggleHUD
            }
        }

        // Flip horizontal prev/next in Right-to-Left mode.
        if readingMode == .rightToLeft {
            raw = flip(raw)
        }

        if invertTapZones {
            raw = flip(raw)
        }

        return raw
    }

    private static func flip(_ action: TapZoneAction) -> TapZoneAction {
        switch action {
        case .previous: .next
        case .next: .previous
        case .toggleHUD: .toggleHUD
        case .none: .none
        }
    }
}
