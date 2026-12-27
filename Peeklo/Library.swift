import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ScreenshotColor: String, Codable, CaseIterable {
    case red, orange, yellow, green, teal, blue, purple, pink, brown, black, gray, white

    init?(name: String) {
        let key = name.lowercased()
        self.init(rawValue: key == "grey" ? "gray" : key)
    }

    static func filter(_ term: String) -> Self? {
        guard term.lowercased().hasPrefix("color:") else { return nil }
        return Self(name: String(term.dropFirst(6)))
    }

    static func detect(in image: CGImage) -> [Self]? {
        let width = image.width, height = image.height
        let bitmap = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: bitmap),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var counts: [Self: Int] = [:]
        var total = 0
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Double(bytes[i + 3])
            guard alpha >= 128 else { continue }
            let color = classify(Double(bytes[i]) / alpha, Double(bytes[i+1]) / alpha, Double(bytes[i+2]) / alpha)
            counts[color, default: 0] += 1
            total += 1
        }
        // Keep sizable accents, with a higher threshold for common neutral UI surfaces.
        return allCases.filter { color in
            let threshold = [Self.black, .white, .gray].contains(color) ? 0.15 : 0.04
            return total > 0 && Double(counts[color, default: 0]) >= Double(total) * threshold
        }.sorted { counts[$0, default: 0] > counts[$1, default: 0] }
    }

    private static func classify(_ r: Double, _ g: Double, _ b: Double) -> Self {
        let value = max(r, g, b)
        let delta = value - min(r, g, b)
        if value < 0.12 || (value < 0.23 && delta < 0.07) { return .black }
        if delta < 0.12 * value { return value > 0.9 ? .white : .gray }
        let sector = value == r ? (g - b) / delta : value == g ? 2 + (b - r) / delta : 4 + (r - g) / delta
        let hue = (sector < 0 ? sector + 6 : sector) * 60
        switch hue {
        case 12..<46: return value < 0.70 ? .brown : .orange
        case 46..<72: return .yellow
        case 72..<164: return .green
        case 164..<195: return .teal
        case 195..<253: return .blue
        case 253..<302: return .purple
        case 302..<345: return .pink
        default: return value > 0.8 && delta < 0.52 ? .pink : .red
        }
    }
}

struct Shot: Codable, Identifiable, Equatable {
    let id: UUID
    let capturedAt: Date
    var title: String
    var category: String
    var recognizedText = ""
    // Preserve metadata written by older versions when editing or backing up a shot.
    var summary = ""
    var draft = ""
    var analyzed = false
    var titleWasEdited = false
    var calendar: CalendarSuggestion?
    var email: EmailSuggestion?
    var markup: [ImageMark]?
    var crop: CGRect?
    var bugSuggestion: BugDraft?
    var bugDraft: BugDraft?
    var tags: [String]?
    var categoryWasEdited: Bool?
    var wasImported: Bool?
    var colors: [ScreenshotColor]?
    var textIndexed: Bool?
    var captureContext: CaptureContext?

    struct CaptureContext: Codable, Equatable {
        let method: String
        var activeApp: String?
        var display: String?
    }

    var needsTextIndex: Bool { recognizedText.isEmpty && textIndexed != true }

    enum Match { case metadata, text }

    func match(_ terms: [String], folder: String) -> Match? {
        guard !terms.isEmpty else { return .metadata }
        let metadata = [title, folder, (tags ?? []).joined(separator: " "),
                        captureContext?.activeApp ?? "", captureContext?.display ?? "",
                        captureContext?.method ?? (wasImported == true ? "Import" : ""),
                        capturedAt.formatted(date: .long, time: .omitted),
                        capturedAt.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())]
        var result = Match.metadata
        for term in terms {
            if let filter = ScreenshotColor.filter(term) {
                guard colors?.contains(filter) == true else { return nil }
                continue
            }
            if let color = ScreenshotColor(name: term), colors?.contains(color) == true { continue }
            if metadata.contains(where: { $0.localizedStandardContains(term) }) { continue }
            guard recognizedText.localizedStandardContains(term) else { return nil }
            result = .text
        }
        return result
    }

    static let categories = ["Work", "Travel", "Messages", "Receipts", "Inspiration", "Reference", "Other"]
    static let inbox = "Unsorted"
}

