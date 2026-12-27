import AppKit
import SwiftUI

// Keep the desktop dimmer separate from the setup window so permissions and
// System Settings always open above a normal, fully interactive window.
final class WelcomeWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    var skip: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if [36, 49, 53, 76].contains(event.keyCode) { skip?() }
        else { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { skip?() }
    override func mouseDown(with event: NSEvent) { skip?() }

    init(screen: NSScreen, finish: @escaping () -> Void) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        skip = finish
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle]
        title = "Welcome to Peeklo"
        let host = NSHostingView(rootView: WelcomeScene(finish: finish))
        host.sizingOptions = []
        contentView = host
        setFrame(screen.frame, display: false)
    }
}

struct PeekloMascot: View {
    var blink = false
    var blinkOnHover = false
    @State private var hovering = false
    var body: some View {
        Group {
            if let background = NSImage(named: "PeekloAvatar") {
                Avatar(background: background, blink: blink, hovering: hovering)
            } else {
                Image(nsImage: NSApp.applicationIconImage).resizable()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
        .contentShape(.circle)
        .onHover { hovering = $0 && blinkOnHover }
        .allowsHitTesting(blinkOnHover)
    }

    private struct Avatar: NSViewRepresentable {
        let background: NSImage
        let blink: Bool
        let hovering: Bool
        final class Coordinator { var inside = false }
        func makeCoordinator() -> Coordinator { Coordinator() }
        func makeNSView(context: Context) -> PeekloAvatarView {
            let view = PeekloAvatarView(frame: .zero, background: background)
            if blink { DispatchQueue.main.async { [weak view] in view?.blink() } }
            return view
        }
        func updateNSView(_ view: PeekloAvatarView, context: Context) {
            if hovering && !context.coordinator.inside { view.blink(immediately: true) }
            context.coordinator.inside = hovering
        }
    }
}

private struct WelcomeScene: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @State private var entered = false
    @State private var revealed = false
    @State private var leaving = false

    var body: some View {
        ZStack {
            PeekloPalette.atmosphere.opacity(solid ? 1 : 0.86)
            Color(red: 0.26, green: 0.045, blue: 0.02).opacity(0.21)
            RadialGradient(colors: [PeekloPalette.brick.opacity(0.45), .clear], center: .center,
                           startRadius: 50, endRadius: 420)
            VStack(spacing: 22) {
                BrandIcon(animate: true)
                    .frame(width: 184, height: 184)
                    .shadow(color: PeekloPalette.brick.opacity(0.42), radius: 20, y: 10)
                    .scaleEffect(entered ? 1 : 0.72)
                    .offset(y: entered ? 0 : 20)
                Text("Peeklo")
                    .peekloTitle(size: 56, design: .rounded).foregroundStyle(.white)
                    .opacity(revealed ? 1 : 0).offset(y: revealed ? 0 : 12)
            }
            .opacity(leaving ? 0 : 1).scaleEffect(leaving ? 0.95 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture(perform: finish)
        .overlay(alignment: .bottom) {
            Button("Skip intro   ⎋", action: finish)
                .buttonStyle(.plain).foregroundStyle(.white.opacity(0.85))
                .padding(12).padding(.bottom, 52).accessibilityLabel("Skip intro")
        }
        .task {
            guard !reduceMotion else { finish(); return }
            do {
                try await Task.sleep(for: .milliseconds(70))
                withAnimation(.spring(duration: 0.54, bounce: 0.32)) { entered = true }
                try await Task.sleep(for: .milliseconds(450))
                withAnimation(.spring(duration: 0.42, bounce: 0.22)) { revealed = true }
                try await Task.sleep(for: .milliseconds(950))
                withAnimation(.easeIn(duration: 0.16)) { leaving = true }
                try await Task.sleep(for: .milliseconds(170))
                finish()
            } catch { return }
        }
        .onChange(of: reduceMotion) { _, reduced in if reduced { finish() } }
    }
}
