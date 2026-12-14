import AppKit

@main
enum MarkupExportSmoke {
    static func main() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: path) }
        guard let context = CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Failure("Could not create source image")
        }
        context.setFillColor(CGColor(red: 0, green: 0.3, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        guard let image = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure("Could not encode source image")
        }
        try data.write(to: path)

        let highlight = ImageMark(tool: .highlight, start: CGPoint(x: -0.25, y: -0.5),
                                  end: CGPoint(x: 0.25, y: 0.25), extendsCanvas: true)
        let expanded = try bitmap(from: MarkupRender.png(path, marks: [highlight]))
        try require(expanded.pixelsWide == 100 && expanded.pixelsHigh == 90, "PNG should grow left and above the source")
        let cornerAlphas = [expanded.colorAt(x: 5, y: 5), expanded.colorAt(x: 5, y: 84)].compactMap { $0?.alphaComponent }
        try require(cornerAlphas.count == 2 && cornerAlphas.min()! < 0.01 && (0.3...0.5).contains(cornerAlphas.max()!),
                    "The extension should contain the translucent highlight and clear pixels")
        try require(expanded.colorAt(x: 70, y: 45)?.alphaComponent == 1, "The original image should remain opaque")

        let legacy = ImageMark(tool: .arrow, start: .zero, end: CGPoint(x: 1, y: 1))
        let persisted = try JSONDecoder().decode(ImageMark.self, from: JSONEncoder().encode(legacy))
        let original = try bitmap(from: MarkupRender.png(path, marks: [persisted]))
        try require(persisted.extendsCanvas == nil && original.pixelsWide == 80 && original.pixelsHigh == 60,
                    "Older markup should preserve the original image dimensions")

        let outside = ImageMark(tool: .redact, start: CGPoint(x: -0.5, y: 0.25),
                                end: CGPoint(x: -0.25, y: 0.75), extendsCanvas: true)
        let acrossEdge = ImageMark(tool: .redact, start: outside.start,
                                   end: CGPoint(x: 0.25, y: 0.75), extendsCanvas: true)
        try require(!outside.redactsImage && acrossEdge.redactsImage, "Only masks covering source pixels should qualify as redactions")
        let redacted = try bitmap(from: MarkupRender.png(path, marks: [acrossEdge]))
        let black = redacted.colorAt(x: 42, y: 30)?.usingColorSpace(.deviceRGB)
        try require(black?.alphaComponent == 1 && black?.blueComponent == 0, "An edge-crossing redaction should mask source pixels")
        let presentation = PresentationLayout(images: [CGSize(width: 80, height: 60), CGSize(width: 80, height: 60)],
                                              arrangement: .row, padding: 20)
        let clear = CGColor(gray: 0, alpha: 0)
        let png = try PresentationRender.png([image, image], layout: presentation,
                                             style: PresentationStyle(color: clear, shadowStrength: 0))
        let composed = try bitmap(from: png)
        try require(composed.pixelsWide == 448 && composed.pixelsHigh == 200, "Presentation should include both tiles and their spacing")
        try require(composed.colorAt(x: 5, y: 100)?.alphaComponent == 0 &&
                    composed.colorAt(x: 220, y: 100)?.alphaComponent == 0, "Padding and the gap should be transparent")
        try require(composed.colorAt(x: 120, y: 100)?.alphaComponent == 1 &&
                    composed.colorAt(x: 320, y: 100)?.alphaComponent == 1, "Both screenshots should render on the canvas")
        let square = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                              style: PresentationStyle(color: clear, shadowStrength: 0, cornerRadius: 0)))
        try require(square.colorAt(x: 42, y: 42)?.alphaComponent == 1 &&
                    composed.colorAt(x: 42, y: 42)?.alphaComponent == 0, "Corner radius should change the PNG tile mask")

        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        guard let wallpaper = context.makeImage() else { throw Failure("Could not create wallpaper") }
        let backed = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                              style: PresentationStyle(color: clear, wallpaper: wallpaper, shadowStrength: 0)))
        let padding = backed.colorAt(x: 5, y: 5)?.usingColorSpace(.deviceRGB)
        let tile = backed.colorAt(x: 120, y: 100)?.usingColorSpace(.deviceRGB)
        try require(padding?.alphaComponent == 1 && (padding?.redComponent ?? 0) > 0.9 &&
                    (tile?.blueComponent ?? 0) > 0.9, "Wallpaper should fill the canvas behind the tiles")
        let faint = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                              style: PresentationStyle(color: clear, shadowStrength: 0.2)))
        let strong = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                               style: PresentationStyle(color: clear, shadowStrength: 1)))
        func shadowAlpha(_ bitmap: NSBitmapImageRep) -> CGFloat {
            [36, 164].reduce(0) { $0 + (bitmap.colorAt(x: 120, y: $1)?.alphaComponent ?? 0) }
        }
        try require(shadowAlpha(composed) == 0 && shadowAlpha(faint) > 0 && shadowAlpha(strong) > shadowAlpha(faint),
                    "Increasing shadow strength should darken the pixels around the image")
        let arrow = ImageMark(tool: .arrow, start: CGPoint(x: 0.10, y: 0.10),
                              end: CGPoint(x: 0.75, y: 0.10), extendsCanvas: true)
        let green = CGColor(red: 0, green: 1, blue: 0, alpha: 1)
        let decorated = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                                   style: PresentationStyle(color: green, shadowStrength: 0), marks: [arrow]))
        let arrowSamples = [20, 179].compactMap { decorated.colorAt(x: 80, y: $0)?.usingColorSpace(.deviceRGB) }
        try require(arrowSamples.contains { $0.redComponent > 0.8 && $0.greenComponent < 0.5 },
                    "Composed markup should paint the arrow over the background outside the screenshot tiles")
        let decoratedCorner = decorated.colorAt(x: 5, y: 5)?.usingColorSpace(.deviceRGB)
        try require((decoratedCorner?.greenComponent ?? 0) > 0.9 && decorated.pixelsWide == composed.pixelsWide,
                    "Export should retain the styled background under the new markup")
        let extendedMark = ImageMark(tool: .arrow, start: CGPoint(x: -0.25, y: 0.5),
                                    end: CGPoint(x: 0.2, y: 0.5), extendsCanvas: true)
        let extendedLayout = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                                        style: PresentationStyle(color: green, shadowStrength: 0), marks: [extendedMark]))
        try require(extendedLayout.pixelsWide > decorated.pixelsWide &&
                    extendedLayout.colorAt(x: 1, y: 5)?.alphaComponent == 0,
                    "Markup outside a layout should extend the output with transparency")
        print("Markup and presentation PNG export checks passed.")
    }

    private static func bitmap(from data: Data) throws -> NSBitmapImageRep {
        guard let bitmap = NSBitmapImageRep(data: data) else { throw Failure("Could not decode exported PNG") }
        return bitmap
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(message) }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
