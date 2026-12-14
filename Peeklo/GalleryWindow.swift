import AppKit
import Carbon.HIToolbox

final class GalleryWindow: NSWindow {
    var cancelAction: (() -> Bool)?
    var browseAction: ((ScreenshotNavigation) -> Bool)?
    weak var searchFocus: GallerySearchFocus?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let changed = super.makeFirstResponder(responder)
        if changed { searchFocus?.syncAfterResponderChange() }
        return changed
    }

    override func cancelOperation(_ sender: Any?) {
        if cancelAction?() != true { super.cancelOperation(sender) }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, isKeyWindow, attachedSheet == nil, NSApp.modalWindow == nil,
           !(firstResponder is NSText), event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            switch Int(event.keyCode) {
            case kVK_LeftArrow:
                if browseAction?(.previous) == true { return }
            case kVK_RightArrow:
                if browseAction?(.next) == true { return }
            default: break
            }
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, cancelAction?() == true { return }
        super.keyDown(with: event)
    }
}
