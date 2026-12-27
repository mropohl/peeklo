import AppKit
import SwiftUI

@MainActor
final class LibraryController: ObservableObject {
    enum Sort: String, CaseIterable, Identifiable {
        case newest = "Newest first"
        case oldest = "Oldest first"
        case title = "By title"
        var id: Self { self }
    }

    let files: ShotFiles
    @Published var backupActivity: String?
    @Published var backupMessage: String?
    @Published var backupFolder = UserDefaults.standard.url(forKey: "backupFolder")
    @Published var lastBackup = UserDefaults.standard.object(forKey: "lastBackup") as? Date
    @Published var automaticBackupError: String?
    var didRestore: (() -> Void)?
    private var libraryGeneration = UUID()
    @Published private(set) var galleryVersions: [UUID: Int] = [:]

    func refreshThumbnail(_ id: UUID) {
        galleryVersions[id, default: 0] += 1
    }

    func galleryImage(for id: UUID) async -> CGImage? {
        guard let layoutRequest = try? thumbnailRequest(id) else { return nil }
        let store = layouts
        let worker = Task.detached(priority: .utility) { () throws -> CGImage? in
            let layout = layoutRequest.layout
            var images: [CGImage] = []
            for source in layoutRequest.sources {
                try Task.checkCancellation()
                if source.marks.isEmpty && source.crop == nil {
                    guard let image = ShotFiles.galleryThumbnail(of: source.url) else { return nil }
                    images.append(image)
                } else {
                    images.append(try MarkupRender.render(source.url, marks: source.marks, crop: source.crop, maxSize: 720))
                }
            }
            guard let layout else { return images.first }
            var wallpaper: CGImage?
            if let background = layout.appearance.wallpaper {
                guard let url = background.url(in: store),
                      let loaded = ShotFiles.thumbnail(of: url, maxSize: 720) else { return nil }
                wallpaper = loaded
            }
            let sizes = images.map { CGSize(width: $0.width, height: $0.height) }
            return try PresentationRender.image(images, layout: layout.geometry(for: sizes),
                style: PresentationStyle(appearance: layout.appearance, wallpaper: wallpaper),
                marks: layout.marks ?? [], maxSize: 720)
        }
        return await withTaskCancellationHandler {
            try? await worker.value
        } onCancel: { worker.cancel() }
    }

    private func thumbnailRequest(_ id: UUID) throws -> ImageExport {
        let layout = try savedLayout(for: id)
        let sources = try exportSources(layout?.screenshots ?? [id], operation: "previewing", requireRedactions: false)
        return ImageExport(layout: layout, sources: sources)
    }

