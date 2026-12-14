import AppKit

enum WindowSurfaces {
    static let canvas = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 32 / 255, green: 33 / 255, blue: 36 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 252 / 255, green: 252 / 255, blue: 252 / 255, alpha: 1)
    }

    static let inspector = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 41 / 255, green: 43 / 255, blue: 47 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 241 / 255, green: 242 / 255, blue: 243 / 255, alpha: 1)
    }
}
