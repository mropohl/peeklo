import AppKit
import SwiftUI

/// Separate the original cream shapes only while the welcome animation plays.
/// At rest the image is the actual app resource, including its native shadows.
@MainActor
struct BrandIcon: View {
    var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var assembled = false
    @State private var closed = false
    @State private var finished = false

    private static let original = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage!
    private static let parts = IconParts()

    var body: some View {
        GeometryReader { frame in
            if animate && !reduceMotion && !finished, let layers = Self.parts {
                let shift = assembled ? 0 : frame.size.width * 0.115
                ZStack {
                    layer(layers.base)
                    layer(layers.upper).offset(x: -shift, y: -shift)
                    layer(layers.lower).offset(x: shift, y: shift)
                    layer(layers.eyes).scaleEffect(x: 1, y: closed ? 0.13 : 1, anchor: UnitPoint(x: 0.5, y: 0.49))
                }
                .task {
                    do {
                        try await Task.sleep(for: .milliseconds(200))
                        withAnimation(.spring(duration: 0.43, bounce: 0.21)) { assembled = true }
                        try await Task.sleep(for: .milliseconds(440))
                        withAnimation(.easeIn(duration: 0.085)) { closed = true }
                        try await Task.sleep(for: .milliseconds(145))
                        withAnimation(.easeOut(duration: 0.15)) { closed = false }
                        try await Task.sleep(for: .milliseconds(180))
                        finished = true
                    } catch { return }
                }
            } else {
                Image(nsImage: Self.original).resizable().interpolation(.high)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func layer(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().interpolation(.high)
    }
}

private struct IconParts {
    let base, upper, lower, eyes: NSImage

    init?() {
        func load(_ name: String) -> NSImage? {
            Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Branding")
                .flatMap(NSImage.init(contentsOf:))
        }
        guard let base = load("Plate"), let upper = load("Upper"),
              let lower = load("Lower"), let eyes = load("Eyes") else { return nil }
        self.base = base
        self.upper = upper
        self.lower = lower
        self.eyes = eyes
    }
}
