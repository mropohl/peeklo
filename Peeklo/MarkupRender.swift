import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

@MainActor
struct ClipboardCopy {
    static func image(_ data: Data) { NSPasteboard.general.clearContents(); NSPasteboard.general.setData(data, forType: .png) }
    static func text(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }

    static func images(_ images: [Data]) throws {
        let error = PeekloError.service("Peeklo couldn’t copy the screenshots to the clipboard.")
        let items = try images.map { data in
            let item = NSPasteboardItem()
            guard item.setData(data, forType: .png) else { throw error }
            return item
        }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.writeObjects(items) else { throw error }
    }
}

private extension EditColor {
    func ink(alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

enum MarkupRender {
    struct Drawing {
        private let source: CGRect
        private let elements: [Element]
        let bounds: CGRect

        init(_ marks: [ImageMark], size: CGSize) {
            source = CGRect(origin: .zero, size: size)
            let elements = marks.compactMap { Element($0, size: size) }
            self.elements = elements
            bounds = elements.reduce(source) { area, element in
                element.extendsCanvas ? area.union(element.bounds) : area
            }
        }

        func draw(in context: CGContext, imageFrame: CGRect) {
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: imageFrame.minX, y: imageFrame.minY)
            context.scaleBy(x: imageFrame.width / source.width, y: imageFrame.height / source.height)
            for element in elements where element.tool != .redact {
                paint(element, in: context)
            }
            // Opaque, pixel-rounded masks are drawn last so markup cannot expose source pixels.
            context.setAllowsAntialiasing(false)
            context.setBlendMode(.copy)
            for element in elements where element.tool == .redact {
                paint(element, in: context)
            }
        }

        private func paint(_ element: Element, in context: CGContext) {
            context.saveGState()
            defer { context.restoreGState() }
            if !element.extendsCanvas { context.clip(to: source) }
            switch element.ink {
            case .stroke(let path):
                context.setFillColor((element.color ?? .defaultInk).ink())
                context.addPath(path)
                context.fillPath()
            case .highlight:
                context.setFillColor(element.color?.ink(alpha: 0.38) ?? CGColor(red: 1, green: 0.84, blue: 0.16, alpha: 0.38))
                context.fill(element.bounds)
            case .text(let label, let padding, let ascent):
                context.setFillColor(CGColor(gray: element.color?.needsDarkText == false ? 1 : 0.07, alpha: element.color == nil ? 0.94 : 1))
                context.addPath(CGPath(roundedRect: element.bounds, cornerWidth: padding, cornerHeight: padding, transform: nil))
                context.fillPath()
                context.translateBy(x: element.bounds.minX + padding, y: element.bounds.minY + ascent + padding)
                context.scaleBy(x: 1, y: -1)
                context.textMatrix = .identity
                context.textPosition = .zero
                CTLineDraw(label, context)
            case .redaction:
                context.setFillColor(element.color?.ink() ?? CGColor(gray: 0, alpha: 1))
                context.fill(element.bounds)
            }
        }
    }

    static func png(_ source: URL, marks: [ImageMark], crop: CGRect? = nil) throws -> Data {
        try encodePNG(render(source, marks: marks, crop: crop))
    }

    static func render(_ source: URL, marks: [ImageMark], crop: CGRect?, maxSize: CGFloat? = nil) throws -> CGImage {
        guard let file = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(file, 0, nil) else { throw PeekloError.unsupportedImage }
        let size = CGSize(width: image.width, height: image.height)
        let drawing = Drawing(marks, size: size)
        let extent = crop.map { ScreenshotCrop.pixels($0, size: size) } ?? drawing.bounds.integral
        let pixelCount = extent.width * extent.height
        // Keep extreme letterbox annotations from requesting an impractically large bitmap.
        let scale = maxSize.map { min(1, $0 / max(extent.width, extent.height)) } ?? 1
        guard pixelCount <= max(size.width * size.height, 128_000_000),
              let width = Int(exactly: ceil(extent.width * scale)),
              let height = Int(exactly: ceil(extent.height * scale)) else {
            throw PeekloError.service("The annotated image is too large to export. Move the markup closer to the screenshot.")
        }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PeekloError.service("Peeklo couldn’t render the edited image.")
        }

        context.scaleBy(x: CGFloat(width) / extent.width, y: CGFloat(height) / extent.height)
        context.clear(CGRect(origin: .zero, size: extent.size))
        context.draw(image, in: CGRect(x: -extent.minX, y: extent.maxY - size.height, width: size.width, height: size.height))
        context.translateBy(x: -extent.minX, y: extent.maxY)
        context.scaleBy(x: 1, y: -1)
        drawing.draw(in: context, imageFrame: CGRect(origin: .zero, size: size))
        guard let flattened = context.makeImage() else {
            throw PeekloError.service("Peeklo couldn’t render the edited image.")
        }
        return flattened
    }

