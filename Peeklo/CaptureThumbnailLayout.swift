import Foundation

struct CaptureThumbnailLayout {
    static let badgeSize: CGFloat = 40
    static let buttonSize: CGFloat = 42
    static let buttonGap: CGFloat = 10

    struct Card {
        let image: CGRect
        let badge: CGRect
        let buttons: [CGRect]

        init(bounds: CGRect) {
            let diameter = CaptureThumbnailLayout.badgeSize
            let size = CaptureThumbnailLayout.buttonSize
            let pitch = size + CaptureThumbnailLayout.buttonGap
            let preview = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - diameter / 2)
            image = preview
            badge = CGRect(x: preview.midX - diameter / 2, y: preview.maxY - diameter / 2,
                           width: diameter, height: diameter)
            buttons = (-1...1).map { offset in
                CGRect(x: preview.midX + CGFloat(offset) * pitch - size / 2,
                       y: preview.midY - size / 2, width: size, height: size)
            }
        }
    }

    let panel: CGRect
    let cards: [CGRect]
    let contentHeight: CGFloat

    init(images: [CGSize], in visibleFrame: CGRect) {
        let inset: CGFloat = 18
        let spacing: CGFloat = 8
        let sizes = images.map { image in
            let scale = min(224 / image.width, 144 / image.height)
            return CGSize(width: max(166, (image.width * scale).rounded()),
                          height: max(90, (image.height * scale).rounded()) + Self.badgeSize / 2)
        }
        let width = sizes.map(\.width).max() ?? 0
        var y: CGFloat = 0
        cards = sizes.map { size in
            let frame = CGRect(x: width - size.width, y: y, width: size.width, height: size.height)
            y = frame.maxY + spacing
            return frame
        }
        contentHeight = max(0, y - spacing)
        let height = min(contentHeight, max(0, visibleFrame.height - 2 * inset))
        panel = CGRect(x: visibleFrame.maxX - inset - width, y: visibleFrame.minY + inset,
                       width: width, height: height)
    }
}
