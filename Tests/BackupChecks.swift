import Foundation
import CoreGraphics

@main
struct BackupChecks {
    static func main() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let source = LibraryBackup(root: temp.appendingPathComponent("Source"))
        let dest = LibraryBackup(root: temp.appendingPathComponent("Destination"))
        let shots = ShotFiles(root: source.root.appendingPathComponent("Screenshots"))
        let local = ShotFiles(root: dest.root.appendingPathComponent("Screenshots"))
        let layouts = LayoutStore(root: source.root.appendingPathComponent("Layouts"))
        let restored = LayoutStore(root: dest.root.appendingPathComponent("Layouts"))
        let archive = temp.appendingPathComponent("test.peeklo")
        let image = URL(fileURLWithPath: "PeekloAvatar.png")
        var shot = try shots.add(from: image, title: "Original", captured: true,
                                 context: .init(method: "Region", activeApp: "Safari", display: "Studio Display"))
        // Legacy metadata must survive an edit and a backup without affecting search.
        shot.calendar = CalendarSuggestion(title: "Old event", start: "", end: "", location: "")
        shot.email = EmailSuggestion(subject: "Old subject", body: "Old body")
        shot.bugDraft = BugDraft(title: "LegacyReport")
        precondition(shot.match(["LegacyReport"], folder: "Work") == nil)
        precondition(shot.needsTextIndex)
        let bitmap = CGContext(data: nil, width: 100, height: 20, bitsPerComponent: 8, bytesPerRow: 400,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (x, width, color) in [(0, 75, CGColor(red: 0, green: 0, blue: 1, alpha: 1)),
                                  (75, 23, CGColor(red: 1, green: 1, blue: 1, alpha: 1)),
                                  (98, 2, CGColor(red: 1, green: 0, blue: 0, alpha: 1))] {
            bitmap.setFillColor(color)
            bitmap.fill(CGRect(x: x, y: 0, width: width, height: 20))
        }
        shot.colors = ScreenshotColor.detect(in: bitmap.makeImage()!)
        precondition(shot.colors == [.blue, .white])
        precondition(shot.match(["Blue"], folder: "Job") == .metadata)
        precondition(shot.match(["red"], folder: "Red") == .metadata)
        precondition(shot.match(["color:red"], folder: "Red") == nil)
        shot.textIndexed = true
        precondition(!shot.needsTextIndex)
        shot.category = "Work"
        shot.crop = CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.7)
        shot.tags = ["Demo"]
        shot.recognizedText = "Searchable"
        precondition(shot.match(["safari", "demo", "job"], folder: "Job") == .metadata)
        precondition(shot.match(["studio", "searchable", "color:blue"], folder: "Job") == .text)
        precondition(shot.match(["studio", "missing"], folder: "Job") == nil)
        shot.markup = [ImageMark(tool: .redact, start: .zero, end: CGPoint(x: 4, y: 4), color: EditColor.parse("#344ED8"))]
        try shots.update(shot)
        let wallpaper = try layouts.importWallpaper(Data(contentsOf: image))
        var draft = SavedLayout(screenshots: [shot.id])
        draft.appearance.wallpaper = .imported(wallpaper)
        try layouts.save(draft, for: shot.id)
        try layouts.savePresets([LayoutPreset(name: "Example", appearance: draft.appearance)])
        let prefs = LibraryPreferences(folders: ["Work", "Empty"], names: ["Work": "Job"],
                                       privacy: true, systemShortcut: false, dismissAfterPaste: true)
        var current = prefs
        current.privacy = false
        current.names["Work"] = "Local"
        current.folders = ["Work"]
        let original = try local.add(from: image, title: "Local", captured: true)
        try source.export(to: archive, preferences: prefs)
        try source.export(to: archive, preferences: prefs)
        let size = try source.usage()
        precondition(size > 0)
        let merge = try dest.prepare(from: archive, mode: .merge, current: current)
        precondition(merge.added == 1 && merge.shots.count == 2 && merge.shots.contains(original))
        precondition(merge.preferences.folders == prefs.folders && merge.preferences.names == current.names)
        precondition(!merge.preferences.privacy)
        try merge.install(over: dest.root)
        var edit = shot
        edit.title = "Keep this edit"
        try local.update(edit)
        let again = try dest.prepare(from: archive, mode: .merge, current: current)
        precondition(again.skipped == 1 && again.shots.contains(edit))
        try again.install(over: dest.root)
        let count = try restored.presets().count
        precondition(count == 1)
        let replace = try dest.prepare(from: archive, mode: .replace, current: current)
        try replace.install(over: dest.root)
        let loaded = try local.load()
        precondition(loaded.shots == [shot] && replace.preferences == prefs)
        let saved = try restored.layout(for: shot.id)
        let wallpaperBytes = try Data(contentsOf: restored.wallpaperURL(wallpaper))
        let bytes = try Data(contentsOf: image)
        let originalBytes = try Data(contentsOf: local.image(for: shot.id))
        precondition(saved == draft && wallpaperBytes == bytes && originalBytes == bytes)
        var damaged = try Data(contentsOf: archive)
        damaged[damaged.count - 1] ^= 1
        for bad in [damaged, damaged.prefix(20), Data("wrong format".utf8)] {
            try bad.write(to: archive)
            do {
                _ = try dest.prepare(from: archive, mode: .replace, current: current)
                fatalError("Invalid archive accepted")
            } catch {}
            let intact = try local.load()
            precondition(intact.shots == [shot])
        }
        do {
            try source.export(to: source.root.appendingPathComponent("bad.peeklo"), preferences: prefs)
            fatalError("Recursive backup allowed")
        } catch {}
        print("Backup checks passed")
    }
}
