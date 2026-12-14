import Foundation

@main
enum LayoutChecks {
    static func main() {
        let toolbar = WindowToolbarLayout.self
        let minimumWidth = toolbar.searchWidth(for: 460)
        let textWidth = minimumWidth - 2 * toolbar.glassInset - 2 * toolbar.searchPadding
            - 2 * toolbar.searchSpacing - toolbar.searchIconWidth - toolbar.searchClearWidth
        precondition(toolbar.height == 38)
        precondition(toolbar.titleSize == 24)
        precondition(toolbar.sideInset == 20)
        precondition(toolbar.searchSpacing >= 8 && textWidth >= 54)

        let visibleDisplay = CGRect(x: -1500, y: 36, width: 1500, height: 916)
        let thumbnailSizes = [CGSize(width: 1920, height: 1080), CGSize(width: 100, height: 1920),
                              CGSize(width: 2560, height: 120), CGSize(width: 24, height: 24)]
        let thumbnails = CaptureThumbnailLayout(images: thumbnailSizes, in: visibleDisplay)
        precondition(thumbnails.panel.maxX == visibleDisplay.maxX - 18 && thumbnails.panel.minY == visibleDisplay.minY + 18)
        precondition(visibleDisplay.contains(thumbnails.panel))
        precondition(thumbnails.cards.count == thumbnailSizes.count)
        for (index, card) in thumbnails.cards.enumerated() {
            precondition((64...224).contains(card.width) && (56...144).contains(card.height))
            precondition(card.maxX == thumbnails.panel.width)
            if index > 0 { precondition(card.minY == thumbnails.cards[index - 1].maxY + 8) }
        }
        let overflow = CaptureThumbnailLayout(images: Array(repeating: thumbnailSizes[0], count: 20), in: visibleDisplay)
        precondition(overflow.cards.count == 20 && overflow.contentHeight > overflow.panel.height)
        precondition(visibleDisplay.contains(overflow.panel))

        let blink = CaptureAvatarBlink.self
        let closedTime = blink.delay + blink.closingDuration + blink.closedDuration / 2
        let midClose = blink.eyeScale(at: blink.delay + blink.closingDuration / 2)
        let midOpen = blink.eyeScale(at: blink.duration - blink.openingDuration / 2)
        precondition(blink.eyeScale(at: 0) == 1 && blink.eyeScale(at: blink.delay) == 1)
        precondition(blink.eyeScale(at: closedTime) < 0.2)
        precondition((0.4...0.7).contains(midClose) && abs(midClose - midOpen) < 0.000001)
        precondition(blink.eyeScale(at: blink.duration) == 1 && blink.eyeScale(at: blink.duration + 1) == 1)

        let steps = CaptureSetupStep.allCases
        precondition(steps == [.screenAccess, .shortcut])
        precondition(CaptureSetupStep(resuming: 2) == .shortcut)
        for (index, step) in steps.enumerated() {
            precondition(CaptureSetupStep(rawValue: step.rawValue) == step)
            precondition(step.previous == (index > 0 ? steps[index - 1] : nil))
            precondition(step.next == (index + 1 < steps.count ? steps[index + 1] : nil))
        }

        let sizes = [CGSize(width: 460, height: 390), CGSize(width: 640, height: 500),
                     CGSize(width: 1000, height: 720), CGSize(width: 1700, height: 1000)]
        let images = [CGSize(width: 392, height: 596), CGSize(width: 1920, height: 1080),
                      CGSize(width: 616, height: 616), CGSize(width: 1800, height: 180)]
        let placement = CGRect(x: 80, y: 70, width: 100, height: 100)
        let canvas = CGSize(width: 260, height: 250)
        precondition(ScreenshotDetailLayout.markupPoint(CGPoint(x: 55, y: 195), in: canvas, imageFrame: placement)
                     == CGPoint(x: -0.25, y: 1.25))
        precondition(ScreenshotDetailLayout.markupPoint(CGPoint(x: -20, y: 270), in: canvas, imageFrame: placement)
                     == CGPoint(x: -0.8, y: 1.8))
        for size in sizes {
            let inset = toolbar.sideInset
            let layout = ScreenshotDetailLayout(size: size, toolbarHeight: toolbar.bottom)
            let withStatus = ScreenshotDetailLayout(size: size, toolbarHeight: toolbar.bottom + 26)
            let metadata = layout.metadata
            precondition(metadata == withStatus.metadata)
            precondition(metadata.maxX == size.width - inset && metadata.minY == toolbar.bottom + 16)
            precondition(metadata.maxY == size.height - 24)
            precondition(!layout.canvas.intersects(metadata))
            precondition(layout.canvas.minY == metadata.minY)
            precondition(layout.canvas.minX == inset && layout.canvas.maxY == metadata.maxY)
            precondition(withStatus.canvas.minY > layout.canvas.minY)
            precondition(layout.canvas.width >= 200)
            let source = CGSize(width: 200, height: 100)
            let drawing = CGRect(x: -30, y: -10, width: 260, height: 140)
            let imageFrame = layout.fit(source, markupBounds: drawing)
            let scale = imageFrame.width / source.width
            let fitted = CGRect(x: imageFrame.minX + drawing.minX * scale, y: imageFrame.minY + drawing.minY * scale,
                                width: drawing.width * scale, height: drawing.height * scale)
            let available = layout.imageArea.insetBy(dx: -0.000001, dy: -0.000001)
            precondition(fitted.minX >= available.minX && fitted.maxX <= available.maxX)
            precondition(fitted.minY >= available.minY && fitted.maxY <= available.maxY)
            precondition(abs(fitted.midY - layout.imageArea.midY) < 0.000001)

            for state in [layout, withStatus] {
                let area = state.imageArea
                let padding = area.minX - state.canvas.minX
                precondition((20...40).contains(padding))
                precondition(abs(state.canvas.maxY - padding - area.maxY) < 0.000001)
                precondition(abs(area.midY - state.canvas.midY) < 0.000001)
                if min(state.canvas.width, state.canvas.height) >= 320 { precondition(padding == 40) }
                for image in images {
                    let frame = state.fit(image)
                    precondition(abs(frame.width / frame.height - image.width / image.height) < 0.000001)
                    precondition(frame.width <= area.width + 0.000001 && frame.height <= area.height + 0.000001)
                    precondition(min(abs(frame.width - area.width), abs(frame.height - area.height)) < 0.000001)
                    precondition(abs(frame.midX - state.canvas.midX) < 0.000001)
                    precondition(abs(frame.midY - area.midY) < 0.000001)
                }
            }
        }
        let first = UUID()
        let second = UUID()
        let third = UUID()
        let order = [first, second, third]
        precondition(ScreenshotNavigation.next.neighbor(of: first, in: order) == second)
        precondition(ScreenshotNavigation.previous.neighbor(of: third, in: order) == second)
        precondition(ScreenshotNavigation.previous.neighbor(of: first, in: order) == nil)
        precondition(ScreenshotNavigation.next.neighbor(of: third, in: order) == nil)
        precondition(ScreenshotNavigation.next.neighbor(of: first, in: [first, third]) == third)
        precondition(ScreenshotNavigation.next.neighbor(of: UUID(), in: order) == nil)
        let pieces = [CGSize(width: 260, height: 48), CGSize(width: 160, height: 180),
                      CGSize(width: 210, height: 64)]
        for arrangement in PresentationLayout.Arrangement.allCases {
            let layout = PresentationLayout(images: pieces, arrangement: arrangement, padding: 40)
            let unpadded = PresentationLayout(images: pieces, arrangement: arrangement, padding: 0)
            precondition(layout.size == CGSize(width: unpadded.size.width + 80, height: unpadded.size.height + 80))
            for (index, frame) in layout.frames.enumerated() {
                if arrangement != .grid { precondition(frame.size == pieces[index]) }
                precondition(abs(frame.width / frame.height - pieces[index].width / pieces[index].height) < 0.000001)
                precondition(frame.minX >= 40 && frame.maxX <= layout.size.width - 40)
                precondition(frame.minY >= 40 && frame.maxY <= layout.size.height - 40)
                precondition(!layout.frames[..<index].contains { $0.intersects(frame) })
            }
            precondition(layout.exportSize.width <= 4096 && layout.exportSize.height <= 4096)
        }
        let manyPieces = PresentationLayout(images: Array(repeating: pieces[0], count: 70), arrangement: .row, padding: 0)
        precondition(manyPieces.frames.count == 70 && manyPieces.exportSize.width == 4096)
        let retina = PresentationLayout(images: [CGSize(width: 2880, height: 1800)], arrangement: .row, padding: 0)
        precondition(retina.exportSize == CGSize(width: 2880, height: 1800))
        let masonry = PresentationLayout(images: pieces, arrangement: .grid, padding: 24, spans: [1, 3, 2])
        precondition(masonry.frames[0].width < masonry.frames[2].width && masonry.frames[2].width < masonry.frames[1].width)
        precondition(masonry.frames[0].minY == masonry.frames[1].minY)
        for (index, frame) in masonry.frames.enumerated() {
            precondition(!masonry.frames[..<index].contains { $0.intersects(frame) })
            precondition(frame.minX >= 24 && frame.maxX <= masonry.size.width - 24)
            precondition(frame.minY >= 24 && frame.maxY <= masonry.size.height - 24)
        }
        let reordered = PresentationLayout(images: [pieces[2], pieces[0], pieces[1]], arrangement: .grid,
                                           padding: 24, spans: [2, 1, 3])
        precondition(reordered.frames.first?.origin == CGPoint(x: 24, y: 24))
        precondition(reordered.frames[0].width == masonry.frames[2].width)
        do { try checkLayoutPersistence() }
        catch { preconditionFailure(error.localizedDescription) }
        print("Toolbar, capture, canvas, masonry sizing, Retina export, and layout persistence checks passed.")
    }