struct ShotFiles {
    struct ImageInfo: Sendable {
        let width: Int
        let height: Int
        let size: Int?
    }

    let root: URL
    private let fileManager = FileManager.default
    private static let galleryThumbnails: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 40
        return cache
    }()

    static var live: Self {
        let support = URL.applicationSupportDirectory
        return .init(root: support.appendingPathComponent("Peeklo/Screenshots", isDirectory: true))
    }

    func directory(for id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func image(for id: UUID) -> URL {
        let directory = directory(for: id)
        let image = directory.appendingPathComponent(Self.imageName(for: id))
        if fileManager.fileExists(atPath: image.path) { return image }
        return directory.appendingPathComponent("Screenshot.png")
    }

    static func imageName(for id: UUID) -> String {
        "Screenshot-\(id.uuidString).png"
    }
    private func metadata(for id: UUID) -> URL { directory(for: id).appendingPathComponent("Details.json") }

    func load() throws -> (shots: [Shot], skipped: Int) {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let folders = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var shots: [Shot] = []
        var skipped = 0
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
            do {
                let shot = try JSONDecoder().decode(Shot.self, from: Data(contentsOf: metadata(for: id)))
                guard shot.id == id, fileManager.fileExists(atPath: image(for: id).path) else {
                    skipped += 1
                    continue
                }
                shots.append(shot)
            } catch { skipped += 1 }
        }
        return (shots, skipped)
    }

    func add(from url: URL, title: String, captured: Bool, context: Shot.CaptureContext? = nil) throws -> Shot {
        var shot = Shot(id: UUID(), capturedAt: .now, title: title, category: Shot.inbox)
        shot.wasImported = !captured
        shot.captureContext = captured ? context : nil
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let staging = root.appendingPathComponent(".\(shot.id.uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fileManager.removeItem(at: staging) }

        let imageURL = staging.appendingPathComponent(Self.imageName(for: shot.id))
        if captured {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
                throw PeekloError.captureFailed
            }
            try fileManager.copyItem(at: url, to: imageURL)
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                  let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
                  let image = Self.thumbnail(of: url, maxSize: max(width, height)),
                  let destination = CGImageDestinationCreateWithURL(imageURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw PeekloError.unsupportedImage
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw PeekloError.unsupportedImage }
        }
        try JSONEncoder().encode(shot).write(to: staging.appendingPathComponent("Details.json"), options: .atomic)
        try fileManager.moveItem(at: staging, to: directory(for: shot.id))
        return shot
    }

    func update(_ shot: Shot) throws {
        try JSONEncoder().encode(shot).write(to: metadata(for: shot.id), options: .atomic)
    }

    func trash(_ shot: Shot) throws {
        let imageURL = image(for: shot.id)
        try fileManager.trashItem(at: directory(for: shot.id), resultingItemURL: nil)
        Self.galleryThumbnails.removeObject(forKey: imageURL as NSURL)
    }

    static func imageInfo(of url: URL) -> ImageInfo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return ImageInfo(width: width, height: height, size: (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize)
    }

    static func thumbnail(of url: URL, maxSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(from: source, maxSize: maxSize)
    }

    static func thumbnail(of data: Data, maxSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(from: source, maxSize: maxSize)
    }

    private static func thumbnail(from source: CGImageSource, maxSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func clearGalleryCache() { galleryThumbnails.removeAllObjects() }

    static func cachedGalleryThumbnail(of url: URL) -> CGImage? {
        galleryThumbnails.object(forKey: url as NSURL)
    }

    static func galleryThumbnail(of url: URL) -> CGImage? {
        if let cached = cachedGalleryThumbnail(of: url) { return cached }
        guard let image = thumbnail(of: url, maxSize: 720) else { return nil }
        galleryThumbnails.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        return image
    }

    static func readText(in url: URL) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(url: url).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