    static func encodePNG(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw PeekloError.service("Peeklo couldn’t encode the image.")
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw PeekloError.service("Peeklo couldn’t encode the PNG.") }
        return bytes as Data
    }

    static func scaled(_ normalized: CGRect, to size: CGSize) -> CGRect {
        CGRect(x: normalized.minX * size.width, y: normalized.minY * size.height,
               width: normalized.width * size.width, height: normalized.height * size.height)
    }

    private struct Element {
        enum Ink {
            case stroke(CGPath)
            case highlight
            case text(CTLine, padding: CGFloat, ascent: CGFloat)
            case redaction
        }

        let tool: ImageMark.Tool
        let color: EditColor?
        let extendsCanvas: Bool
        let bounds: CGRect
        let ink: Ink

        init?(_ mark: ImageMark, size: CGSize) {
            let start = CGPoint(x: mark.start.x * size.width, y: mark.start.y * size.height)
            let end = CGPoint(x: mark.end.x * size.width, y: mark.end.y * size.height)
            guard start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return nil }
            let line = max(2, min(size.width, size.height) * 0.008)
            tool = mark.tool
            color = mark.color
            extendsCanvas = mark.extendsCanvas == true
            switch mark.tool {
            case .arrow, .line, .pen, .rectangle, .oval:
                let path = CGMutablePath()
                switch mark.tool {
                case .rectangle: path.addRect(scaled(mark.rect, to: size))
                case .oval: path.addEllipse(in: scaled(mark.rect, to: size))
                case .pen:
                    path.move(to: start)
                    for point in mark.points ?? [] {
                        let next = CGPoint(x: point.x * size.width, y: point.y * size.height)
                        guard next.x.isFinite, next.y.isFinite else { return nil }
                        path.addLine(to: next)
                    }
                    path.addLine(to: end)
                default:
                    path.move(to: start)
                    path.addLine(to: end)
                }
                if mark.tool == .arrow {
                    let angle = atan2(end.y - start.y, end.x - start.x)
                    let head = min(line * 4, hypot(end.x - start.x, end.y - start.y) * 0.47)
                    let left = CGPoint(x: end.x - head * cos(angle - 0.55), y: end.y - head * sin(angle - 0.55))
                    let right = CGPoint(x: end.x - head * cos(angle + 0.55), y: end.y - head * sin(angle + 0.55))
                    path.move(to: left)
                    path.addLine(to: end)
                    path.addLine(to: right)
                }
                let stroke = path.copy(strokingWithWidth: line, lineCap: .round, lineJoin: .round, miterLimit: 0)
                bounds = stroke.boundingBoxOfPath
                ink = .stroke(stroke)
            case .highlight:
                bounds = scaled(mark.rect, to: size)
                ink = .highlight
            case .redact:
                guard !mark.rect.isEmpty else { return nil }
                bounds = scaled(mark.rect, to: size).integral
                ink = .redaction
            case .text:
                guard !mark.text.isEmpty else { return nil }
                let font = CTFontCreateWithName("Helvetica-Bold" as CFString, max(11, line * 3.7), nil)
                let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: mark.color?.ink() ?? CGColor(gray: 1, alpha: 1)] as [CFString: Any]
                let attributed = CFAttributedStringCreate(nil, mark.text as CFString, attributes as CFDictionary)!
                let label = CTLineCreateWithAttributedString(attributed)
                var ascent: CGFloat = 0, descent: CGFloat = 0
                let padding = line * 1.45
                let width = CGFloat(CTLineGetTypographicBounds(label, &ascent, &descent, nil)) + 2 * padding
                let height = ascent + descent + 2 * padding
                let x = extendsCanvas ? start.x : max(0, min(start.x, size.width - width))
                let y = extendsCanvas ? start.y : max(0, min(start.y, size.height - height))
                bounds = CGRect(x: x, y: y, width: width, height: height)
                ink = .text(label, padding: padding, ascent: ascent)
            }
            guard !bounds.isEmpty else { return nil }
        }
    }
}