    private static func checkLayoutPersistence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LayoutStore(root: root)
        let original = UUID()
        let added = UUID()
        let absent = try store.layout(for: original)
        precondition(absent == nil)

        let data = Data([8, 0, 2, 4])
        let wallpaper = try store.importWallpaper(data)
        var appearance = LayoutAppearance(arrangement: .grid, padding: 55, corners: 20, shadowStrength: 65)
        appearance.wallpaper = .imported(wallpaper)
        let draft = SavedLayout(screenshots: [added, original], spans: [added: 3], appearance: appearance)
        try store.save(draft, for: original)
        try store.savePresets([LayoutPreset(name: "Showcase", appearance: appearance, tileSpans: [3, 2])])

        let reopened = LayoutStore(root: root)
        let restored = try reopened.layout(for: original)
        let presets = try reopened.presets()
        let restoredWallpaper = try Data(contentsOf: reopened.wallpaperURL(wallpaper))
        precondition(restored == draft && presets.count == 1 && presets[0].appearance == appearance && presets[0].tileSpans == [3, 2])
        precondition(restoredWallpaper == data)
        let legacyData = Data("""
            {"screenshots":["\(original.uuidString)"],"spans":[],"appearance":{"arrangement":"Row","padding":40,"corners":12,"shadowStrength":40,"color":{"red":1,"green":1,"blue":1,"opacity":1}}}
            """.utf8)
        let legacy = try JSONDecoder().decode(SavedLayout.self, from: legacyData)
        precondition(legacy.marks == nil && legacy.screenshots == [original])
        var marked = draft
        marked.marks = [ImageMark(tool: .arrow, start: .zero, end: CGPoint(x: 0.5, y: 0.4), extendsCanvas: true)]
        try reopened.save(marked, for: original)
        let combined = try reopened.layout(for: original)
        precondition(combined == marked && combined?.appearance == appearance)
        let surviving = marked.retaining([original], fallback: original)
        precondition(surviving.screenshots == [original] && surviving.spans.isEmpty && surviving.marks == marked.marks)
        try reopened.savePresets([])
        let stillSaved = try reopened.layout(for: original)
        precondition(stillSaved == marked)
    }
}
