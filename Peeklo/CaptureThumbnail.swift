import AppKit

@MainActor
final class CaptureThumbnails {
    private struct Entry {
        let id: UUID
        let image: NSImage
        let open: () -> Void
        let edit: () -> Void
        let trash: () -> Bool
    }

    private var entries: [Entry] = []
    private let avatar: NSImage?
    private weak var arrivingCard: NSView?
    private weak var arrivingAvatar: PeekloAvatarView?
    private var panel: NSPanel?
    private var screen: NSScreen?
    private var hidden = false
    var onRemove: ((Set<UUID>) -> Void)?

    var windowNumber: Int? { panel.map(\.windowNumber).flatMap { $0 > 0 ? $0 : nil } }

    init(avatar: NSImage? = nil) {
        self.avatar = avatar ?? NSImage(named: "PeekloAvatar")
    }

    func show(_ image: NSImage, id: UUID, on screen: NSScreen, open: @escaping () -> Void, edit: (() -> Void)? = nil, trash: @escaping () -> Bool) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        self.screen = screen
        entries.append(Entry(id: id, image: image, open: open, edit: edit ?? open, trash: trash))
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
        if let card = arrivingCard, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let lift = CABasicAnimation(keyPath: "transform.translation.y")
            lift.fromValue = -10
            lift.toValue = 0
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.25
            fade.toValue = 1
            let arrival = CAAnimationGroup()
            arrival.animations = [lift, fade]
            arrival.duration = 0.19
            arrival.timingFunction = CAMediaTimingFunction(name: .easeOut)
            card.layer?.add(arrival, forKey: "arrival")
        }
        arrivingCard = nil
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
        let card = PreviewCard(frame: frame)
        let geometry = CaptureThumbnailLayout.Card(bounds: card.bounds)
        if isNew {
            card.wantsLayer = true
            arrivingCard = card
        }
        let preview = CaptureThumbnailButton(frame: geometry.image) { [weak self] in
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

        let edit = control("pencil", label: "Edit screenshot", frame: geometry.buttons[0]) { [weak self] in
            self?.dismiss(entry.id)
            entry.edit()
        }
        let close = control("xmark", label: "Dismiss thumbnail", frame: geometry.buttons[1]) { [weak self] in
            self?.dismiss(entry.id)
        }
        let trash = control("trash", label: "Move screenshot to Trash", frame: geometry.buttons[2]) { [weak self] in
            if entry.trash() { self?.dismiss(entry.id) }
        }
        trash.contentTintColor = .systemRed
        card.install(preview: preview, controls: [edit, close, trash])
        if let avatar {
            let badge = PeekloAvatarView(frame: geometry.badge, background: avatar)
            badge.setAccessibilityElement(false)
            card.addSubview(badge)
            if isNew { arrivingAvatar = badge }
        }
        return card
    }

    private func control(_ symbol: String, label: String, frame: CGRect,
                         action: @escaping () -> Void) -> NSButton {
        let button = CaptureThumbnailButton(frame: frame, invoke: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .semibold))
        button.contentTintColor = .labelColor
        button.setAccessibilityLabel(label)
        button.toolTip = label
        return button
    }
}

final class PreviewCard: NSView {
    private var controls: [NSGlassEffectView] = []
    private weak var preview: NSButton?
    private var tracking: NSTrackingArea?


    func install(preview: NSButton, controls: [NSButton]) {
        self.preview = preview
        wantsLayer = true
        self.controls = controls.map { button in
            let glass = NSGlassEffectView(frame: button.frame)
            glass.style = .regular
            glass.cornerRadius = button.frame.height / 2
            button.frame = glass.bounds
            button.autoresizingMask = [.width, .height]
            glass.contentView = button
            addSubview(glass)
            return glass
        }
        setHovered(false, animated: false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
        if let window {
            let location = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            setHovered(visibleRect.contains(location), animated: false)
        }
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    func setHovered(_ inside: Bool, animated: Bool = true) {
        let show = inside || NSWorkspace.shared.isVoiceOverEnabled || NSApp.isFullKeyboardAccessEnabled
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.13 : 0
            preview?.animator().alphaValue = show ? 0.9 : 1
            for glass in controls {
                (glass.contentView as? NSButton)?.isEnabled = show
                glass.animator().alphaValue = show ? 1 : 0
            }
        }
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
