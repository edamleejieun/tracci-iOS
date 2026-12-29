import CoreGraphics

enum TracciToastInteraction {
    static let dismissDistance = AppMotion.toastDismissDistance
    static let dismissVelocity = AppMotion.toastDismissVelocity

    /// Bottom banners dismiss with a downward swipe, matching iOS notification
    /// flick direction relative to the nearest screen edge.
    static func shouldDismiss(translation: CGFloat, velocity: CGFloat) -> Bool {
        translation >= dismissDistance || (translation > 8 && velocity >= dismissVelocity)
    }

    static func rubberBand(translation: CGFloat) -> CGFloat {
        guard translation < 0 else { return translation }
        return translation / (1 + abs(translation) / 48)
    }
}
