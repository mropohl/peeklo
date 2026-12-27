import SwiftUI

enum PeekloPalette {
    static let honey = Color(red: 1, green: 0.86, blue: 0.47)
    static let gold = Color(red: 0.97, green: 0.68, blue: 0.31)
    static let tangerine = Color(red: 0.95, green: 0.47, blue: 0.09)
    static let brick = Color(red: 0.92, green: 0.20, blue: 0.03)
    static let coral = Color(red: 0.96, green: 0.23, blue: 0.12)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 1, green: 0.65, blue: 0.22, alpha: 1)
        }
        return NSColor(srgbRed: 0.76, green: 0.24, blue: 0.015, alpha: 1)
    })

    static var icon: LinearGradient {
        LinearGradient(colors: [gold, tangerine, brick], startPoint: .bottom, endPoint: .topTrailing)
    }

    static let texture = Bundle.main.url(forResource: "Atmosphere", withExtension: "png", subdirectory: "Branding")
        .flatMap(NSImage.init(contentsOf:))

    @ViewBuilder static var atmosphere: some View {
        if let texture {
            Image(nsImage: texture).resizable().interpolation(.high)
        } else {
            fallback
        }
    }

    private static var fallback: MeshGradient {
        MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.44, 0], [1, 0],
            [0, 0.50], [0.55, 0.43], [1, 0.58],
            [0, 1], [0.65, 1], [1, 1]
        ], colors: [
            tangerine, coral, honey,
            honey, tangerine, gold,
            honey, brick, tangerine
        ])
    }
}
