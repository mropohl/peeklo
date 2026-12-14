import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

struct Shot: Codable, Identifiable, Equatable {
    let id: UUID
    let capturedAt: Date
    var title: String
    var category: String
    var recognizedText = ""
    var summary = ""
    var draft = ""
    var analyzed = false
    var titleWasEdited = false
    var calendar: CalendarSuggestion?
    var email: EmailSuggestion?
    var markup: [ImageMark]?
    var bugSuggestion: BugDraft?
    var bugDraft: BugDraft?
    var tags: [String]?
    var categoryWasEdited: Bool?
    var wasImported: Bool?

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

    private static func imageName(for id: UUID) -> String {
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

    func add(from url: URL, title: String, captured: Bool) throws -> Shot {
        var shot = Shot(id: UUID(), capturedAt: .now, title: title, category: Shot.inbox)
        shot.wasImported = !captured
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
