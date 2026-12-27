import SwiftUI

enum PeekloPalette {
    static let mist = Color(red: 0.81, green: 0.89, blue: 0.95)
    static let sky = Color(red: 0.52, green: 0.72, blue: 0.93)
    static let slate = Color(red: 0.32, green: 0.45, blue: 0.65)
    static let ocean = Color(red: 0.15, green: 0.27, blue: 0.47)
    static let violet = Color(red: 0.45, green: 0.43, blue: 0.62)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 0.55, green: 0.78, blue: 1, alpha: 1)
        }
        return NSColor(srgbRed: 0.13, green: 0.35, blue: 0.62, alpha: 1)
    })

    static var icon: LinearGradient {
        LinearGradient(colors: [sky, slate, ocean], startPoint: .topLeading, endPoint: .bottomTrailing)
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
            slate, violet, mist,
            mist, slate, sky,
            mist, ocean, slate
        ])
    }
}
