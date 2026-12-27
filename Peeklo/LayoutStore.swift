import Foundation

struct LayoutAppearance: Codable, Equatable, Sendable {
    typealias BackgroundColor = EditColor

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
    var padding: Double = 0
    var corners: Double = 0
    var shadowStrength: Double = 0
    var color = BackgroundColor()
    var wallpaper: Wallpaper?

    mutating func resetLayout() {
        let defaults = LayoutAppearance()
        padding = defaults.padding
        corners = defaults.corners
        shadowStrength = defaults.shadowStrength
    }

    mutating func resetBackground() {
        color = BackgroundColor()
        wallpaper = nil
    }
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

    private func draftURL(_ id: UUID) -> URL {
        location("Drafts").appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    func layout(for id: UUID) throws -> SavedLayout? {
        try read(SavedLayout.self, at: draftURL(id))
    }

    func save(_ layout: SavedLayout?, for id: UUID) throws {
        if let layout {
            try write(JSONEncoder().encode(layout), to: draftURL(id))
        } else {
            do { try FileManager.default.removeItem(at: draftURL(id)) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { return }
        }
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

/// One timeline per open screenshot. Only advance it after a successful disk write.
struct ScreenshotHistory {
    // Snapshots intentionally exclude layout settings, tile placement and backgrounds.
    struct Change: Equatable {
        var source: [ImageMark] = []
        var overlay: [ImageMark] = []
        var crop: CGRect?
    }

    private struct Entry {
        let before: Change
        let after: Change
    }
    private var past: [Entry] = []
    private var future: [Entry] = []
    var undoTarget: Change? { past.last?.before }
    var redoTarget: Change? { future.last?.after }

    mutating func record(from before: Change, to after: Change) {
        guard before != after else { return }
        past.append(Entry(before: before, after: after))
        if past.count > 100 { past.removeFirst() }
        future.removeAll()
    }

    mutating func removedSavedMark(before: Change, after: Change) {
        future.append(Entry(before: after, after: before))
    }

    mutating func didApply(redo: Bool) {
        if redo {
            if let entry = future.popLast() { past.append(entry) }
        } else if let entry = past.popLast() { future.append(entry) }
    }
}
