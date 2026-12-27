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

        let crop = CGRect(x: 0.25, y: 0, width: 0.5, height: 0.5)
        let mask = ImageMark.redaction(CGRect(x: 0.25, y: 0, width: 0.25, height: 0.25))
        let cropped = try bitmap(from: MarkupRender.png(path, marks: [mask], crop: crop))
        try require(cropped.pixelsWide == 40 && cropped.pixelsHigh == 30, "Crop dimensions must match the selected pixels")
        try require(cropped.colorAt(x: 2, y: 2)!.blueComponent == 0, "Crop must retain top-left redactions")
        try require(cropped.colorAt(x: 30, y: 24)!.blueComponent > 0.9, "Crop must preserve unmarked pixels")
        let small = NSBitmapImageRep(cgImage: try MarkupRender.render(path, marks: [mask], crop: crop, maxSize: 20))
        try require(small.pixelsWide == 20 && small.pixelsHigh == 15, "Thumbnail should fit the crop")
        try require(small.colorAt(x: 2, y: 2)!.blueComponent == 0, "Thumbnail must preserve the mask")
        try require(small.colorAt(x: 15, y: 11)!.blueComponent > 0.9, "Thumbnail should retain unmasked color")
        let sourceData = try Data(contentsOf: path)
        try require(sourceData == data, "Crop must preserve the original file")

        for tool in [ImageMark.Tool.pen, .rectangle, .oval, .line] {
            var mark = ImageMark(tool: tool, start: CGPoint(x: 0.25, y: 0.25), end: CGPoint(x: 0.75, y: 0.75))
            if tool == .pen { mark.points = [CGPoint(x: 0.25, y: 0.75)] }
            let roundTrip = try JSONDecoder().decode(ImageMark.self, from: JSONEncoder().encode(mark))
            try require(roundTrip == mark, "Drawing data must survive a reload")
            let bitmap = try bitmap(from: MarkupRender.png(path, marks: [mark]))
            let x = tool == .line ? 40 : 20
            let pixel = bitmap.colorAt(x: x, y: 30)?.usingColorSpace(.deviceRGB)
            try require((pixel?.redComponent ?? 0) > 0.65, "Missing stroke for \(tool)")
            if tool == .oval || tool == .rectangle {
                try require(bitmap.colorAt(x: 40, y: 30)!.blueComponent > 0.9, "Outlines must leave the center visible")
            }
            let mask = ImageMark.redaction(CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
            let covered = try self.bitmap(from: MarkupRender.png(path, marks: [mask, mark]))
            let black = covered.colorAt(x: x, y: 30)?.usingColorSpace(.deviceRGB)
            try require(black?.redComponent == 0 && black?.alphaComponent == 1, "Redaction must always draw last")
        }

        let greenInk = EditColor(red: 0, green: 1, blue: 0, opacity: 0)
        for tool in ImageMark.Tool.allCases {
            let mark = ImageMark(tool: tool, start: CGPoint(x: 0.15, y: 0.15),
                                 end: CGPoint(x: 0.85, y: 0.85), text: "Test", color: greenInk)
            let restoredMark = try JSONDecoder().decode(ImageMark.self, from: JSONEncoder().encode(mark))
            try require(restoredMark.color == greenInk, "Color must survive save and reload")
            let result = try bitmap(from: MarkupRender.png(path, marks: [restoredMark]))
            var strongest: CGFloat = 0
            for x in 0..<80 {
                for y in 0..<60 {
                    if let pixel = result.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                        strongest = max(strongest, pixel.greenComponent)
                    }
                }
            }
            try require(strongest > (tool == .highlight ? 0.5 : 0.85), "Missing chosen color on \(tool)")
            let middle = result.colorAt(x: 40, y: 30)!.usingColorSpace(.sRGB)!
            if tool == .redact {
                try require(middle.alphaComponent == 1 && middle.greenComponent > 0.95 && middle.blueComponent == 0,
                            "Redactions ignore alpha and replace source pixels")
            }
            if tool == .highlight {
                try require(middle.blueComponent > 0.5 && middle.blueComponent < 0.75, "Highlighter stays translucent")
            }
        }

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
                                             style: PresentationStyle(color: clear, shadowStrength: 0, cornerRadius: 12))
        let composed = try bitmap(from: png)
        try require(composed.pixelsWide == 448 && composed.pixelsHigh == 200, "Presentation should include both tiles and their spacing")
        try require(composed.colorAt(x: 5, y: 100)?.alphaComponent == 0 &&
                    composed.colorAt(x: 220, y: 100)?.alphaComponent == 0, "Padding and the gap should be transparent")
        try require(composed.colorAt(x: 120, y: 100)?.alphaComponent == 1 &&
                    composed.colorAt(x: 320, y: 100)?.alphaComponent == 1, "Both screenshots should render on the canvas")
        let square = try bitmap(from: PresentationRender.png([image, image], layout: presentation,
                              style: PresentationStyle(color: clear)))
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
