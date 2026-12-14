import AppKit
import SwiftUI

@MainActor
final class GallerySearchFocus: ObservableObject {
    @Published private(set) var isEditing = false
    weak var field: NSTextField?
    private var updatePending = false

    func beginEditing() {
        guard let field, field.isEnabled, let window = field.window, !ownsFocus else { return }
        window.makeFirstResponder(field)
    }

    func endEditing() {
        guard ownsFocus else { return }
        field?.window?.makeFirstResponder(nil)
    }

    func syncAfterResponderChange() {
        guard !updatePending else { return }
        updatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            updatePending = false
            let focused = ownsFocus
            if isEditing != focused { isEditing = focused }
        }
    }

    private var ownsFocus: Bool {
        guard let field, field.isEnabled, let responder = field.window?.firstResponder else { return false }
        return responder === field || responder === field.currentEditor()
    }
}

struct GallerySearchBar: View {
    @Binding var query: String
    @ObservedObject var focus: GallerySearchFocus
    @Environment(\.appearsActive) private var active
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        GlassControls {
            HStack(spacing: WindowToolbarLayout.searchSpacing) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: WindowToolbarLayout.searchIconWidth)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                SearchInput(query: $query, focus: focus)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                Group {
                    if !query.isEmpty {
                        Button {
                            query = ""
                            focus.beginEditing()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear Search")
                    } else {
                        Color.clear
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: WindowToolbarLayout.searchClearWidth, height: WindowToolbarLayout.searchClearWidth)
            }
            .padding(.horizontal, WindowToolbarLayout.searchPadding)
            .frame(height: WindowToolbarLayout.controlSize)
        }
        .background {
            Capsule()
                .fill(.clear)
                .contentShape(.capsule)
                .onTapGesture { focus.beginEditing() }
                .accessibilityHidden(true)
        }
        .overlay {
            if focus.isEditing && active && enabled { ToolbarFocusRing() }
        }
    }
}

private struct SearchInput: NSViewRepresentable {
    @Binding var query: String
    let focus: GallerySearchFocus
    @Environment(\.isEnabled) private var enabled

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: query)
        field.placeholderString = "Search"
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.focusRingType = .none
        field.setAccessibilityLabel("Search Screenshots")
        field.delegate = context.coordinator
        focus.field = field
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.query = $query
        if field.isEnabled != enabled {
            if !enabled { focus.endEditing() }
            field.isEnabled = enabled
            focus.syncAfterResponderChange()
        }
        let editor = field.currentEditor()
        if (editor?.string ?? field.stringValue) != query {
            field.stringValue = query
            editor?.string = query
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(query: $query, focus: focus) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var query: Binding<String>
        let focus: GallerySearchFocus

        init(query: Binding<String>, focus: GallerySearchFocus) {
            self.query = query
            self.focus = focus
        }

        func controlTextDidBeginEditing(_ notification: Notification) { focus.syncAfterResponderChange() }
        func controlTextDidEndEditing(_ notification: Notification) { focus.syncAfterResponderChange() }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let value = field.currentEditor()?.string ?? field.stringValue
            if query.wrappedValue != value { query.wrappedValue = value }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            focus.endEditing()
            return true
        }
    }
}
