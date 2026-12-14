import AppKit
import CoreGraphics

@MainActor
final class CapturePasteMonitor {
    private let onPasteShortcut: () -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(onPasteShortcut: @escaping () -> Void) {
        self.onPasteShortcut = onPasteShortcut
    }

    var isRunning: Bool { tap != nil }

    func startIfAllowed() {
        guard !isRunning, CGPreflightListenEventAccess() else { return }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
            callback: { _, type, event, context in
                if let context {
                    let monitor = Unmanaged<CapturePasteMonitor>.fromOpaque(context).takeUnretainedValue()
                    // The tap is installed on the main run loop.
                    MainActor.assumeIsolated { monitor.handle(type, event: event) }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(_ type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        guard type == .keyDown, event.flags.intersection(modifiers) == .maskCommand,
              event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
              NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased() == "v" else { return }
        DispatchQueue.main.async { [weak self] in self?.onPasteShortcut() }
    }
}
