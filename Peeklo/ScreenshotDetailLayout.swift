import CoreGraphics
import Foundation

struct ScreenshotDetailLayout {
    let canvas: CGRect
    let sidebar: CGRect

    var imageArea: CGRect {
        let padding = min(40, min(canvas.width, canvas.height) / 8)
        return canvas.insetBy(dx: padding, dy: padding)
    }

    init(size: CGSize, toolbarHeight: CGFloat) {
        let inset = WindowToolbarLayout.sideInset
        let top = max(WindowToolbarLayout.bottom, toolbarHeight) + 16
        let height = max(1, size.height - 24 - top)
        let width = min(288, max(204, size.width * 0.26))
        sidebar = CGRect(x: size.width - inset - width, y: top, width: width, height: height)
        canvas = CGRect(x: inset, y: top, width: max(1, sidebar.minX - 2 * inset), height: height)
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
