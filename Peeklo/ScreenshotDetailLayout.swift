import CoreGraphics
import Foundation

struct ScreenshotDetailLayout {
    let canvas: CGRect
    let metadata: CGRect

    var imageArea: CGRect {
        let padding = min(40, min(canvas.width, canvas.height) / 8)
        return canvas.insetBy(dx: padding, dy: padding)
    }

    init(size: CGSize, toolbarHeight: CGFloat) {
        let inset = WindowToolbarLayout.sideInset
        let top = WindowToolbarLayout.bottom + 16
        let canvasTop = max(top, toolbarHeight + 16)
        let bottom = size.height - 24
        let right = size.width - inset
        let metadataWidth = min(278, max(176, size.width * 0.24))
        let gap: CGFloat = size.width < 650 ? 16 : 28
        let metadataLeft = right - metadataWidth
        metadata = CGRect(x: metadataLeft, y: top, width: metadataWidth, height: max(1, bottom - top))
        let canvasRight = metadataLeft - gap

        canvas = CGRect(x: inset, y: canvasTop, width: max(1, canvasRight - inset), height: max(1, bottom - canvasTop))
    }

    func fit(_ size: CGSize, markupBounds: CGRect? = nil) -> CGRect {
        let area = imageArea
        let bounds = markupBounds ?? CGRect(origin: .zero, size: size)
        let scale = min(area.width / bounds.width, area.height / bounds.height)
        return CGRect(x: area.midX - bounds.midX * scale, y: area.midY - bounds.midY * scale,
                      width: size.width * scale, height: size.height * scale)
    }

    static func markupPoint(_ point: CGPoint, in canvas: CGSize, imageFrame: CGRect) -> CGPoint {
        let x = min(canvas.width, max(0, point.x))
        let y = min(canvas.height, max(0, point.y))
        return CGPoint(x: (x - imageFrame.minX) / imageFrame.width, y: (y - imageFrame.minY) / imageFrame.height)
    }
}
