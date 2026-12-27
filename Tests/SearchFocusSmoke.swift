import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
private final class Fixture: NSObject, ObservableObject {
    @Published var query = ""
    @Published var width: CGFloat = 540
    var neighborClicks = 0
    let focus = GallerySearchFocus()

    @objc func clickNeighbor() {
        neighborClicks += 1
        focus.endEditing()
    }
}

@main
@MainActor
enum SearchFocusSmoke {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let fixture = Fixture()
        let window = GalleryWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 90),
                                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.searchFocus = fixture.focus
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 680, height: 90))
        let search = NSHostingView(rootView: SearchFixture(fixture: fixture))
        search.frame = NSRect(x: 114, y: 16, width: fixture.width, height: 54)
        let neighbor = NSButton(title: "Folders", target: fixture, action: #selector(Fixture.clickNeighbor))
        neighbor.frame = NSRect(x: 12, y: 22, width: 83, height: 26)
        content.addSubview(search)
        content.addSubview(neighbor)
        window.contentView = content
        window.initialFirstResponder = neighbor
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        window.makeKey()
        defer { window.orderOut(nil) }

        try waitFor("search field to mount") { fixture.focus.field != nil }
        try waitFor("gallery window to become key") { window.isKeyWindow }
        guard let field = fixture.focus.field else { throw Failure("Missing search field") }
        try require(!fixture.focus.isEditing && field.currentEditor() == nil, "Search should start unfocused")
        try require(field.focusRingType == .none && !field.isBezeled && !field.drawsBackground, "The native editor must not draw an inner box")

        var directions: [ScreenshotNavigation] = []
        window.browseAction = { direction in directions.append(direction); return true }
        let right = try keyEvent(kVK_RightArrow, window: window, characters: "\u{f703}")
        let left = try keyEvent(kVK_LeftArrow, window: window, characters: "\u{f702}")
        window.sendEvent(right)
        window.sendEvent(left)
        let modified = try keyEvent(kVK_RightArrow, window: window, characters: "\u{f703}", modifiers: .shift)
        window.sendEvent(modified)
        try require(directions == [.next, .previous], "Only plain Left and Right should be routed to screenshot navigation")

        try require(field.currentEditor() == nil, "Navigation should leave search unfocused")
        window.sendEvent(try keyEvent(kVK_ANSI_R, window: window, characters: "r"))
        window.sendEvent(try keyEvent(kVK_ANSI_E, window: window, characters: "e"))
        try waitFor("type to search") { fixture.focus.isEditing && fixture.query == "re" }
        guard let editor = field.currentEditor() as? NSTextView else { throw Failure("Missing AppKit field editor") }
        editor.insertText("ceipt", replacementRange: NSRange(location: NSNotFound, length: 0))
        try waitFor("live typing") { fixture.query == "receipt" }
        window.sendEvent(left)
        try require(directions == [.next, .previous], "Arrow keys should stay in the focused text editor")

        guard let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                           charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) else {
            throw Failure("Could not create an Escape key event")
        }
        window.sendEvent(escape)
        try waitFor("Escape to release focus") { !fixture.focus.isEditing }
        try require(fixture.query == "receipt", "Escape should keep the current query")
        fixture.focus.beginEditing()
        try waitFor("Search to regain focus") { fixture.focus.isEditing && field.currentEditor() != nil }

        fixture.query = ""
        try waitFor("clearing the editor") { field.currentEditor()?.string == "" }
        try require(fixture.focus.isEditing, "Clearing should keep Search focused")

        neighbor.performClick(nil)
        try waitFor("neighboring action and focus release") { fixture.neighborClicks == 1 && !fixture.focus.isEditing }
        let wide = field.bounds.width
        fixture.width = WindowToolbarLayout.searchWidth(for: 460)
        search.frame.size.width = fixture.width
        try waitFor("compact editor layout") { field.bounds.width < wide && field.bounds.width > 0 }
        let placeholderWidth = (field.placeholderString! as NSString).size(withAttributes: [.font: field.font!]).width
        try require(field.bounds.width >= placeholderWidth, "Search placeholder should fit at the compact width")
        print("Native search focus, live typing, Escape, clearing, neighboring action, and compact layout checks passed.")
    }

    private static func keyEvent(_ key: Int, window: NSWindow, characters: String,
                              modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false,
                                           keyCode: UInt16(key)) else {
            throw Failure("Could not create a key event")
        }
        return event
    }

    private struct SearchFixture: View {
        @ObservedObject var fixture: Fixture

        var body: some View {
            GallerySearchBar(query: $fixture.query, focus: fixture.focus, indexing: false, results: 0).frame(width: fixture.width)
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(message) }
    }

    private static func waitFor(_ label: String, _ condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(2)
        while !condition() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        try require(condition(), "Timed out waiting for \(label)")
    }
}
