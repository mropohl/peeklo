import Foundation

struct LayoutAppearance: Codable, Equatable, Sendable {
    struct BackgroundColor: Codable, Equatable, Sendable {
        var red: Double = 0.94
        var green: Double = 0.93
        var blue: Double = 0.97
        var opacity: Double = 1
    }

    enum Wallpaper: Codable, Equatable, Sendable {
        case bundled(String)
        case imported(UUID)

        func url(in store: LayoutStore) -> URL? {
            switch self {
            case .bundled(let name): Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Wallpapers")
            case .imported(let id): store.wallpaperURL(id)
            }
        }
    }

    var arrangement: PresentationLayout.Arrangement = .row
    var padding: Double = 40
    var corners: Double = 12
    var shadowStrength: Double = 40
    var color = BackgroundColor()
    var wallpaper: Wallpaper?
}

struct SavedLayout: Codable, Equatable, Sendable {
    var screenshots: [UUID]
    var spans: [UUID: Int] = [:]
    var appearance = LayoutAppearance()
    var marks: [ImageMark]?

    func retaining(_ available: Set<UUID>, fallback: UUID) -> Self {
        var result = self
        var seen = Set<UUID>()
        result.screenshots = screenshots.filter { available.contains($0) && seen.insert($0).inserted }
        if result.screenshots.isEmpty { result.screenshots = [fallback] }
        result.spans = spans.filter { result.screenshots.contains($0.key) }
        return result
    }

    func geometry(for images: [CGSize]) -> PresentationLayout {
        PresentationLayout(images: images, arrangement: appearance.arrangement, padding: appearance.padding,
                           spans: screenshots.map { spans[$0] ?? 2 })
    }
}

struct LayoutPreset: Codable, Identifiable {
    var id = UUID()
    let name: String
    let appearance: LayoutAppearance
    var tileSpans: [Int]?
}

struct LayoutStore: Sendable {
    let root: URL

    func layout(for id: UUID) throws -> SavedLayout? {
        let url = location("Drafts").appendingPathComponent(id.uuidString).appendingPathExtension("json")
        return try read(SavedLayout.self, at: url)
    }

    func save(_ layout: SavedLayout, for id: UUID) throws {
        let url = location("Drafts").appendingPathComponent(id.uuidString).appendingPathExtension("json")
        try write(JSONEncoder().encode(layout), to: url)
    }

    func presets() throws -> [LayoutPreset] {
        try read([LayoutPreset].self, at: presetFile) ?? []
    }

    func savePresets(_ presets: [LayoutPreset]) throws {
        try write(JSONEncoder().encode(presets), to: presetFile)
    }

    func importWallpaper(_ png: Data) throws -> UUID {
        let id = UUID()
        try write(png, to: wallpaperURL(id))
        return id
    }

    func wallpaperURL(_ id: UUID) -> URL {
        location("Backgrounds").appendingPathComponent(id.uuidString).appendingPathExtension("png")
    }

    private var presetFile: URL { root.appendingPathComponent("Presets.json") }

    private func location(_ name: String) -> URL {
        root.appendingPathComponent(name, isDirectory: true)
    }

    private func read<T: Decodable>(_ type: T.Type, at url: URL) throws -> T? {
        do { return try JSONDecoder().decode(type, from: Data(contentsOf: url)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
