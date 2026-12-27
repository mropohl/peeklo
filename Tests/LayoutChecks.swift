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
            precondition((166...224).contains(card.width) && (110...164).contains(card.height))
            let geometry = CaptureThumbnailLayout.Card(bounds: CGRect(origin: .zero, size: card.size))
            precondition(geometry.badge.midY == geometry.image.maxY && geometry.badge.midX == geometry.image.midX)
            precondition(geometry.badge.maxY == card.height && geometry.buttons.count == 3)
            precondition(geometry.buttons[1].midX == geometry.image.midX)
            for button in geometry.buttons {
                precondition(geometry.image.contains(button) && button.midY == geometry.image.midY)
                precondition(button.width == 42 && !geometry.badge.intersects(button))
            }
            precondition(geometry.buttons[0].maxX < geometry.buttons[1].minX)
            precondition(geometry.buttons[1].maxX < geometry.buttons[2].minX)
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

        precondition(PermissionAction(granted: false, alreadyAsked: false) == .request)
        precondition(PermissionAction(granted: false, alreadyAsked: true) == .openSettings)
        precondition(PermissionAction(granted: true, alreadyAsked: false) == .granted)
        precondition(PermissionAction(granted: true, alreadyAsked: true) == .granted)

        let intro = CaptureIntro.self
        precondition(intro.shouldPlay(firstRun: true, seen: false, savedStep: nil, reduceMotion: false, voiceOver: false))
        precondition(!intro.shouldPlay(firstRun: true, seen: true, savedStep: nil, reduceMotion: false, voiceOver: false))
        precondition(!intro.shouldPlay(firstRun: true, seen: false, savedStep: 0, reduceMotion: false, voiceOver: false))
        precondition(!intro.shouldPlay(firstRun: true, seen: false, savedStep: 1, reduceMotion: false, voiceOver: false))
        precondition(intro.shouldPlay(firstRun: false, seen: true, savedStep: nil, reduceMotion: false, voiceOver: false))
        precondition(!intro.shouldPlay(firstRun: false, seen: true, savedStep: nil, reduceMotion: true, voiceOver: false))
        precondition(!intro.shouldPlay(firstRun: true, seen: false, savedStep: nil, reduceMotion: false, voiceOver: true))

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
            precondition(layout.canvas.minY == toolbar.bottom + 16 && layout.canvas.maxY == size.height - 24)
            precondition(withStatus.canvas.minY > layout.canvas.minY)
            for state in [layout, withStatus] {
                let sidebar = state.sidebar
                precondition(sidebar.width >= 204 && sidebar.width <= 288)
                precondition(sidebar.maxX == size.width - inset && state.canvas.minX == inset)
                precondition(state.canvas.minY == sidebar.minY && state.canvas.maxY == sidebar.maxY)
                precondition(abs(sidebar.minX - state.canvas.maxX - inset) < 0.000001)
                precondition(state.canvas.width >= 196 && state.canvas.contains(state.imageArea))
            }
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
        try reopened.save(nil, for: original)
        let reset = try reopened.layout(for: original)
        precondition(reset == nil)
        try reopened.save(nil, for: original)
        try reopened.save(marked, for: original)
        let undoneReset = try reopened.layout(for: original)
        precondition(undoneReset == marked)
        let wallpaperAfterReset = try Data(contentsOf: reopened.wallpaperURL(wallpaper))
        precondition(wallpaperAfterReset == data)

        var history = ScreenshotHistory()
        let originalMarks = marked.marks!
        let source = ScreenshotHistory.Change(source: originalMarks)
        let painted = ScreenshotHistory.Change(source: originalMarks, overlay: originalMarks)
        history.record(from: .init(), to: source)
        history.record(from: source, to: painted)
        var cardAppearance = SavedLayout(screenshots: [original]).appearance
        precondition(cardAppearance.padding == 0 && cardAppearance.corners == 0 && cardAppearance.shadowStrength == 0)
        cardAppearance.padding = 73
        cardAppearance.corners = 6
        cardAppearance.shadowStrength = 80
        cardAppearance.wallpaper = .bundled("Prism")
        let custom = cardAppearance
        cardAppearance.resetLayout()
        precondition(cardAppearance.padding == 0 && cardAppearance.corners == 0 && cardAppearance.shadowStrength == 0)
        precondition(cardAppearance.wallpaper == custom.wallpaper && cardAppearance.color == custom.color)
        cardAppearance = custom
        cardAppearance.resetBackground()
        precondition(cardAppearance.wallpaper == nil && cardAppearance.padding == custom.padding && cardAppearance.corners == custom.corners)
        precondition(history.undoTarget == source)
        history.didApply(redo: false)
        precondition(history.undoTarget == .init() && history.redoTarget == painted)
        history.didApply(redo: true)
        history.record(from: painted, to: .init())
        precondition(history.undoTarget == painted)
        history.didApply(redo: false)
        precondition(history.redoTarget == .init())
        let cropSize = CGSize(width: 400, height: 300)
        let crop = ScreenshotCrop.adjust(ScreenshotCrop.full, x: -1, y: -1,
                                         delta: CGSize(width: 100, height: 60), frame: cropSize)
        precondition(ScreenshotCrop.pixels(crop, size: cropSize) == CGRect(x: 100, y: 60, width: 300, height: 240))
        let moved = ScreenshotCrop.adjust(crop, x: 0, y: 0, delta: CGSize(width: -500, height: -800), frame: cropSize)
        precondition(moved.origin == .zero && moved.size == crop.size)
        checkCropRatios()
        var cropped = painted
        cropped.crop = crop
        history.record(from: painted, to: cropped)
        precondition(history.redoTarget == nil)
        precondition(history.undoTarget == painted)
        history.didApply(redo: false)
        precondition(history.redoTarget == cropped)
        var reopenedHistory = ScreenshotHistory()
        reopenedHistory.removedSavedMark(before: source, after: .init())
        precondition(reopenedHistory.undoTarget == nil && reopenedHistory.redoTarget == source)
        precondition(EditColor.parse(" #77cAFA ")?.hex == "#77CAFA")
        precondition(EditColor.parse("zzz") == nil)
    }

    static func checkCropRatios() {
        for pixels in [CGSize(width: 1920, height: 1080), CGSize(width: 883, height: 1325)] {
            let frame = CGSize(width: pixels.width / 3, height: pixels.height / 3)
            let initial = CGRect(x: 0.1, y: 0.2, width: 0.7, height: 0.62)
            for preset in ScreenshotCrop.Ratio.allCases {
                let start = preset.fit(initial, pixels: pixels)
                if preset == .free { precondition(start == initial) }
                if preset == .original { precondition(abs(start.width - start.height) < 1e-8) }
                let step = preset.block.map { $0.width / (pixels.width * start.width) }
                for x in -1...1 {
                    for y in -1...1 {
                        for d: CGFloat in [-3000, -51, 0, 39, 3000] {
                            let rect = ScreenshotCrop.adjust(start, x: x, y: y, delta: CGSize(width: d, height: d / 2),
                                                             frame: frame, locked: true, pixelStep: step)
                            precondition(!rect.isEmpty && ScreenshotCrop.full.insetBy(dx: -1e-8, dy: -1e-8).contains(rect))
                            precondition(abs(rect.width / rect.height - start.width / start.height) < 1e-8)
                            if x != 0 || y != 0 {
                                precondition(abs(rect.midX - start.midX - CGFloat(x) * (rect.width - start.width) / 2) < 1e-8)
                                precondition(abs(rect.midY - start.midY - CGFloat(y) * (rect.height - start.height) / 2) < 1e-8)
                            }
                            if let block = preset.block {
                                let result = ScreenshotCrop.pixels(rect, size: pixels)
                                precondition(result.width * block.height == result.height * block.width)
                            }
                        }
                    }
                }
            }
        }
    }
}
