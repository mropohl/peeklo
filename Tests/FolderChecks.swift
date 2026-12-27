import Foundation

@MainActor
@main
enum FolderChecks {
    static func main() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        let files = ShotFiles(root: root.appendingPathComponent("Screenshots"))
        let defaults = UserDefaults.standard
        let keys = ["galleryFolders", "galleryFolderNames"]
        let original = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, original) { defaults.set(value, forKey: key) }
        }
        for key in keys { defaults.removeObject(forKey: key) }

        let folder = "Projects"
        for name in ["One", "Two"] {
            var shot = try files.add(from: URL(fileURLWithPath: "PeekloAvatar.png"), title: name, captured: true)
            shot.textIndexed = true
            shot.colors = []
            shot.category = folder
            try files.update(shot)
        }
        let library = LibraryController(files: files)
        let empty = library.createFolder("Empty")!
        precondition(library.deleteFolder(empty))
        precondition(!library.deleteFolder(Shot.inbox))
        library.renameFolder(folder, to: "Current")
        library.category = folder
        library.query = "One"
        precondition(library.visibleShots.count == 1)

        // Temporarily make one metadata destination unavailable.
        let directory = files.directory(for: library.shots[0].id)
        let unavailable = root.appendingPathComponent("Offline")
        try manager.moveItem(at: directory, to: unavailable)
        precondition(!library.deleteFolder(folder))
        precondition(library.galleryFolders.contains(folder) && library.category == folder)
        try manager.moveItem(at: unavailable, to: directory)
        precondition(library.deleteFolder(folder))
        precondition(library.category == nil)

        let reopened = LibraryController(files: files)
        precondition(reopened.galleryFolders.isEmpty && reopened.folderName(for: folder) == folder)
        precondition(reopened.shots.count == 2)
        for shot in reopened.shots {
            precondition(shot.category == Shot.inbox && manager.fileExists(atPath: files.image(for: shot.id).path))
        }
        print("Folder checks passed")
    }
}
