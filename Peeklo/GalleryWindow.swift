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
        guard event.type == .keyDown, isKeyWindow, attachedSheet == nil, NSApp.modalWindow == nil,
              !(firstResponder is NSText), !(firstResponder is NSTextField) else {
            super.sendEvent(event)
            return
        }
        if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            switch Int(event.keyCode) {
            case kVK_LeftArrow:
                if browseAction?(.previous) == true { return }
            case kVK_RightArrow:
                if browseAction?(.next) == true { return }
            default: break
            }
        }
        // Change the responder before dispatch, so AppKit handles the first key exactly once.
        if searchFocus?.field?.isEnabled == true,
           event.modifierFlags.intersection([.command, .control, .function]).isEmpty,
           let characters = event.characters, characters.unicodeScalars.contains(where: {
               !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0)
                   && !(0xF700...0xF8FF).contains($0.value)
           }) {
            searchFocus?.beginEditing()
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, cancelAction?() == true { return }
        super.keyDown(with: event)
    }
}