    private var pendingIndex: [UUID] = []
    @Published private(set) var indexing = false
    var layouts: LayoutStore { LayoutStore(root: files.root.deletingLastPathComponent().appendingPathComponent("Layouts", isDirectory: true)) }
    let gmail = GmailConnection()
    @Published private(set) var shots: [Shot] = [] {
        didSet {
            rememberFolders()
        }
    }
    @Published private(set) var selection = GallerySelection()
    @Published private var savedFolders = Set(UserDefaults.standard.stringArray(forKey: "galleryFolders") ?? [])
    @Published private var folderNames = UserDefaults.standard.dictionary(forKey: "galleryFolderNames") as? [String: String] ?? [:]
    @Published var category: String?
    @Published var tag: String?
    @Published var query = ""
    @Published var searchRequest = UUID()
    @Published var sort: Sort = .newest
    @Published var notice: String?
    @Published var shortcutError: String?
    @Published var preview: ScreenshotPreview?
    @Published var isMarkingUp = false
    @Published var presentationIDs: [UUID]?
    @Published var showSettings = false
    @Published var useSystemChord = UserDefaults.standard.bool(forKey: "systemChord") {
        didSet { UserDefaults.standard.set(useSystemChord, forKey: "systemChord") }
    }
    @Published var privacyMode = UserDefaults.standard.bool(forKey: "privacyReview") {
        didSet { UserDefaults.standard.set(privacyMode, forKey: "privacyReview") }
    }
    var changeShortcut: ((Bool) -> Void)?
    var shortcut: String { useSystemChord ? "⌘⇧4" : "⌥⌘⇧4" }
    var folders: [String] {
        savedFolders.union(Shot.categories)
            .sorted { folderName(for: $0).localizedStandardCompare(folderName(for: $1)) == .orderedAscending }
    }
    var showsFolderTiles: Bool {
        category == nil && tag == nil && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var folderCounts: [String: Int] {
        shots.reduce(into: [:]) { $0[$1.category, default: 0] += 1 }
    }
    var galleryFolders: [String] {
        folders.filter(savedFolders.contains)
    }
    func folderName(for key: String) -> String { folderNames[key] ?? key }
    var isEditingScreenshot: Bool { isMarkingUp || presentationIDs != nil || preview?.cropping == true }
    var tags: [String] {
        Set(shots.flatMap { $0.tags ?? [] }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    init(files: ShotFiles = .live) {
        self.files = files
        do {
            let loaded = try files.load()
            shots = loaded.shots.sorted { $0.capturedAt > $1.capturedAt }
            rebuildIndexQueue()
            rememberFolders()
            if loaded.skipped > 0 { notice = "Peeklo could not read \(loaded.skipped) screenshot records. Their files remain in your library folder." }
        } catch { notice = error.localizedDescription }
    }

    var searchTerms: [String] { query.split(whereSeparator: \.isWhitespace).map(String.init) }

    var visibleShots: [Shot] {
        if showsFolderTiles { return shots.sorted { $0.capturedAt > $1.capturedAt } }
        let terms = searchTerms
        return shots.filter { shot in
            let matchesFolder = category == nil || shot.category == category
            let matchesTag = tag.map { shot.tags?.contains($0) == true } ?? true
            guard matchesFolder && matchesTag else { return false }
            return shot.match(terms, folder: folderName(for: shot.category)) != nil
        }.sorted(by: galleryOrder)
    }

    func previewOrder(for id: UUID) -> [UUID] {
        let visible = visibleShots.map(\.id)
        return visible.contains(id) ? visible : shots.sorted(by: galleryOrder).map(\.id)
    }

    private func galleryOrder(_ left: Shot, _ right: Shot) -> Bool {
        switch sort {
        case .newest: return left.capturedAt > right.capturedAt
        case .oldest: return left.capturedAt < right.capturedAt
        case .title: return left.title.localizedStandardCompare(right.title) == .orderedAscending
        }
    }

    var selectedShots: [Shot] {
        guard !selection.ids.isEmpty else { return [] }
        return visibleShots.filter { selection.ids.contains($0.id) }
    }

    func clickShot(_ id: UUID, extending: Bool, toggling: Bool) {
        let order = extending ? visibleShots.map(\.id) : []
        selection.click(id, order: order, extending: extending, toggling: toggling)
    }

    func replaceSelection(_ ids: Set<UUID>, anchor: UUID? = nil) {
        if selection.ids != ids || selection.anchor != anchor { selection.replace(ids, anchor: anchor) }
    }

    func retainSelection(in visible: Set<UUID>) {
        let anchor = selection.anchor.flatMap { visible.contains($0) ? $0 : nil }
        replaceSelection(selection.ids.intersection(visible), anchor: anchor)
    }

    func selectAllShots() {
        let order = visibleShots.map(\.id)
        replaceSelection(Set(order), anchor: order.first)
    }

    func createFolder(_ value: String) -> String? {
        guard let name = validatedFolderName(value) else { return nil }
        let key = folders.contains(name) ? UUID().uuidString : name
        if key != name { saveFolderName(name, for: key) }
        saveFolders(savedFolders.union([key]))
        return key
    }

    func renameFolder(_ key: String, to value: String) {
        guard key != Shot.inbox, folders.contains(key),
              let name = validatedFolderName(value, excluding: key), name != folderName(for: key) else { return }
        saveFolderName(name, for: key)
    }

    private func saveFolderName(_ name: String, for key: String) {
        folderNames[key] = name
        UserDefaults.standard.set(folderNames, forKey: "galleryFolderNames")
    }

    private func rememberFolders() {
        saveFolders(savedFolders.union(shots.map(\.category)).subtracting([Shot.inbox]))
    }

    private func saveFolders(_ folders: Set<String>) {
        guard savedFolders != folders else { return }
        savedFolders = folders
        UserDefaults.standard.set(folders.sorted(), forKey: "galleryFolders")
    }

    private func validatedFolderName(_ value: String, excluding key: String? = nil) -> String? {
        let name = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, name.count <= 48 else {
            notice = "Use a folder name between 1 and 48 characters."
            return nil
        }
        guard !([Shot.inbox] + folders).contains(where: {
            $0 != key && folderName(for: $0).localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else {
            notice = "A folder named “\(name)” already exists."
            return nil
        }
        return name
    }

    @discardableResult
    func add(_ urls: [URL], captured: Bool, context: Shot.CaptureContext? = nil) -> Shot? {
        var first: Shot?
        for url in urls {
            do {
                let title = captured ? "Screenshot" : url.deletingPathExtension().lastPathComponent
                let shot = try files.add(from: url, title: title, captured: captured, context: context)
                shots.append(shot)
                first = first ?? shot
                pendingIndex.append(shot.id)
            } catch { notice = error.localizedDescription }
        }
        startIndexing()
        return first
    }

    private func rebuildIndexQueue() {
        pendingIndex = shots.reversed().filter { $0.needsTextIndex || $0.colors == nil }.map(\.id)
        startIndexing()
    }

    // One Vision request at a time. New captures take priority over older records.
    private func startIndexing() {
        guard !indexing, !pendingIndex.isEmpty else { return }
        indexing = true
        Task {
            defer { indexing = false }
            while let id = pendingIndex.popLast() {
                let generation = libraryGeneration
                guard let shot = shots.first(where: { $0.id == id }) else { continue }
                let url = files.image(for: id)
                let (text, colors) = await Task.detached(priority: .utility) {
                    let palette = shot.colors == nil
                        ? ShotFiles.thumbnail(of: url, maxSize: 128).flatMap(ScreenshotColor.detect) : nil
                    let text = shot.needsTextIndex ? try? ShotFiles.readText(in: url) : nil
                    return (text, palette)
                }.value
                // A restore compares the live library against its starting snapshot.
                while backupActivity != nil { try? await Task.sleep(for: .milliseconds(200)) }
                guard generation == libraryGeneration, text != nil || colors != nil,
                      var latest = shots.first(where: { $0.id == id }) else { continue }
                if let text, latest.needsTextIndex {
                    latest.recognizedText = text
                    latest.textIndexed = true
                }
                if let colors { latest.colors = colors }
                persist(latest)
            }
        }
    }

    func rename(_ shot: Shot, to name: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, var updated = shots.first(where: { $0.id == shot.id }), title != updated.title else { return }
        updated.title = String(title.prefix(120))
        updated.titleWasEdited = true
        persist(updated)
    }

    @discardableResult
    func move(_ entries: [Shot], to category: String) -> Bool {
        guard category == Shot.inbox || folders.contains(category) else { return false }
        let ids = Set(entries.map(\.id))
        return moveShots(ids, to: category) == ids
    }

    func groupScreenshots(_ dragged: Set<UUID>, onto target: UUID) -> String? {
        guard !dragged.isEmpty, !dragged.contains(target) else { return nil }
        let ids = dragged.union([target])
        guard ids.isSubset(of: Set(shots.map(\.id))) else { return nil }
        let keys = folders
        let occupied = Set(([Shot.inbox] + keys + keys.map(folderName(for:))).map { $0.lowercased() })
        let base = "New Folder"
        var name = base
        var suffix = 2
        while occupied.contains(name.lowercased()) {
            name = "\(base) \(suffix)"
            suffix += 1
        }
        return moveShots(ids, to: name, first: target).isEmpty ? nil : name
    }

    private func moveShots(_ ids: Set<UUID>, to category: String, first: UUID? = nil) -> Set<UUID> {
        var moved: Set<UUID> = []
        var errors: [Error] = []
        var updated = shots
        var indices = updated.indices.filter { ids.contains(updated[$0].id) }
        if let first, let start = indices.firstIndex(where: { updated[$0].id == first }) {
            indices.swapAt(0, start)
        }
        for index in indices {
            var shot = updated[index]
            shot.category = category
            shot.categoryWasEdited = true
            do {
                try files.update(shot)
                updated[index] = shot
                moved.insert(shot.id)
            } catch {
                errors.append(error)
                if shot.id == first { break }
            }
        }
        if let first, moved == [first], let index = indices.first {
            // A grouped drop needs at least one dragged screenshot in addition to its target.
            do {
                try files.update(shots[index])
                updated[index] = shots[index]
                moved.remove(first)
            } catch { errors.append(error) }
        }
        if !moved.isEmpty {
            shots = updated
            discardSelection(moved)
        }
        reportBatchErrors(errors, action: "move", succeeded: moved.count)
        return moved
    }

    func saveMarkup(_ marks: [ImageMark], for id: UUID) -> Bool {
        guard var shot = shots.first(where: { $0.id == id }) else { return false }
        shot.markup = marks
        return persist(shot)
    }

    func saveSourceEdits(_ marks: [ImageMark], crop: CGRect?, for id: UUID) -> Bool {
        guard var shot = shots.first(where: { $0.id == id }) else { return false }
        shot.markup = marks
        shot.crop = crop
        return persist(shot)
    }

    func saveBugDraft(_ draft: BugDraft, for id: UUID) -> Bool {
        guard var shot = shots.first(where: { $0.id == id }) else { return false }
        shot.bugDraft = draft
        return persist(shot)
    }

    func hasRedactions(_ shot: Shot) -> Bool {
        (shot.markup ?? []).contains(where: \.redactsImage)
    }

    func copyExportedImage(_ id: UUID) async throws {
        try await copyExportedImages([id])
    }

    func saveExportedImage(_ id: UUID, to destination: URL) async throws {
        try await exportImages([id], operation: "saving") { images in
            try images[0].write(to: destination, options: .atomic)
        }
    }

    func copySelectedImages() {
        let ids = selectedShots.map(\.id)
        guard !ids.isEmpty else { return }
        Task { do { try await copyExportedImages(ids) } catch { notice = error.localizedDescription } }
    }

    private func copyExportedImages(_ ids: [UUID]) async throws {
        try await exportImages(ids, operation: "copying", write: ClipboardCopy.images)
    }

    func savedLayout(for id: UUID) throws -> SavedLayout? {
        try layouts.layout(for: id)?.retaining(Set(shots.map(\.id)), fallback: id)
    }

    private struct ImageExport: Equatable, Sendable {
        let layout: SavedLayout?
        let sources: [PresentationSource]
    }

    private func imageExports(_ ids: [UUID], operation: String) throws -> [ImageExport] {
        try ids.map { id in
            guard shots.contains(where: { $0.id == id }) else {
                throw PeekloError.service("This screenshot is no longer in your gallery.")
            }
            let layout = try savedLayout(for: id)
            return ImageExport(layout: layout, sources: try exportSources(layout?.screenshots ?? [id], operation: operation))
        }
    }

    private func exportImages(_ ids: [UUID], operation: String, write: ([Data]) throws -> Void) async throws {
        let requests = try imageExports(ids, operation: operation)
        let store = layouts
        let images = try await Task.detached(priority: .userInitiated) {
            try requests.map { request in
                try Task.checkCancellation()
                if let layout = request.layout {
                    let images = try Self.loadPresentationImages(request.sources)
                    let wallpaper: CGImage?
                    if let background = layout.appearance.wallpaper {
                        guard let url = background.url(in: store), let image = ShotFiles.thumbnail(of: url, maxSize: 2_880) else {
                            throw PeekloError.service("Peeklo couldn’t open the saved background image.")
                        }
                        wallpaper = image
                    } else {
                        wallpaper = nil
                    }
                    return try PresentationRender.png(images.map(\.image), layout: layout.geometry(for: images.map(\.size)),
                                                      style: PresentationStyle(appearance: layout.appearance, wallpaper: wallpaper),
                                                      marks: layout.marks ?? [])
                }
                let source = request.sources[0]
                if source.marks.isEmpty && source.crop == nil { return try Data(contentsOf: source.url) }
                return try MarkupRender.png(source.url, marks: source.marks, crop: source.crop)
            }
        }.value
        try Task.checkCancellation()
        guard requests == (try imageExports(ids, operation: operation)) else {
            throw PeekloError.service("The screenshot changed during export. Try again to include the latest edits.")
        }
        try write(images)
    }

    func loadPresentation(_ ids: [UUID]) async throws -> [PresentationImage] {
        let sources = try exportSources(ids, operation: "opening", requireRedactions: false)
        guard !sources.isEmpty else { return [] }
        let worker = Task.detached(priority: .userInitiated) {
            try Self.loadPresentationImages(sources)
        }
        let images = try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
        return images
    }

    nonisolated private static func loadPresentationImages(_ sources: [PresentationSource]) throws -> [PresentationImage] {
        let maxSize = max(1, min(4_096, Int(sqrt(32_000_000 / Double(max(1, sources.count))))))
        return try sources.map { source in
            try Task.checkCancellation()
            // Flatten source-level masks before scaling or placing the tile.
            let image = try source.marks.isEmpty && source.crop == nil
                ? ShotFiles.thumbnail(of: source.url, maxSize: maxSize)
                : ShotFiles.thumbnail(of: MarkupRender.png(source.url, marks: source.marks, crop: source.crop), maxSize: maxSize)
            guard let image else {
                throw PeekloError.service("One of these screenshots couldn’t be opened.")
            }
            return PresentationImage(source: source, image: image)
        }
    }

    private func exportSources(_ ids: [UUID], operation: String, requireRedactions: Bool = true) throws -> [PresentationSource] {
        let byID = Dictionary(uniqueKeysWithValues: shots.map { ($0.id, $0) })
        return try ids.map { id in
            guard let shot = byID[id] else { throw PeekloError.service("Some screenshots are no longer in the gallery.") }
            guard !requireRedactions || !privacyMode || hasRedactions(shot) else { throw redactionsRequired(for: operation) }
            return PresentationSource(id: id, url: files.image(for: id), marks: shot.markup ?? [], crop: shot.crop)
        }
    }

    private func redactionsRequired(for operation: String) -> PeekloError {
        .service("Review and save redactions in Markup before \(operation) the screenshots.")
    }

    @discardableResult
    func trash(_ shot: Shot) -> Bool {
        trash([shot]).contains(shot.id)
    }

    @discardableResult
    func trash(_ entries: [Shot], onFailure: () -> Void = {}) -> Set<UUID> {
        guard let first = entries.first else { return [] }
        let alert = NSAlert()
        alert.messageText = entries.count == 1
            ? "Move “\(first.title)” to the Trash?"
            : "Move \(entries.count) screenshots to the Trash?"
        alert.informativeText = "Peeklo will move the selected images and their saved information to the macOS Trash."
        let move = alert.addButton(withTitle: "Move to Trash")
        move.hasDestructiveAction = true
        move.keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        // Floating previews can request deletion while another app is active.
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        guard alert.runModal() == .alertFirstButtonReturn else { return [] }

        var removed: Set<UUID> = []
        var errors: [Error] = []
        for shot in entries {
            do {
                try files.trash(shot)
                removed.insert(shot.id)
            } catch { errors.append(error) }
        }
        if !removed.isEmpty {
            shots.removeAll { removed.contains($0.id) }
            discardSelection(removed)
        }
        reportBatchErrors(errors, action: "move to Trash", succeeded: removed.count)
        if !errors.isEmpty { onFailure() }
        return removed
    }

    private func discardSelection(_ ids: Set<UUID>) {
        let anchor = selection.anchor.flatMap { ids.contains($0) ? nil : $0 }
        replaceSelection(selection.ids.subtracting(ids), anchor: anchor)
    }

    private func reportBatchErrors(_ errors: [Error], action: String, succeeded: Int) {
        guard let error = errors.first else { return }
        if errors.count == 1 && succeeded == 0 { notice = error.localizedDescription; return }
        notice = "Couldn’t \(action) \(errors.count) of \(errors.count + succeeded) screenshots. \(error.localizedDescription)"
    }

    @discardableResult
    private func persist(_ shot: Shot) -> Bool {
        guard let index = shots.firstIndex(where: { $0.id == shot.id }) else { return false }
        do {
            try files.update(shot)
            let changed = shots[index].markup != shot.markup || shots[index].crop != shot.crop
            shots[index] = shot
            if changed { refreshThumbnail(shot.id) }
            return true
        } catch { notice = error.localizedDescription; return false }
    }

    func copyImage(_ id: UUID) {
        Task { do { try await copyExportedImage(id) } catch { notice = error.localizedDescription } }
    }
}

extension LibraryController {
    var backup: LibraryBackup { LibraryBackup(root: files.root.deletingLastPathComponent()) }

    private var preferences: LibraryPreferences {
        .init(folders: savedFolders, names: folderNames, privacy: privacyMode, systemShortcut: useSystemChord,
              dismissAfterPaste: UserDefaults.standard.bool(forKey: "capturePasteDismissalEnabled"))
    }

    func startBackupSchedule() {
        Task { [weak self] in
            while self != nil && !Task.isCancelled {
                self?.runBackupIfDue()
                try? await Task.sleep(for: .seconds(900))
            }
        }
    }

    func scheduleBackups(in folder: URL?) {
        do {
            if let folder { try backup.checkDestination(folder) }
            backupFolder = folder
            lastBackup = nil
            automaticBackupError = nil
            backupMessage = nil
            UserDefaults.standard.set(folder, forKey: "backupFolder")
            UserDefaults.standard.removeObject(forKey: "lastBackup")
            runBackupIfDue()
        } catch { backupMessage = error.localizedDescription }
    }

    private func runBackupIfDue() {
        guard let folder = backupFolder, backupActivity == nil,
              lastBackup.map({ Date().timeIntervalSince($0) >= 86400 }) ?? true else { return }
        let defaults = UserDefaults.standard
        let device = defaults.string(forKey: "backupDevice") ?? UUID().uuidString
        defaults.set(device, forKey: "backupDevice")
        let slot = defaults.integer(forKey: "backupSlot") % 3
        let destination = folder.appendingPathComponent("Peeklo-\(device)-\(slot + 1).peeklo")
        exportLibrary(to: destination, automatic: true)
    }

    func exportLibrary(to url: URL, automatic: Bool = false) {
        guard backupActivity == nil else { return }
        backupActivity = "Backing up library…"
        backupMessage = nil
        let store = backup, settings = preferences
        Task {
            defer { backupActivity = nil }
            do {
                try await Task.detached(priority: .utility) {
                    try store.export(to: url, preferences: settings)
                }.value
                if automatic {
                    lastBackup = Date()
                    let defaults = UserDefaults.standard
                    defaults.set(lastBackup, forKey: "lastBackup")
                    defaults.set((defaults.integer(forKey: "backupSlot") + 1) % 3, forKey: "backupSlot")
                    automaticBackupError = nil
                } else { backupMessage = "Saved \(url.lastPathComponent)." }
            } catch {
                if automatic { automaticBackupError = error.localizedDescription }
                else { backupMessage = error.localizedDescription }
            }
        }
    }

    func restoreLibrary(from url: URL, mode: LibraryBackup.Mode) {
        guard backupActivity == nil else { return }
        backupActivity = "Checking and restoring library…"
        backupMessage = nil
        let store = backup, settings = preferences, original = shots
        Task {
            defer { backupActivity = nil }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try store.prepare(from: url, mode: mode, current: settings)
                }.value
                do {
                    guard original == shots, settings == preferences, !isEditingScreenshot else {
                        throw PeekloError.service("The library changed during import. Finish editing and try again.")
                    }
                    try result.install(over: store.root)
                } catch {
                    try? FileManager.default.removeItem(at: result.stage)
                    throw error
                }
                if mode == .replace { libraryGeneration = UUID() }
                ShotFiles.clearGalleryCache()
                preview = nil
                selection = GallerySelection()
                category = nil
                tag = nil
                query = ""
                saveFolders(result.preferences.folders)
                folderNames = result.preferences.names
                let defaults = UserDefaults.standard
                defaults.set(folderNames, forKey: "galleryFolderNames")
                if mode == .replace {
                    privacyMode = result.preferences.privacy
                    defaults.set(result.preferences.dismissAfterPaste, forKey: "capturePasteDismissalEnabled")
                    changeShortcut?(result.preferences.systemShortcut)
                }
                shots = result.shots
                for shot in shots { refreshThumbnail(shot.id) }
                rebuildIndexQueue()
                didRestore?()
                backupMessage = "Imported \(result.added) screenshots. Skipped \(result.skipped) duplicates."
                do {
                    if mode == .replace {
                        try FileManager.default.trashItem(at: result.stage, resultingItemURL: nil)
                    } else {
                        try await Task.detached(priority: .utility) {
                            try FileManager.default.removeItem(at: result.stage)
                        }.value
                    }
                } catch {
                    backupMessage = "Import complete. Previous files remain at \(result.stage.path)."
                }
            } catch { backupMessage = error.localizedDescription }
        }
    }
}
