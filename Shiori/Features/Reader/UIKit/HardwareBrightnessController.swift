import UIKit

/// Snapshots and restores window-scene screen brightness without using deprecated `UIScreen.main`.
@MainActor
final class HardwareBrightnessController {
    private var originalBrightness: CGFloat?
    private weak var activeScreen: UIScreen?

    func captureIfNeeded(from windowScene: UIWindowScene?) {
        guard let screen = windowScene?.screen else { return }
        if originalBrightness == nil {
            originalBrightness = screen.brightness
            activeScreen = screen
        }
    }

    func apply(level: Double, enabled: Bool, windowScene: UIWindowScene?) {
        guard enabled else {
            restore()
            return
        }
        captureIfNeeded(from: windowScene)
        activeScreen?.brightness = CGFloat(min(max(level, 0.01), 1.0))
    }

    func restore() {
        if let originalBrightness, let activeScreen {
            activeScreen.brightness = originalBrightness
        }
        originalBrightness = nil
        activeScreen = nil
    }
}
