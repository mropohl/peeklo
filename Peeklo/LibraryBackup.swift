import Foundation
import CryptoKit

struct LibraryPreferences: Codable, Equatable {
    var folders: Set<String>
    var names: [String: String]
    var privacy: Bool
    var systemShortcut: Bool
    var dismissAfterPaste: Bool

    func merging(_ incoming: Self) -> Self {
        var result = self
        result.folders.formUnion(incoming.folders)
        for (key, name) in incoming.names where !folders.contains(key) && names[key] == nil {
            result.names[key] = name
        }
        return result
    }
}

struct LibraryBackup {
    let root: URL
    private let fm = FileManager.default
    private var files: ShotFiles { .init(root: root.appendingPathComponent("Screenshots")) }
    private var layouts: LayoutStore { .init(root: root.appendingPathComponent("Layouts")) }
    private static let signature = Data("Peeklo/1\n".utf8)
    private static let invalid = PeekloError.service("This backup is incomplete, damaged, or from an unsupported version of Peeklo.")

    // Paths never come from the archive. Images follow the manifest in UUID list order.
    private struct Manifest: Codable {
        let preferences: LibraryPreferences
        let shots: [Shot]
        let drafts: [UUID: SavedLayout]
        let presets: [LayoutPreset]
        let backgrounds: [UUID]

        func validate() throws {
            let ids = Set(shots.map(\.id))
            let available = Set(backgrounds)
            guard ids.count == shots.count, Set(drafts.keys).isSubset(of: ids),
                  available.count == backgrounds.count,
                  Set(presets.map(\.id)).count == presets.count else { throw LibraryBackup.invalid }
            for appearance in drafts.values.map(\.appearance) + presets.map(\.appearance) {
                if case let .imported(id) = appearance.wallpaper, !available.contains(id) {
                    throw LibraryBackup.invalid
                }
            }
        }
    }

