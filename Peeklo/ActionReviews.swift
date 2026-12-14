import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

struct BugReview: View {
    @ObservedObject var library: LibraryController
    let shot: Shot
    @Environment(\.dismiss) private var dismiss
    @State private var draft = BugDraft()
    @State private var message: String?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Bug Report").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") {
                    if library.saveBugDraft(draft, for: shot.id) { dismiss() }
                }.keyboardShortcut(.cancelAction)
            }
            TextField("Title", text: $draft.title).textFieldStyle(.roundedBorder)
            field("Observed", text: $draft.observed)
            field("Expected", text: $draft.expected)
            field("Steps to reproduce", text: $draft.steps)
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("Copy Screenshot", action: copyScreenshot)
                    .disabled(loading || (library.privacyMode && !library.hasRedactions(shot)))
                    .help(library.privacyMode ? "Apply redactions in Markup first" : "Copy the screenshot with its saved markup")
                Spacer()
                Button("Save Markdown…", action: export)
                Button("Copy Report") {
                    guard library.saveBugDraft(draft, for: shot.id) else { return }
                    ClipboardCopy.text(draft.markdown)
                    message = "Report copied."
                }.buttonStyle(.glassProminent)
            }
        }
        .buttonStyle(.glass)
        .padding(19).frame(width: 510)
        .onAppear {
            draft = shot.bugDraft ?? BugDraft(title: shot.title)
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            TextEditor(text: text).frame(height: 53).padding(5)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 7)).accessibilityLabel(title)
        }
    }

    private func export() {
        guard library.saveBugDraft(draft, for: shot.id) else { return }
        let data = Data(draft.markdown.utf8)
        Task {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            panel.nameFieldStringValue = "Bug Report.md"
            guard await panel.begin() == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic); message = "Report saved." }
            catch { message = error.localizedDescription }
        }
    }

    private func copyScreenshot() {
        loading = true
        Task {
            defer { loading = false }
            do { try await library.copyExportedImage(shot.id); message = "Screenshot copied." }
            catch { message = error.localizedDescription }
        }
    }
}

struct ReminderReview: View {
    let shot: Shot
    let added: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var scheduled = true
    @State private var due = Date.now.addingTimeInterval(3_600)
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remind Me").font(.title2.weight(.semibold))
            TextField("Reminder title", text: $title).textFieldStyle(.roundedBorder).disabled(saving)
            Toggle("Set a time", isOn: $scheduled).disabled(saving)
            if scheduled { DatePicker("Remind me at", selection: $due).disabled(saving) }
            Text("The reminder includes a link to this screenshot in Peeklo.").font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button(saving ? "Adding…" : "Add Reminder", action: save).buttonStyle(.glassProminent)
                    .disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (scheduled && due <= .now))
            }
        }
        .buttonStyle(.glass)
        .padding(19).frame(width: 375)
        .onAppear { title = shot.title == "Screenshot" ? "Review screenshot" : shot.title }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = scheduled ? due : nil
        saving = true
        Task {
            defer { saving = false }
            do {
                let store = EKEventStore()
                guard try await store.requestFullAccessToReminders() else {
                    error = "Allow Peeklo in Privacy & Security → Reminders."
                    return
                }
                guard let list = store.defaultCalendarForNewReminders() else {
                    error = "Set a default list in Reminders and try again."
                    return
                }
                let reminder = EKReminder(eventStore: store)
                reminder.calendar = list
                reminder.title = name
                let link = ScreenshotLink.open(shot.id)
                reminder.url = link
                reminder.notes = "Open screenshot in Peeklo: \(link.absoluteString)"
                if let target {
                    reminder.dueDateComponents = Calendar.current.dateComponents(in: .current, from: target)
                    reminder.addAlarm(EKAlarm(absoluteDate: target))
                }
                try store.save(reminder, commit: true)
                added()
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
