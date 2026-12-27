import SwiftUI
import UniformTypeIdentifiers

struct BackupSettings: View {
    @ObservedObject var library: LibraryController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var size = "Calculating…"
    @State private var incoming: URL?
    @State private var chooseMode = false
    @State private var confirmReplace = false

    private var busy: Bool { library.backupActivity != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Data & Backup").peekloTitle()
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(busy)
            }
            HStack {
                Label("\(library.shots.count) screenshots · \(size)", systemImage: "internaldrive")
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.open(library.files.root) }
            }
            Divider()
            Text("Move your library").peekloHeadline()
            Text("A .peeklo file includes screenshots, edits, folders, layouts, presets and preferences. Import it on another Mac to continue editing.")
            Label("Backups are unencrypted and include originals under redactions. Only use trusted files and private folders.",
                  systemImage: "lock.open").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Export Library…", action: export)
                Button("Import Library…", action: selectBackup).disabled(library.isEditingScreenshot)
            }.disabled(busy)
            if library.isEditingScreenshot {
                Text("Close Markup or Layout to import.").font(.caption)
            }
            Divider()
            HStack {
                Text("Automatic backups").peekloHeadline()
                Spacer()
                if library.backupFolder != nil {
                    Button("Turn Off") { library.scheduleBackups(in: nil) }
                }
                Button(library.backupFolder == nil ? "Choose Folder…" : "Change…", action: chooseFolder)
            }.disabled(busy)
            Text("Back up daily while Peeklo is running. Keep the last three copies in a local folder or iCloud Drive.")
                .font(.callout).foregroundStyle(.secondary)
            if let folder = library.backupFolder {
                Button(folder.path) { NSWorkspace.shared.open(folder) }
                    .buttonStyle(.link).lineLimit(1).truncationMode(.middle).help(folder.path)
                if let last = library.lastBackup {
                    Text("Last automatic backup \(last.formatted())").font(.caption)
                }
                if let error = library.automaticBackupError {
                    Text("Automatic backup failed. \(error)").foregroundStyle(.red)
                }
            }
            if let activity = library.backupActivity {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(activity)
                }
                .transition(.opacity)
            } else if let message = library.backupMessage {
                Text(message).textSelection(.enabled)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: busy)
        .buttonStyle(.glass)
        .padding(24)
        .frame(width: 510, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled(busy)
        .task(id: busy) {
            guard !busy else { return }
            let store = library.backup
            let bytes = await Task.detached(priority: .utility) { try? store.usage() }.value
            size = bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Size unavailable"
        }
        .confirmationDialog("Import \(incoming?.lastPathComponent ?? "library")?", isPresented: $chooseMode, titleVisibility: .visible) {
            Button("Merge") { if let incoming { library.restoreLibrary(from: incoming, mode: .merge) } }
            Button("Replace…", role: .destructive) { confirmReplace = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Merge adds missing items and keeps local edits and preferences. Replace restores the entire backup.")
        }
        .alert("Replace this Mac’s library?", isPresented: $confirmReplace) {
            Button("Cancel", role: .cancel) {}
            Button("Replace Library", role: .destructive) {
                if let incoming { library.restoreLibrary(from: incoming, mode: .replace) }
            }
        } message: {
            Text("Your current library (\(library.shots.count) screenshots) will move to Trash. The backup’s folders, shortcut and privacy settings will replace yours.")
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Peeklo-\(Date().ISO8601Format(.iso8601.year().month().day())).peeklo"
        panel.allowedContentTypes = [UTType(filenameExtension: "peeklo") ?? .data]
        if panel.runModal() == .OK, let url = panel.url { library.exportLibrary(to: url) }
    }

    private func selectBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "peeklo") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            incoming = url
            chooseMode = true
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Back Up Here"
        if panel.runModal() == .OK, let url = panel.url { library.scheduleBackups(in: url) }
    }
}
