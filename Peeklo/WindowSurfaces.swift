import AppKit
import SwiftUI

enum WindowSurfaces {
    static let canvas = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 35 / 255, green: 32 / 255, blue: 30 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 254 / 255, green: 252 / 255, blue: 249 / 255, alpha: 1)
    }
}

struct WindowGlass: View {
    static let defaultTransparency = 0.25
    static let range = 0.0...0.5
    @AppStorage("windowTransparency") private var transparency = Self.defaultTransparency
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let solid = reduceTransparency || contrast == .increased
        let amount = solid ? 0 : min(Self.range.upperBound, max(0, transparency))
        // Keep the desktop soft behind the window and glass confined to controls.
        Color(nsColor: WindowSurfaces.canvas)
            .opacity(pow(1 - amount / Self.range.upperBound, 1.5))
            .background {
                if amount > 0 {
                    DesktopBlur()
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct DesktopBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .titlebar
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
