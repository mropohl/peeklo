import SwiftUI

extension View {
    func peekloTitle(size: CGFloat = WindowToolbarLayout.titleSize) -> some View {
        font(.system(size: size, weight: .bold, design: .default))
            .tracking(-size * 0.02)
    }
}

struct WindowToolbar<Leading: View, Actions: View>: View {
    let inset: CGFloat
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 8) {
            leading()
            Spacer(minLength: 0)
                .frame(height: WindowToolbarLayout.height)
                .contentShape(.rect)
                .gesture(WindowDragGesture())
                .accessibilityHidden(true)
            actions()
        }
        .frame(height: WindowToolbarLayout.height)
        .padding(.horizontal, inset)
    }
}

struct GlassControls<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 2, content: content)
            .padding(WindowToolbarLayout.glassInset)
            .glassEffect(.regular, in: .capsule)
    }
}

struct GlassControl: View {
    let title: String
    let symbol: String
    var iconOnly = false
    var tooltip: String? = nil
    var selected = false
    let action: () -> Void

    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                if !iconOnly { Text(title).font(.body.weight(.medium)) }
            }
            .padding(.horizontal, iconOnly ? 0 : 12)
            .frame(minWidth: WindowToolbarLayout.controlSize, minHeight: WindowToolbarLayout.controlSize)
            .fixedSize()
            .background(Color.accentColor.opacity(selected ? 0.17 : 0), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(GlassControlStyle(hovering: hovering))
        .onHover { hovering = $0 }
        .focused($focused)
        .overlay {
            if focused { ToolbarFocusRing() }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(tooltip ?? title)
    }
}

struct ToolbarFocusRing: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Capsule()
            .strokeBorder(Color.accentColor, lineWidth: contrast == .increased ? 3 : 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct GlassControlStyle: ButtonStyle {
    let hovering: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .opacity(enabled ? 1 : 0.48)
            .background(.primary.opacity(highlight(pressed: configuration.isPressed)), in: .capsule)
    }

    private func highlight(pressed: Bool) -> Double {
        guard enabled else { return 0 }
        if pressed { return 0.17 }
        return hovering ? 0.09 : 0
    }
}
