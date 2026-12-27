import AppKit

@main
@MainActor
enum CaptureThumbnailSmoke {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard let screen = NSScreen.screens.first else { throw Failure("A Mac display is required") }
        let image = NSImage(size: NSSize(width: 320, height: 180))
        let window = app.keyWindow
        guard let avatar = NSImage(contentsOfFile: "PeekloAvatar.png") else { throw Failure("Missing Peeklo avatar asset") }
        let thumbnails = CaptureThumbnails(avatar: avatar)
        let board = NSPasteboard.withUniqueName()
        let clipboard = CaptureClipboard(pasteboard: board)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            thumbnails.dismissAll()
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }

        var opened = 0
        var trashAttempts: [UUID] = []
        var removed: [Set<UUID>] = []
        thumbnails.onRemove = { ids in
            removed.append(ids)
            try? clipboard.removePending(ids)
        }
        let ids = (0..<3).map { _ in UUID() }
        let pngs = (1...3).map { Data([UInt8($0)]) }
        let urls = ids.map { directory.appendingPathComponent("\($0).png") }
        for index in ids.indices {
            try pngs[index].write(to: urls[index])
            try clipboard.append(ids[index], url: urls[index])
            thumbnails.setHidden(true)
            thumbnails.show(image, id: ids[index], on: screen, open: { opened += 1 }, trash: {
                trashAttempts.append(ids[index])
                return index == 2
            })
            try require(visiblePanel == nil, "The new capture should stay hidden until capture ends")
            thumbnails.setHidden(false)
            if index == ids.count - 1 {
                guard let badge = cards.last?.subviews.first(where: { $0 is PeekloAvatarView }) else {
                    throw Failure("Missing thumbnail avatar")
                }
                try verifyRenderedBlink(badge)
            }
            let read = board.pasteboardItems?.compactMap { $0.data(forType: .png) }
            try require(read == Array(pngs[...index]), "Background reads between captures should preserve the batch")
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            try require(cards.count == index + 1, "Background reads should keep all previews visible")
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        let layout = CaptureThumbnailLayout(images: Array(repeating: image.size, count: 3), in: screen.visibleFrame)
        guard let panel = visiblePanel else { throw Failure("Thumbnail stack did not appear") }
        try require(panel.frame == layout.panel && cards.count == 3, "All three thumbnails should stay in the stack")
        try require(app.keyWindow === window, "Showing the thumbnail changed focus")
        for card in cards {
            guard let preview = card.subviews.first as? NSButton,
                  let badge = card.subviews.first(where: { $0 is PeekloAvatarView }),
                  let hover = card as? PreviewCard else { throw Failure("Missing preview") }
            try require(preview.image === image, "The avatar should be a separate preview layer")
            try require(badge.frame.midY == preview.frame.maxY && badge.frame.midX == preview.frame.midX,
                        "The avatar should sit halfway above the top edge")
            hover.setHovered(true, animated: false)
            let surfaces = card.subviews.compactMap { $0 as? NSGlassEffectView }
            let controls = surfaces.compactMap { $0.contentView as? NSButton }
            try require(surfaces.count == 3 && surfaces.allSatisfy {
                $0.style == .regular && $0.cornerRadius == $0.frame.height / 2 && $0.frame.midY == preview.frame.midY
            }, "Hover controls should use centered circular glass")
            try require(controls.map(\.toolTip) == ["Edit screenshot", "Dismiss thumbnail", "Move screenshot to Trash"],
                        "Hover actions should be ordered edit, dismiss and delete")
            try require(controls.allSatisfy { $0.isEnabled },
                        "All three controls should be centered and active on hover")
        }
        try require(board.pasteboardItems?.count == 3, "The clipboard should have three separate PNG items")
        let fileURLs = board.readObjects(forClasses: [NSURL.self],
                                        options: [.urlReadingFileURLsOnly: true]) as? [URL]
        try require(fileURLs == urls, "The clipboard should offer each capture as a distinct file")

        try require(thumbnails.windowNumber == panel.windowNumber, "Capture should be able to exclude the stack window")
        thumbnails.setHidden(true)
        try require(visiblePanel == nil, "The stack should hide during capture")
        try require(thumbnails.windowNumber == panel.windowNumber, "The hidden stack window should still be excludable")
        thumbnails.setHidden(false)
        try require(cards.count == 3, "Hiding for capture should preserve the stack")
        try require(removed.isEmpty && board.pasteboardItems?.count == 3, "Hiding for capture should keep the batch")

        guard let close = (cards[1].subviews[2] as? NSGlassEffectView)?.contentView as? NSButton else { throw Failure("Missing dismiss button") }
        try require(close.acceptsFirstMouse(for: nil), "Dismiss should respond while Peeklo is inactive")
        close.performClick(nil)
        try require(cards.count == 2 && opened == 0 && removed == [[ids[1]]], "Dismiss should remove only its preview")
        try require(board.pasteboardItems?.compactMap { $0.data(forType: .png) } == [pngs[0], pngs[2]],
                    "Dismissing a preview should drop that image from the batch")
        try require(clipboard.latestCapture == ids[2], "Dismissing an earlier preview should keep the latest image")

        for case let card as PreviewCard in cards { card.setHovered(true, animated: false) }
        guard let failedTrash = (cards[0].subviews[3] as? NSGlassEffectView)?.contentView as? NSButton,
              let trash = (cards[1].subviews[3] as? NSGlassEffectView)?.contentView as? NSButton,
              let lastClose = (cards[1].subviews[2] as? NSGlassEffectView)?.contentView as? NSButton else {
            throw Failure("Missing thumbnail controls")
        }
        try require(trash.toolTip == "Move screenshot to Trash" && trash.acceptsFirstMouse(for: nil),
                    "Trash should be labeled and respond while Peeklo is inactive")
        try require(cards[1].subviews[2].frame.maxX < cards[1].subviews[3].frame.minX && lastClose.isEnabled,
                    "Trash and dismiss should sit next to each other with separate hit targets")
        failedTrash.performClick(nil)
        try require(trashAttempts == [ids[0]] && cards.count == 2 && board.pasteboardItems?.count == 2,
                    "A failed deletion should preserve the preview and clipboard")
        trash.performClick(nil)
        let remaining = [pngs[0]]
        try require(trashAttempts == [ids[0], ids[2]] && cards.count == 1 && opened == 0 && removed.last == [ids[2]],
                    "A successful deletion should remove just that preview")
        try require(board.pasteboardItems?.compactMap { $0.data(forType: .png) } == remaining,
                    "Trash should remove the deleted image from the batch")
        try require(clipboard.latestCapture == ids[0], "Trash should update which image is latest")

        let pasted = clipboard.consumePasteShortcut()
        try require(pasted == [ids[0]], "Paste should consume the remaining batch")
        thumbnails.dismiss(pasted)
        try require(visiblePanel == nil && opened == 0, "Paste should dismiss the previews without opening them")
        try require(board.pasteboardItems?.compactMap { $0.data(forType: .png) } == remaining,
                    "The batch should still be available to paste again")
        try require(clipboard.consumePasteShortcut().isEmpty, "Repeating a paste should have no further previews to dismiss")
        try require(clipboard.latestCapture == ids[0], "Peeklo should still recognize its clipboard after a paste")

        let latest = UUID()
        let nextPNG = Data([4])
        let nextURL = directory.appendingPathComponent("\(latest).png")
        try nextPNG.write(to: nextURL)
        try clipboard.append(latest, url: nextURL)
        thumbnails.show(image, id: latest, on: screen, open: { opened += 1 }, trash: { false })
        try require(board.pasteboardItems?.count == 1, "The next capture should start a fresh clipboard batch")
        guard let preview = cards.first?.subviews.first as? NSButton else {
            throw Failure("Missing preview button")
        }
        preview.performClick(nil)
        try require(opened == 1 && visiblePanel == nil, "Clicking the preview should open that screenshot")
        try require((board.pasteboardItems ?? []).isEmpty && clipboard.latestCapture == nil,
                    "Opening the only preview should clear Peeklo's clipboard")

        try clipboard.append(latest, url: nextURL)
        thumbnails.show(image, id: latest, on: screen, open: { opened += 1 }, trash: { false })
        thumbnails.dismissAll()
        var edits = 0
        thumbnails.show(image, id: latest, on: screen, open: { opened += 1 }, edit: { edits += 1 }, trash: { false })
        guard let card = cards.first as? PreviewCard, let edit = (card.subviews[1] as? NSGlassEffectView)?.contentView as? NSButton else {
            throw Failure("Missing Edit button")
        }
        card.setHovered(true, animated: false)
        edit.performClick(nil)
        try require(edits == 1 && opened == 1 && visiblePanel == nil, "Edit should dismiss and enter markup")
        try require(removed.last == [latest] && (board.pasteboardItems ?? []).isEmpty,
                    "Dismissing all previews should clear their batch")
        let removals = removed.count
        thumbnails.dismissAll()
        thumbnails.dismiss(latest)
        try require(removed.count == removals, "Dismissing nothing should not report removals")

        try clipboard.append(latest, url: nextURL)
        board.clearContents()
        board.setString("Copied in another app", forType: .string)
        try clipboard.removePending([latest])
        try require(board.string(forType: .string) == "Copied in another app", "Trash should preserve an external copy")
        try require(clipboard.consumePasteShortcut().isEmpty, "Pasting an external copy should leave Peeklo's previews alone")
        clipboard.clear()
        try require(board.string(forType: .string) == "Copied in another app", "Clearing the stack should preserve external copies")
        print("Native avatar rendering, thumbnail controls, deletion, clipboard stacking, and external copies passed.")
    }

    private static var visiblePanel: NSPanel? {
        NSApp.windows.compactMap { $0 as? NSPanel }.first { $0.isVisible }
    }

    private static var cards: [NSView] {
        (visiblePanel?.contentView as? NSScrollView)?.documentView?.subviews ?? []
    }

    private static func verifyRenderedBlink(_ badge: NSView) throws {
        let open = try eyePixelCount(in: badge)
        try require(open > 0, "Eyes should be painted over the avatar before the blink")
        var minimum = open
        let deadline = Date().addingTimeInterval(CaptureAvatarBlink.duration + 0.15)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            minimum = min(minimum, try eyePixelCount(in: badge))
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            try require(minimum == open, "Reduce Motion should keep the eyes still")
        } else {
            try require(minimum < open / 2, "The rendered eyes should become visibly smaller during the blink")
        }
        try require(try eyePixelCount(in: badge) == open, "The rendered eyes should reopen after the blink")
    }

    private static func eyePixelCount(in badge: NSView) throws -> Int {
        guard let bitmap = badge.bitmapImageRepForCachingDisplay(in: badge.bounds) else {
            throw Failure("Could not render the thumbnail avatar")
        }
        badge.cacheDisplay(in: badge.bounds, to: bitmap)
        var count = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      color.alphaComponent > 0.95 else { continue }
                if color.redComponent > 0.9 && color.redComponent > color.blueComponent { count += 1 }
            }
        }
        return count
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(message) }
    }

}
