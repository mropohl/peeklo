import Foundation

enum CaptureAvatarBlink {
    static let delay: TimeInterval = 0.35
    static let closingDuration: TimeInterval = 0.09
    static let closedDuration: TimeInterval = 0.08
    static let openingDuration: TimeInterval = 0.16
    static let duration = delay + closingDuration + closedDuration + openingDuration

    static func eyeScale(at elapsed: TimeInterval) -> CGFloat {
        let closingEnd = delay + closingDuration
        let openingStart = closingEnd + closedDuration
        let closedScale: CGFloat = 0.14
        switch elapsed {
        case delay..<closingEnd:
            return interpolate(from: 1, to: closedScale, progress: (elapsed - delay) / closingDuration)
        case closingEnd..<openingStart:
            return closedScale
        case openingStart..<duration:
            return interpolate(from: closedScale, to: 1, progress: (elapsed - openingStart) / openingDuration)
        default:
            return 1
        }
    }

    private static func interpolate(from start: CGFloat, to end: CGFloat, progress: CGFloat) -> CGFloat {
        let eased = progress * progress * (3 - 2 * progress)
        return start + (end - start) * eased
    }
}
