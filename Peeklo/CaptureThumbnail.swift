import AppKit

@MainActor
final class CaptureThumbnails {
    private struct Entry {
        let id: UUID
        let image: NSImage
        let open: () -> Void
        let trash: () -> Bool
    }

    private var entries: [Entry] = []
    private let avatar: NSImage?
    private weak var arrivingAvatar: PeekloAvatarView?
    private var panel: NSPanel?
    private var screen: NSScreen?
    private var hidden = false
    var onRemove: ((Set<UUID>) -> Void)?

    var windowNumber: Int? { panel.map(\.windowNumber).flatMap { $0 > 0 ? $0 : nil } }

    init(avatar: NSImage? = nil) {
        self.avatar = avatar ?? NSImage(named: "PeekloAvatar")
    }

    func show(_ image: NSImage, id: UUID, on screen: NSScreen, open: @escaping () -> Void, trash: @escaping () -> Bool) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        self.screen = screen
        entries.append(Entry(id: id, image: image, open: open, trash: trash))
        updatePanel(newCapture: id)
    }

    func dismiss(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries.remove(at: index)
        updatePanel()
        onRemove?([id])
    }

    func dismiss(_ ids: Set<UUID>) {
        let removed = ids.intersection(entries.map(\.id))
        guard !removed.isEmpty else { return }
        entries.removeAll { removed.contains($0.id) }
        updatePanel()
        onRemove?(removed)
    }

    func setHidden(_ hidden: Bool) {
        self.hidden = hidden
        if hidden { panel?.orderOut(nil) }
        else { presentPanel() }
    }

    func dismissAll() {
        let removed = Set(entries.map(\.id))
        entries.removeAll()
        panel?.close()
        panel = nil
        if !removed.isEmpty { onRemove?(removed) }
    }

    private func updatePanel(newCapture: UUID? = nil) {
        guard !entries.isEmpty, let screen else {
            panel?.close()
            panel = nil
            return
        }
        let layout = CaptureThumbnailLayout(images: entries.map { $0.image.size }, in: screen.visibleFrame)
        let panel = panel ?? makePanel(frame: layout.panel)
        let previousOffset = (panel.contentView as? NSScrollView)?.contentView.bounds.minY ?? 0
        self.panel = panel
        panel.setFrame(layout.panel, display: false)

        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: layout.panel.size))
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = layout.contentHeight > layout.panel.height
        let document = CaptureThumbnailDocument(frame: CGRect(x: 0, y: 0, width: layout.panel.width,
                                                              height: layout.contentHeight))
        for (entry, frame) in zip(entries, layout.cards) {
            document.addSubview(makeCard(entry, frame: frame, isNew: entry.id == newCapture))
        }
        scroll.documentView = document
        panel.contentView = scroll
        let lastOffset = max(0, layout.contentHeight - scroll.contentSize.height)
        let offset = newCapture != nil ? lastOffset : min(previousOffset, lastOffset)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: offset))
        scroll.reflectScrolledClipView(scroll.contentView)
        if !hidden { presentPanel() }
    }

    private func presentPanel() {
        panel?.orderFrontRegardless()
        arrivingAvatar?.blink()
        arrivingAvatar = nil
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    private func makeCard(_ entry: Entry, frame: CGRect, isNew: Bool) -> NSView {
        let card = NSView(frame: frame)
        let preview = CaptureThumbnailButton(frame: card.bounds) { [weak self] in
            self?.dismiss(entry.id)
            entry.open()
        }
        preview.image = entry.image
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.setAccessibilityLabel("Open captured screenshot")
        preview.toolTip = "Open screenshot in Peeklo"
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        preview.layer?.cornerRadius = 10
        preview.layer?.masksToBounds = true
        card.addSubview(preview)

        let close = control("xmark", label: "Dismiss thumbnail", rightInset: 4, in: card.bounds) { [weak self] in
            self?.dismiss(entry.id)
        }
        let trash = control("trash", label: "Move screenshot to Trash", rightInset: 32, in: card.bounds) { [weak self] in
            if entry.trash() { self?.dismiss(entry.id) }
        }
        if let avatar {
            let inset: CGFloat = 6
            let size = min(34, close.frame.minY - inset - 4)
            let badge = PeekloAvatarView(frame: CGRect(x: inset, y: inset, width: size, height: size),
                                               background: avatar)
            badge.setAccessibilityElement(false)
            preview.addSubview(badge)
            if isNew { arrivingAvatar = badge }
        }
        card.addSubview(trash)
        card.addSubview(close)
        return card
    }

    private func control(_ symbol: String, label: String, rightInset: CGFloat, in bounds: CGRect,
                         action: @escaping () -> Void) -> NSButton {
        let size: CGFloat = 24
        let frame = CGRect(x: bounds.maxX - rightInset - size, y: bounds.maxY - 4 - size, width: size, height: size)
        let button = CaptureThumbnailButton(frame: frame, invoke: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.contentTintColor = .white
        button.setAccessibilityLabel(label)
        button.toolTip = label
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        button.layer?.cornerRadius = size / 2
        return button
    }
}

private final class CaptureThumbnailDocument: NSView {
    override var isFlipped: Bool { true }
}

private final class CaptureThumbnailButton: NSButton {
    let invoke: () -> Void

    init(frame: CGRect, invoke: @escaping () -> Void) {
        self.invoke = invoke
        super.init(frame: frame)
        imagePosition = .imageOnly
        isBordered = false
        target = self
        action = #selector(activate)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func activate() { invoke() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
