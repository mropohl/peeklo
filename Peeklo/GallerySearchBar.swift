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
    let indexing: Bool
    let results: Int
    @Environment(\.appearsActive) private var active
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        GlassControls {
            HStack(spacing: WindowToolbarLayout.searchSpacing) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: WindowToolbarLayout.searchIconWidth)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                SearchInput(query: $query, focus: focus)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                GalleryColorFilter(query: $query)
                if indexing {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Indexing colors and text on this Mac")
                        .help("Indexing colors and text on this Mac")
                } else if !query.isEmpty {
                    Text("\(results)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(results) results")
                }
                Group {
                    if !query.isEmpty {
                        Button {
                            query = ""
                            focus.beginEditing()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear Search")
                    } else {
                        Text("⌘F")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: WindowToolbarLayout.searchClearWidth, height: WindowToolbarLayout.searchClearWidth)
            }
            .padding(.horizontal, WindowToolbarLayout.searchPadding)
            .frame(height: 50)
        }
        .shadow(color: .black.opacity(0.18), radius: 15, y: 6)
        .help("Search text in screenshots, names, colors, apps, dates, folders and tags  ⌘F")
        .background {
            Capsule()
                .fill(.white.opacity(focus.isEditing && active && enabled ? 0.08 : 0))
                .contentShape(.capsule)
                .onTapGesture { focus.beginEditing() }
                .accessibilityHidden(true)
        }
    }
}

private struct GalleryColorFilter: View {
    @Binding var query: String
    @State private var showing = false

    private var terms: [String] { query.split(whereSeparator: \.isWhitespace).map(String.init) }
    private var selected: ScreenshotColor? { terms.compactMap(ScreenshotColor.filter).first }

    private func select(_ color: ScreenshotColor?) {
        var remaining = terms.filter { ScreenshotColor.filter($0) == nil }
        if let color { remaining.append("color:" + color.rawValue) }
        query = remaining.joined(separator: " ")
        showing = false
    }

    var body: some View {
        Button { showing.toggle() } label: {
            Image(systemName: selected == nil ? "paintpalette" : "paintpalette.fill")
                .font(.system(size: 17))
                .foregroundStyle(selected?.swatch ?? Color.secondary)
                .frame(width: 28, height: 28)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter by color")
        .accessibilityValue(selected?.rawValue.capitalized ?? "All colors")
        .help("Filter by color")
        .popover(isPresented: $showing, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Filter by Color").font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(52)), count: 4), spacing: 10) {
                    ForEach(ScreenshotColor.allCases, id: \.self) { color in
                        Button { select(color == selected ? nil : color) } label: {
                            VStack(spacing: 4) {
                                Circle().fill(color.swatch)
                                    .overlay(Circle().strokeBorder(.primary.opacity(0.22)))
                                    .frame(width: 27, height: 27)
                                    .overlay {
                                        if selected == color { Circle().stroke(.primary, lineWidth: 2).padding(-3) }
                                    }
                                Text(color.rawValue.capitalized).font(.caption)
                            }
                            .frame(width: 52)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == color ? .isSelected : [])
                    }
                }
                if selected != nil {
                    Button("Clear Color") { select(nil) }.buttonStyle(.glass)
                }
            }
            .padding(16)
        }
    }
}

extension ScreenshotColor {
    var swatch: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .black: .black
        case .gray: .gray
        case .white: .white
        }
    }
}

private struct SearchInput: NSViewRepresentable {
    @Binding var query: String
    let focus: GallerySearchFocus
    @Environment(\.isEnabled) private var enabled

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: query)
        field.placeholderString = "Search screenshots and text"
        field.font = .systemFont(ofSize: 17)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
