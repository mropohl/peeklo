import CoreGraphics
import Foundation

struct PresentationSource: Sendable, Equatable {
    let id: UUID
    let url: URL
    let marks: [ImageMark]
    var crop: CGRect? = nil
}

struct PresentationImage: Sendable {
    let source: PresentationSource
    let image: CGImage

    var size: CGSize { CGSize(width: image.width, height: image.height) }
}

struct PresentationStyle: Sendable {
    let color: CGColor
    var wallpaper: CGImage? = nil
    var shadowStrength: CGFloat
    var cornerRadius: CGFloat

    init(color: CGColor, wallpaper: CGImage? = nil, shadowStrength: CGFloat = 0, cornerRadius: CGFloat = 0) {
        self.color = color
        self.wallpaper = wallpaper
        self.shadowStrength = shadowStrength
        self.cornerRadius = cornerRadius
    }

    init(appearance: LayoutAppearance, wallpaper: CGImage?) {
        let color = appearance.color
        self.init(color: CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.opacity),
                  wallpaper: wallpaper, shadowStrength: appearance.shadowStrength / 100, cornerRadius: appearance.corners)
    }

    var shadowOpacity: CGFloat { min(max(shadowStrength, 0), 1) * 0.6 }

    func radius(for tile: CGRect) -> CGFloat {
        min(cornerRadius, min(tile.width, tile.height) / 2)
    }
}

enum PresentationRender {
    static func draw(_ images: [CGImage], layout: PresentationLayout, style: PresentationStyle, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let canvas = CGRect(origin: .zero, size: layout.size)
        context.clip(to: canvas)
        context.setFillColor(style.color)
        context.fill(canvas)
        context.interpolationQuality = .high
        if let wallpaper = style.wallpaper {
            let scale = max(canvas.width / CGFloat(wallpaper.width), canvas.height / CGFloat(wallpaper.height))
            let width = CGFloat(wallpaper.width) * scale
            let height = CGFloat(wallpaper.height) * scale
            context.draw(wallpaper, in: CGRect(x: canvas.midX - width / 2, y: canvas.midY - height / 2,
                                              width: width, height: height))
        }

        let shadow = style.shadowOpacity
        for (image, frame) in zip(images, layout.frames) {
            let rect = CGRect(x: frame.minX, y: layout.size.height - frame.maxY,
                              width: frame.width, height: frame.height)
            let radius = style.radius(for: rect)
            context.saveGState()
            if shadow > 0 {
                context.setShadow(offset: CGSize(width: 0, height: -5), blur: 14, color: CGColor(gray: 0, alpha: shadow))
                context.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            context.saveGState()
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.clip()
            context.draw(image, in: rect)
            context.restoreGState()
            if shadow > 0 { context.endTransparencyLayer() }
            context.restoreGState()
        }
    }

    static func png(_ images: [CGImage], layout: PresentationLayout, style: PresentationStyle, marks: [ImageMark] = []) throws -> Data {
        return try MarkupRender.encodePNG(image(images, layout: layout, style: style, marks: marks))
    }

    static func image(_ images: [CGImage], layout: PresentationLayout, style: PresentationStyle, marks: [ImageMark],
                      maxSize: CGFloat? = nil) throws -> CGImage {
        var pixels = layout.exportSize
        if let maxSize {
            let scale = min(1, maxSize / max(pixels.width, pixels.height))
            pixels = CGSize(width: ceil(pixels.width * scale), height: ceil(pixels.height * scale))
        }
        guard images.count == layout.frames.count, !images.isEmpty, layout.size.width > 0, layout.size.height > 0 else {
            throw PeekloError.service("Peeklo couldn’t render this layout.")
        }
        let size = layout.size
        let drawing = MarkupRender.Drawing(marks, size: size)
        let scaleX = pixels.width / size.width
        let scaleY = pixels.height / size.height
        let extent = drawing.bounds.applying(CGAffineTransform(scaleX: scaleX, y: scaleY)).integral
        guard let width = Int(exactly: extent.width), let height = Int(exactly: extent.height),
              extent.width * extent.height <= 128_000_000,
              let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PeekloError.service("Peeklo couldn’t render the marked-up layout. Move any distant marks closer to the image.")
        }
        context.clear(CGRect(origin: .zero, size: extent.size))
        context.translateBy(x: -extent.minX, y: extent.maxY - pixels.height)
        context.scaleBy(x: scaleX, y: scaleY)
        draw(images, layout: layout, style: style, in: context)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        drawing.draw(in: context, imageFrame: CGRect(origin: .zero, size: size))
        guard let image = context.makeImage() else {
            throw PeekloError.service("Peeklo couldn’t render this layout.")
        }
        return image
    }
}