    func usage() throws -> Int64 {
        var total: Int64 = 0
        for directory in [files.root, layouts.root] where fm.fileExists(atPath: directory.path) {
            var failure: Error?
            let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
            guard let entries = fm.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                errorHandler: { _, error in failure = error; return false }) else { throw CocoaError(.fileReadUnknown) }
            for case let url as URL in entries {
                let values = try url.resourceValues(forKeys: keys)
                if values.isRegularFile == true { total += Int64(values.fileSize ?? 0) }
            }
            if let failure { throw failure }
        }
        return total
    }

    func checkDestination(_ url: URL) throws {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        let base = root.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        guard path != base, !path.hasPrefix(base + "/") else {
            throw PeekloError.service("Choose a location outside Peeklo’s library.")
        }
    }

    func export(to url: URL, preferences: LibraryPreferences) throws {
        try checkDestination(url)
        let loaded = try files.load()
        guard loaded.skipped == 0 else {
            throw PeekloError.service("Some screenshot records are unreadable. Repair them before backing up.")
        }
        var drafts = [UUID: SavedLayout]()
        for shot in loaded.shots { drafts[shot.id] = try layouts.layout(for: shot.id) }
        let backgrounds = layouts.root.appendingPathComponent("Backgrounds")
        let ids = fm.fileExists(atPath: backgrounds.path)
            ? try fm.contentsOfDirectory(at: backgrounds, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "png" }
                .compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
            : []
        let manifest = Manifest(preferences: preferences, shots: loaded.shots, drafts: drafts,
                                presets: try layouts.presets(), backgrounds: ids)
        try manifest.validate()
        let metadata = try JSONEncoder().encode(manifest)
        guard metadata.count <= 256 << 20 else { throw PeekloError.service("Library metadata exceeds 256 MB.") }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID()).tmp")
        defer { try? fm.removeItem(at: temp) }
        guard fm.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let output = try FileHandle(forWritingTo: temp)
        defer { try? output.close() }
        var hash = SHA256()
        func write(_ data: Data) throws {
            hash.update(data: data)
            try output.write(contentsOf: data)
        }
        func length(_ value: UInt64) throws {
            try write(withUnsafeBytes(of: value.bigEndian) { Data($0) })
        }
        try write(Self.signature)
        try length(UInt64(metadata.count))
        try write(metadata)
        for image in loaded.shots.map({ files.image(for: $0.id) }) + ids.map(layouts.wallpaperURL) {
            guard ShotFiles.thumbnail(of: image, maxSize: 32) != nil else { throw PeekloError.unsupportedImage }
            let source = try FileHandle(forReadingFrom: image)
            defer { try? source.close() }
            let size = try source.seekToEnd()
            try length(size)
            try source.seek(toOffset: 0)
            while let chunk = try source.read(upToCount: 1 << 20), !chunk.isEmpty { try write(chunk) }
            guard try source.offset() == size else { throw Self.invalid }
        }
        try output.write(contentsOf: Data(hash.finalize()))
        try output.synchronize()
        try output.close()
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: url)
        }
    }

    enum Mode { case merge, replace }

    struct Restore {
        let stage: URL
        let shots: [Shot]
        let preferences: LibraryPreferences
        let added: Int
        let skipped: Int

        // The staged tree and library are siblings on the same filesystem.
        func install(over root: URL) throws {
            guard renamex_np(stage.path, root.path, UInt32(RENAME_SWAP)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }

    func prepare(from archive: URL, mode: Mode, current: LibraryPreferences) throws -> Restore {
        try checkDestination(archive)
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        var hash = SHA256()
        func read(_ size: Int) throws -> Data {
            guard let data = try input.read(upToCount: size), data.count == size else { throw Self.invalid }
            hash.update(data: data)
            return data
        }
        func length() throws -> UInt64 {
            try read(8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).bigEndian }
        }
        guard try read(Self.signature.count) == Self.signature else { throw Self.invalid }
        let size = try length()
        guard size > 0, size <= 256 << 20 else { throw Self.invalid }
        let manifest = try JSONDecoder().decode(Manifest.self, from: read(Int(size)))
        try manifest.validate()

        let stage = root.deletingLastPathComponent().appendingPathComponent(".Peeklo-\(UUID())")
        let target = LibraryBackup(root: stage)
        var ready = false
        defer { if !ready { try? fm.removeItem(at: stage) } }
        if mode == .merge {
            try fm.copyItem(at: root, to: stage)
        } else {
            try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        func image(to url: URL?) throws {
            var remaining = try length()
            guard remaining > 0 else { throw Self.invalid }
            var output: FileHandle?
            defer { try? output?.close() }
            if let url {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard fm.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
                output = try FileHandle(forWritingTo: url)
            }
            while remaining > 0 {
                let chunk = try read(Int(min(remaining, 1 << 20)))
                try output?.write(contentsOf: chunk)
                remaining -= UInt64(chunk.count)
            }
            try output?.close()
            if let url, ShotFiles.thumbnail(of: url, maxSize: 32) == nil { throw Self.invalid }
        }
        var added = 0
        for shot in manifest.shots {
            let directory = target.files.directory(for: shot.id)
            if fm.fileExists(atPath: directory.path) {
                try image(to: nil)
                continue
            }
            try image(to: directory.appendingPathComponent(ShotFiles.imageName(for: shot.id)))
            try target.files.update(shot)
            if let draft = manifest.drafts[shot.id] { try target.layouts.save(draft, for: shot.id) }
            added += 1
        }
        for id in manifest.backgrounds {
            let url = target.layouts.wallpaperURL(id)
            try image(to: fm.fileExists(atPath: url.path) ? nil : url)
        }
        guard try input.read(upToCount: 32) == Data(hash.finalize()),
              try input.read(upToCount: 1) == nil else { throw Self.invalid }
        let presets = try target.layouts.presets()
        let existing = Set(presets.map(\.id))
        try target.layouts.savePresets(presets + manifest.presets.filter { !existing.contains($0.id) })
        let loaded = try target.files.load()
        guard loaded.skipped == 0 else { throw Self.invalid }
        ready = true
        return Restore(stage: stage, shots: loaded.shots.sorted { $0.capturedAt > $1.capturedAt },
                       preferences: mode == .merge ? current.merging(manifest.preferences) : manifest.preferences,
                       added: added, skipped: manifest.shots.count - added)
    }
}
