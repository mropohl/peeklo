import SwiftUI

extension View {
    func peekloTitle(size: CGFloat = WindowToolbarLayout.titleSize, design: Font.Design = .default) -> some View {
        font(.system(size: size, weight: .bold, design: design))
            .tracking(size * 0.005)
    }

    func peekloHeadline() -> some View {
        font(.headline).tracking(0.15)
    }

    func editorControlBackground(selected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return frame(maxWidth: .infinity, minHeight: 36)
            .glassEffect(.regular.tint(selected ? PeekloPalette.accent.opacity(0.16) : nil).interactive(), in: shape)
            .overlay { shape.strokeBorder(selected ? PeekloPalette.accent : .clear, lineWidth: 1.5) }
            .contentShape(shape)
    }
}

struct EditorSelectorLabel<Icon: View>: View {
    let title: String
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 6) {
            icon().frame(width: 18, height: 18).accessibilityHidden(true)
            Text(title).font(.callout.weight(.medium)).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .editorControlBackground()
    }
}

struct WindowToolbar<Leading: View, Actions: View>: View {
    let inset: CGFloat
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: WindowToolbarLayout.groupSpacing) {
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

struct ToolbarBackButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        GlassControl(title: title, symbol: "chevron.left", iconOnly: true, action: action)
            .frame(width: WindowToolbarLayout.height, height: WindowToolbarLayout.height)
            .glassEffect(.regular, in: .circle)
    }
}

struct GlassControls<Content: View>: View {
    // Icons need extra optical space against the curved ends of a group.
    var iconEdges: Edge.Set = []
    var prominent = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: WindowToolbarLayout.controlSpacing, content: content)
            .padding(WindowToolbarLayout.glassInset)
            .padding(iconEdges, WindowToolbarLayout.iconEdgeInset)
            .glassEffect(.regular.tint(prominent ? PeekloPalette.accent : nil), in: .capsule)
            .environment(\.prominentToolbarGroup, prominent)
    }
}

private enum ProminentToolbarGroup: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var prominentToolbarGroup: Bool {
        get { self[ProminentToolbarGroup.self] }
        set { self[ProminentToolbarGroup.self] = newValue }
    }
}

struct GlassControl: View {
    let title: String
    let symbol: String
    var iconOnly = false
    var tooltip: String? = nil
    var selected = false
    var role: ButtonRole? = nil
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: WindowToolbarLayout.labelSpacing) {
                Image(systemName: symbol).font(.system(size: WindowToolbarLayout.iconSize, weight: .medium))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                if !iconOnly { Text(title).font(.body.weight(.medium)) }
            }
            .padding(.horizontal, iconOnly ? 0 : WindowToolbarLayout.labelInset)
            .frame(minWidth: WindowToolbarLayout.controlSize, minHeight: WindowToolbarLayout.controlSize)
            .fixedSize()
            .background(PeekloPalette.accent.opacity(selected ? 0.17 : 0), in: .capsule)
            .contentShape(.capsule)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: symbol)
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
            .strokeBorder(PeekloPalette.accent, lineWidth: contrast == .increased ? 3 : 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct GlassControlStyle: ButtonStyle {
    let hovering: Bool
    @Environment(\.prominentToolbarGroup) private var prominent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let ink: Color = prominent ? (scheme == .dark ? .black : .white) : .primary
        configuration.label
            .foregroundStyle(configuration.role == .destructive ? Color.red : ink)
            .opacity(enabled ? 1 : 0.48)
            .background(.primary.opacity(highlight(pressed: configuration.isPressed)), in: .capsule)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.14), value: configuration.isPressed)
    }

    private func highlight(pressed: Bool) -> Double {
        guard enabled else { return 0 }
        if pressed { return 0.17 }
        return hovering ? 0.09 : 0
    }
}
