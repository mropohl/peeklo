import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class HotKey {
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let perform: () -> Void

    init(perform: @escaping () -> Void) {
        self.perform = perform
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context -> OSStatus in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { owner.perform() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(useSystemChord: Bool) -> OSStatus {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        let modifiers = cmdKey | shiftKey | (useSystemChord ? 0 : optionKey)
        let identifier = EventHotKeyID(signature: 0x5045454B, id: 1)
        return RegisterEventHotKey(UInt32(kVK_ANSI_4), UInt32(modifiers), identifier, GetApplicationEventTarget(), 0, &registration)
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        handler = nil
    }
}

@MainActor
final class Desktop: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSWindowDelegate {
    let library = LibraryController()
    private var window: NSWindow?
    private var setupWindow: NSWindow?
    private var welcome: WelcomeWindow?
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var captureSession: RegionCapture?
    private let captureThumbnails = CaptureThumbnails()
    private let captureClipboard = CaptureClipboard()
    private lazy var capturePasteMonitor = CapturePasteMonitor { [weak self] in
        guard let self else { return }
        captureThumbnails.dismiss(captureClipboard.consumePasteShortcut())
    }
    private var capturePrivacyObservation: AnyCancellable?
    private var systemCapture: Process?
    private var isCapturing = false
    private var pendingScreenshot: UUID?
    private var didFinishLaunching = false
    private var hasCompletedSetup: Bool { UserDefaults.standard.bool(forKey: "captureSetupSeen") }

    static func launch() {
        let app = NSApplication.shared
        let desktop = Desktop()
        app.delegate = desktop
        withExtendedLifetime(desktop) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let loginLaunch = LoginItem.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)
        createMainMenu()
        captureThumbnails.onRemove = { [weak self] in self?.dropFromClipboardBatch($0) }
        capturePrivacyObservation = library.$privacyMode.sink { [weak self] isPrivate in
            if isPrivate { self?.captureClipboard.clear() }
        }
        hotKey = HotKey { [weak self] in self?.capture() }
        applyShortcut(library.useSystemChord)
        library.changeShortcut = { [weak self] in self?.applyShortcut($0) }
        library.didRestore = { [weak self] in
            guard let self else { return }
            captureThumbnails.dismissAll()
            captureClipboard.clear()
            pendingScreenshot = nil
            capturePasteMonitor.stop()
            startPasteMonitorIfEnabled()
        }
        library.startBackupSchedule()
        didFinishLaunching = true
        if hasCompletedSetup {
            createStatusItem()
            startPasteMonitorIfEnabled()
            if !loginLaunch || pendingScreenshot != nil {
                openGalleryOrPendingScreenshot()
            }
        } else {
            showCaptureSetup()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        capturePasteMonitor.stop()
        captureThumbnails.onRemove = nil
        captureThumbnails.dismissAll()
        window?.delegate = nil
        setupWindow?.delegate = nil
        hotKey?.stop()
        if let systemCapture, systemCapture.isRunning { systemCapture.terminate() }
    }

    func applicationDidResignActive(_ notification: Notification) {
        if welcome != nil { revealSetup() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        startPasteMonitorIfEnabled()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let id = urls.compactMap(ScreenshotLink.id(from:)).first else { return }
        if didFinishLaunching && hasCompletedSetup && setupWindow == nil { openScreenshot(id) }
        else { pendingScreenshot = id }
    }

    private func openGalleryOrPendingScreenshot() {
        if let pendingScreenshot {
            self.pendingScreenshot = nil
            openScreenshot(pendingScreenshot)
        } else {
            showWindow()
        }
    }

    private func showCaptureSetup(permissionRecovery: Bool = false) {
        guard setupWindow == nil else { showWindow(); return }
        guard !isCapturing else { return }

        let firstRun = !hasCompletedSetup
        let defaults = UserDefaults.standard
        let savedStep = defaults.object(forKey: "captureSetupStep") as? Int
        let initialStep: CaptureSetupStep = firstRun && !permissionRecovery && CGPreflightScreenCaptureAccess()
            ? CaptureSetupStep(resuming: savedStep ?? 0) : .screenAccess
        let setup = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 568, height: 548),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
        setup.title = "Peeklo Setup"
        setup.isReleasedWhenClosed = false
        setup.isOpaque = false
        setup.backgroundColor = .clear
        setup.delegate = self
        setup.contentView = NSHostingView(rootView: CaptureSetupView(
            library: library,
            initialStep: initialStep,
            permissionRecovery: permissionRecovery,
            stepChanged: { if firstRun { defaults.set($0.rawValue, forKey: "captureSetupStep") } },
            complete: { [weak self] in self?.finishCaptureSetup() }
        ))
        setup.center()
        setupWindow = setup
        captureThumbnails.setHidden(true)
        window?.orderOut(nil)
        // Visibility is persisted by macOS. Only disable the menu during setup.
        statusItem?.button?.isEnabled = false
        let playIntro = CaptureIntro.shouldPlay(
            firstRun: firstRun, seen: defaults.bool(forKey: "peekloIntroSeen"), savedStep: savedStep,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            voiceOver: NSWorkspace.shared.isVoiceOverEnabled
        )
        if firstRun { defaults.set(true, forKey: "peekloIntroSeen") }
        if playIntro, !permissionRecovery, let screen = setup.screen ?? NSScreen.main {
            let intro = WelcomeWindow(screen: screen) { [weak self] in self?.revealSetup() }
            welcome = intro
            intro.alphaValue = 0
            showWindow()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                intro.animator().alphaValue = 1
            }
        } else { showWindow() }
    }

    private func revealSetup() {
        guard let intro = welcome, let setup = setupWindow else { return }
        welcome = nil
        intro.skip = nil
        intro.ignoresMouseEvents = true
        setup.alphaValue = 0
        setup.animationBehavior = .none
        setup.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.24
            intro.animator().alphaValue = 0
            setup.animator().alphaValue = 1
        } completionHandler: {
            intro.close()
        }
    }

    private func finishCaptureSetup() {
        UserDefaults.standard.set(true, forKey: "captureSetupSeen")
        UserDefaults.standard.removeObject(forKey: "captureSetupStep")
        setupWindow?.performClose(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing === window {
            // Only a real close should hide the Dock icon. Capture temporarily orders the gallery out.
            if setupWindow == nil {
                statusItem?.isVisible = true
                NSApp.setActivationPolicy(.accessory)
            }
            return
        }
        guard closing === setupWindow else { return }
        welcome?.close()
        welcome = nil
        setupWindow = nil
        startPasteMonitorIfEnabled()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if hasCompletedSetup {
                captureThumbnails.setHidden(false)
                if statusItem == nil { createStatusItem() }
                statusItem?.button?.isEnabled = true
                openGalleryOrPendingScreenshot()
            } else {
                NSApp.terminate(nil)
            }
        }
    }

    private func openScreenshot(_ id: UUID) {
        guard let shot = library.shots.first(where: { $0.id == id }) else {
            showLibrary()
            library.notice = "This screenshot isn’t in your Peeklo gallery."
            return
        }
        showDetail(shot)
    }

    @objc func showLibrary() {
        guard setupWindow == nil else { showWindow(); return }
        library.isMarkingUp = false
        library.presentationIDs = nil
        library.preview = nil
        showWindow()
    }

    private func showWindow() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if let setupWindow {
            (welcome ?? setupWindow).makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard hasCompletedSetup else { showCaptureSetup(); return }
        if window == nil {
            let main = GalleryWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                backing: .buffered, defer: false)
            main.title = "Peeklo"
            main.titleVisibility = .hidden
            main.titlebarAppearsTransparent = true
            main.cancelAction = { [weak self] in self?.cancelWindowAction() == true }
            main.browseAction = { [weak self] direction in self?.browseScreenshot(direction) == true }
            main.isReleasedWhenClosed = false
            main.delegate = self
            main.minSize = NSSize(width: 460, height: 390)
            main.isOpaque = false
            main.backgroundColor = .clear
            let searchFocus = GallerySearchFocus()
            main.searchFocus = searchFocus
            let hosting = GalleryHostingView(rootView: GalleryView(
                library: library, capture: { [weak self] in self?.capture() },
                importImages: { [weak self] in self?.importImages() },
                open: { [weak self] shot, thumbnail in self?.showDetail(shot, thumbnail: thumbnail) },
                openCaptureSetup: { [weak self] in self?.showCaptureSetup() },
                searchFocus: searchFocus
            ))
            hosting.autoresizingMask = [.width, .height]
            main.contentView = hosting
            main.initialFirstResponder = hosting
            main.setFrameAutosaveName("PeekloGallery")
            if !main.setFrameUsingName("PeekloGallery") { main.center() }
            window = main
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showDetail(_ shot: Shot, thumbnail: CGImage? = nil) {
        captureThumbnails.dismiss(shot.id)
        library.isMarkingUp = true
        library.presentationIDs = nil
        let quickImage = ShotFiles.cachedGalleryThumbnail(of: library.files.image(for: shot.id))
        library.preview = ScreenshotPreview(id: shot.id, quickImage: quickImage,
                                            navigationOrder: library.previewOrder(for: shot.id), openingImage: thumbnail,
                                            openingVersion: library.galleryVersions[shot.id, default: 0])
        showWindow()
    }

    private func browseScreenshot(_ direction: ScreenshotNavigation) -> Bool {
        guard let preview = library.preview, !preview.closing, !preview.cropping, library.presentationIDs == nil else { return false }
        let available = Set(library.shots.map(\.id))
        let order = preview.navigationOrder.filter { available.contains($0) }
        if let id = direction.neighbor(of: preview.id, in: order) {
            captureThumbnails.dismiss(id)
            let quickImage = ShotFiles.cachedGalleryThumbnail(of: library.files.image(for: id))
            library.preview = ScreenshotPreview(id: id, quickImage: quickImage, navigationOrder: order)
        }
        return true
    }

    private func closePreview() -> Bool {
        guard library.preview != nil, window?.attachedSheet == nil else { return false }
        if library.preview?.closing == true { return true }
        if library.preview?.cropping == true { library.preview?.cropping = false }
        else if library.isMarkingUp { library.isMarkingUp = false }
        else if library.presentationIDs != nil { library.presentationIDs = nil }
        else { library.preview?.closing = true }
        return true
    }

    private func cancelWindowAction() -> Bool {
        if closePreview() { return true }
        guard canUseGallerySelection, !library.selection.ids.isEmpty else { return false }
        library.replaceSelection([])
        return true
    }

    private var canUseWindowCommands: Bool {
        window?.isKeyWindow == true && window?.attachedSheet == nil && !(window?.firstResponder is NSTextView)
    }

    private var canUseGallerySelection: Bool { canUseWindowCommands && library.preview == nil }

    @objc private func closeWindow() {
        if welcome != nil { revealSetup(); return }
        if let setupWindow { setupWindow.performClose(nil); return }
        guard window?.attachedSheet == nil else { return }
        if !closePreview() { window?.performClose(nil) }
    }

    @objc private func copySelection() {
        if let preview = library.preview, canUseWindowCommands {
            guard !preview.cropping else { return }
            library.copyImage(preview.id)
        } else if canUseGallerySelection && !library.selectedShots.isEmpty {
            library.copySelectedImages()
        } else {
            NSApp.sendAction(NSSelectorFromString("copy:"), to: nil, from: self)
        }
    }

    @objc private func selectAllScreenshots() {
        if canUseGallerySelection { library.selectAllShots() }
        else { NSApp.sendAction(NSSelectorFromString("selectAll:"), to: nil, from: self) }
    }

    @objc private func trashSelection() {
        if canUseGallerySelection { library.trash(library.selectedShots) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if setupWindow != nil {
            return item.action == #selector(closeWindow) ||
                item.action == #selector(copySelection) ||
                item.action == #selector(selectAllScreenshots)
        }
        if item.action == #selector(trashSelection) { return canUseGallerySelection && !library.selectedShots.isEmpty }
        if item.action == #selector(toggleDismissAfterPaste) {
            item.state = capturePasteMonitor.isRunning ? .on : .off
        }
        return true
    }

    @objc private func find() {
        guard setupWindow == nil else { return }
        showLibrary()
        library.searchRequest = UUID()
    }

    @objc private func settings() {
        guard setupWindow == nil else { return }
        showWindow()
        library.showSettings = true
    }

    private func applyShortcut(_ original: Bool) {
        guard let hotKey else { return }
        if original && systemRegionShortcutEnabled() {
            let registered = hotKey.register(useSystemChord: false) == noErr
            library.useSystemChord = false
            library.shortcutError = registered
                ? "macOS still owns ⌘⇧4. Turn off its region screenshot binding, then enable this again."
                : "macOS still owns ⌘⇧4, and the alternate shortcut is unavailable. Use Capture Region from the menu bar."
        } else if hotKey.register(useSystemChord: original) == noErr {
            library.useSystemChord = original
            library.shortcutError = nil
        } else if original, hotKey.register(useSystemChord: false) == noErr {
            library.useSystemChord = false
            library.shortcutError = "⌘⇧4 is in use. Disable Apple’s region screenshot shortcut, then try again."
        } else {
            library.shortcutError = "The capture shortcut is in use. Capture is available from the menu bar."
        }
        statusItem?.menu?.items.first?.title = "Capture Region  \(library.shortcut)"
    }

    private func systemRegionShortcutEnabled() -> Bool {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        let shortcuts = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any]
        guard let region = shortcuts?["30"] as? [String: Any] else { return true }
        if region["enabled"] as? Bool == false { return false }
        guard let value = region["value"] as? [String: Any], let keys = value["parameters"] as? [Int], keys.count >= 3 else { return true }
        return keys[1] == kVK_ANSI_4 && keys[2] == Int(NSEvent.ModifierFlags.command.union(.shift).rawValue)
    }

    private func ensureCaptureAccess() -> Bool {
        guard CGPreflightScreenCaptureAccess() else {
            showCaptureSetup(permissionRecovery: true)
            return false
        }
        return true
    }

    private func captureContext(_ method: String) -> Shot.CaptureContext {
        let app = NSWorkspace.shared.frontmostApplication
        let name = library.privacyMode || app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? nil : app?.localizedName
        return .init(method: method, activeApp: name)
    }

    @objc func capture() {
        guard setupWindow == nil, !isCapturing, ensureCaptureAccess() else { return }
        isCapturing = true
        var context = captureContext("Region")
        let thumbnailWindow = captureThumbnails.windowNumber
        captureThumbnails.setHidden(true)
        Task {
            let snapshots: [RegionCapture.DisplaySnapshot]
            do {
                // Snapshot before showing the selector to preserve transient UI under the pointer.
                // orderOut races the snapshot, so the thumbnail stack is also excluded from it.
                snapshots = try await CaptureAccess.snapshotDisplays(excluding: thumbnailWindow.map { [$0] } ?? [])
            } catch {
                isCapturing = false
                if CaptureAccess.requiresPermission(error) {
                    captureThumbnails.setHidden(false)
                    showCaptureSetup(permissionRecovery: true)
                } else {
                    captureWithSystemSelector()
                }
                return
            }

            defer {
                isCapturing = false
                captureThumbnails.setHidden(false)
            }
            do {
                guard let selection = try await selectRegion(from: snapshots) else { return }
                if !library.privacyMode {
                    context.display = NSScreen.screens.first { $0.frame == selection.displayFrame }?.localizedName
                }
                try saveCapturedImage(selection.image, displayFrame: selection.displayFrame, context: context)
            } catch {
                showLibrary()
                library.notice = error.localizedDescription
            }
        }
    }

    private func selectRegion(from snapshots: [RegionCapture.DisplaySnapshot]) async throws -> RegionCapture.Selection? {
        let session = RegionCapture()
        captureSession = session
        defer { captureSession = nil }
        return try await withCheckedThrowingContinuation { continuation in
            session.begin(snapshots) { continuation.resume(with: $0) }
        }
    }

    @objc private func openScreenRecordingSettings() {
        CaptureAccess.openSettings()
    }

    private func saveCapturedImage(_ image: CGImage, displayFrame: CGRect? = nil,
                                   context: Shot.CaptureContext = .init(method: "Clipboard")) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("Peeklo-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: path) }
        try RegionCapture.save(image, to: path)
        if let shot = library.add([path], captured: true, context: context) { showCaptureThumbnail(for: shot, displayFrame: displayFrame) }
        else { showLibrary() }
    }

    private func showCaptureThumbnail(for shot: Shot, displayFrame: CGRect? = nil) {
        let url = library.files.image(for: shot.id)
        if !library.privacyMode {
            startPasteMonitorIfEnabled()
            do { try captureClipboard.append(shot.id, url: url) }
            catch { library.notice = error.localizedDescription }
        }
        let screen = NSScreen.screens.first { $0.frame == displayFrame }
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        guard let screen else { return }
        let image: NSImage
        if let thumbnail = ShotFiles.thumbnail(of: url, maxSize: 480) {
            image = NSImage(cgImage: thumbnail, size: CGSize(width: thumbnail.width, height: thumbnail.height))
        } else if let icon = NSImage(systemSymbolName: "photo", accessibilityDescription: nil) {
            image = icon
        } else {
            return
        }
        captureThumbnails.show(image, id: shot.id, on: screen, open: { [weak self] in
            self?.openScreenshot(shot.id)
        }, trash: { [weak self] in
            self?.trashCaptureThumbnail(shot.id) == true
        })
    }

    private func trashCaptureThumbnail(_ id: UUID) -> Bool {
        guard let shot = library.shots.first(where: { $0.id == id }) else { return true }
        return library.trash([shot], onFailure: { showWindow() }).contains(id)
    }

    private func dropFromClipboardBatch(_ ids: Set<UUID>) {
        do { try captureClipboard.removePending(ids) }
        catch {
            library.notice = error.localizedDescription
            showWindow()
        }
    }

    @objc private func captureWithSystemSelector() {
        guard setupWindow == nil, !isCapturing, ensureCaptureAccess() else { return }
        isCapturing = true
        captureThumbnails.setHidden(true)
        let context = captureContext("macOS Selector")
        let wasWindowOpen = window?.isVisible == true
        window?.orderOut(nil)
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("Peeklo-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", "-x", "-t", "png", path.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            Task { @MainActor in
                defer { try? FileManager.default.removeItem(at: path) }
                guard let self else { return }
                defer { self.captureThumbnails.setHidden(false) }
                self.isCapturing = false
                self.systemCapture = nil
                if FileManager.default.fileExists(atPath: path.path), let shot = self.library.add([path], captured: true, context: context) {
                    if wasWindowOpen { self.window?.orderFront(nil) }
                    self.showCaptureThumbnail(for: shot)
                } else if status != 0 && status != 1 {
                    self.showLibrary()
                    self.library.notice = "The macOS selector couldn’t save a capture. You can copy a region with ⌃⌘⇧4 and use Paste Screenshot in Peeklo."
                } else if wasWindowOpen || self.library.notice != nil { self.showWindow() }
            }
        }
        do {
            systemCapture = process
            try process.run()
        } catch {
            isCapturing = false
            systemCapture = nil
            captureThumbnails.setHidden(false)
            showLibrary()
            library.notice = error.localizedDescription
        }
    }

    @objc private func pasteScreenshot() {
        guard setupWindow == nil, !isCapturing else { return }
        if let id = captureClipboard.latestCapture, library.shots.contains(where: { $0.id == id }) {
            openScreenshot(id)
            return
        }
        guard let image = NSImage(pasteboard: .general)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            showLibrary()
            library.notice = "Copy a screenshot to the clipboard with ⌃⌘⇧4, then choose Paste Screenshot."
            return
        }
        do { try saveCapturedImage(image) }
        catch { showLibrary(); library.notice = error.localizedDescription }
    }

    @objc private func importImages() {
        guard setupWindow == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Import Screenshots"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        showLibrary()
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] reply in
            if reply == .OK { self?.library.add(panel.urls, captured: false) }
        }
    }

    private func startPasteMonitorIfEnabled() {
        if hasCompletedSetup, UserDefaults.standard.bool(forKey: "capturePasteDismissalEnabled") {
            capturePasteMonitor.startIfAllowed()
        } else {
            capturePasteMonitor.stop()
        }
    }

    @objc private func toggleDismissAfterPaste() {
        let defaults = UserDefaults.standard
        if capturePasteMonitor.isRunning {
            defaults.set(false, forKey: "capturePasteDismissalEnabled")
            capturePasteMonitor.stop()
        } else {
            defaults.set(true, forKey: "capturePasteDismissalEnabled")
            if CGPreflightListenEventAccess() || CGRequestListenEventAccess() {
                startPasteMonitorIfEnabled()
            } else {
                CaptureAccess.openInputSettings()
            }
        }
    }

    private func createStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Peeklo"
        item.isVisible = true
        item.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Peeklo")
        item.button?.toolTip = "Peeklo"
        let menu = NSMenu()
        menu.addItem(menuItem("Capture Region  \(library.shortcut)", action: #selector(capture)))
        menu.addItem(menuItem("Capture with macOS Selector", action: #selector(captureWithSystemSelector)))
        menu.addItem(menuItem("Paste Screenshot", action: #selector(pasteScreenshot)))
        menu.addItem(menuItem("Dismiss Previews After ⌘V", action: #selector(toggleDismissAfterPaste)))
        menu.addItem(menuItem("Open Gallery", action: #selector(showLibrary)))
        menu.addItem(menuItem("Settings…", action: #selector(settings)))
        menu.addItem(menuItem("Screen Recording Settings…", action: #selector(openScreenRecordingSettings)))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Peeklo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func createMainMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu(title: "Peeklo")
        app.addItem(menuItem("Settings…", action: #selector(settings), key: ","))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Peeklo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Peeklo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        bar.addItem(appItem)

        let fileItem = NSMenuItem()
        let file = NSMenu(title: "File")
        file.addItem(menuItem("Capture Region", action: #selector(capture)))
        file.addItem(menuItem("Capture with macOS Selector", action: #selector(captureWithSystemSelector)))
        file.addItem(menuItem("Paste Screenshot", action: #selector(pasteScreenshot)))
        file.addItem(menuItem("Import Screenshots…", action: #selector(importImages), key: "o"))
        file.addItem(menuItem("Move to Trash", action: #selector(trashSelection), key: "\u{8}"))
        file.addItem(menuItem("Close Window", action: #selector(closeWindow), key: "w"))
        fileItem.submenu = file
        bar.addItem(fileItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        for (title, selector, key) in [("Cut", "cut:", "x"), ("Paste", "paste:", "v")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        edit.insertItem(menuItem("Copy", action: #selector(copySelection), key: "c"), at: 1)
        edit.addItem(menuItem("Select All", action: #selector(selectAllScreenshots), key: "a"))
        edit.addItem(.separator())
        edit.addItem(menuItem("Find Screenshots", action: #selector(find), key: "f"))
        editItem.submenu = edit
        bar.addItem(editItem)
        NSApp.mainMenu = bar
    }

    private func menuItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}

private final class GalleryHostingView: NSHostingView<GalleryView> {
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
}

@main
struct Peeklo {
    @MainActor static func main() { Desktop.launch() }
}
