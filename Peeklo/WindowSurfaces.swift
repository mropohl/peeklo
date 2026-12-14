import AppKit

enum WindowSurfaces {
    static let accent = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 255 / 255, green: 151 / 255, blue: 111 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 172 / 255, green: 64 / 255, blue: 39 / 255, alpha: 1)
    }

    static let canvas = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 34 / 255, green: 31 / 255, blue: 30 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 253 / 255, green: 251 / 255, blue: 248 / 255, alpha: 1)
    }

    static let inspector = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 45 / 255, green: 41 / 255, blue: 39 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 245 / 255, green: 239 / 255, blue: 233 / 255, alpha: 1)
    }
}
