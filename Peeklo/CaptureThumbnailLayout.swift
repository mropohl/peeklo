import Foundation

struct CaptureThumbnailLayout {
    let panel: CGRect
    let cards: [CGRect]
    let contentHeight: CGFloat

    init(images: [CGSize], in visibleFrame: CGRect) {
        let inset: CGFloat = 18
        let spacing: CGFloat = 8
        let sizes = images.map { image in
            let scale = min(224 / image.width, 144 / image.height)
            return CGSize(width: max(64, (image.width * scale).rounded()),
                          height: max(56, (image.height * scale).rounded()))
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
