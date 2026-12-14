import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

struct ScreenshotDetail: View {
    @ObservedObject var library: LibraryController
    let id: UUID
    let dismiss: () -> Void
    let thumbnail: GalleryOrigin?
    let quickImage: CGImage?
    let willOpen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: CGImage?
    @State private var imageInfo: ShotFiles.ImageInfo?
    @State private var expanded = false
    @State private var imageUnavailable = false
    @State private var showLoading = false
    @State private var copied = false
    @State private var savingImage = false
    @State private var editingEvent = false
    @State private var editingEmail = false
    @State private var toast: String?
    @State private var workflow: Workflow?
    @State private var showMore = false
    @State private var pendingAction: (() -> Void)?
    @State private var markup = InlineMarkupSession()
    @State private var layoutDraft: SavedLayout?
    @State private var reviewingOriginal = false

    private enum Workflow: String, Identifiable {
        case extract, bug, reminder
        var id: Self { self }
    }

    var body: some View {
        GeometryReader { geometry in
            if let shot = library.shots.first(where: { $0.id == id }) {
                let markupActive = library.isMarkingUp
                let composition = reviewingOriginal ? nil : layoutDraft
                let tab: ScreenshotSidebarTabs.Tab = markupActive ? .markup : library.presentationIDs == nil ? .details : .layout
                let compact = geometry.size.width < 760
                let layout = ScreenshotDetailLayout(size: geometry.size, toolbarHeight: WindowToolbarLayout.bottom)
                let screenshot = image ?? quickImage
                let initial = !expanded && !reduceMotion ? thumbnail?.frame : nil
                let shadowOpacity = colorScheme == .dark ? 0.40 : 0.18
                let marks = shot.markup ?? []
                let drawing = screenshot.map { MarkupRender.Drawing(marks, size: CGSize(width: $0.width, height: $0.height)) }
                let imageFrame = initial ?? screenshot.map {
                    layout.fit(CGSize(width: $0.width, height: $0.height), markupBounds: drawing?.bounds)
                } ?? layout.imageArea
                ZStack {
                    Color.clear.allowsHitTesting(false).accessibilityHidden(true)
                    if initial == nil {
                        ScreenshotCanvasCard()
                            .frame(width: layout.canvas.width, height: layout.canvas.height)
                            .position(x: layout.canvas.midX, y: layout.canvas.midY)
                            .transition(.opacity)
                    }
                    if let composition {
                        InlinePresentation(library: library,
                                           draft: Binding(get: { layoutDraft ?? composition }, set: { _ = saveLayout($0) }),
                                           detailLayout: layout, tab: tab, markup: markup,
                                           selectTab: { showTab($0, for: shot) }, reviewSource: { reviewOriginal(shot) }) {
                            screenshotSidebar(shot)
                        }
                    } else if let image = screenshot {
                        Image(decorative: image, scale: 1)
                            .resizable().interpolation(.high).scaledToFill()
                            .frame(width: imageFrame.width, height: imageFrame.height)
                            .clipShape(.rect(cornerRadius: initial == nil ? 11 : 19))
                            .shadow(color: .black.opacity(initial == nil ? shadowOpacity : 0), radius: 24, x: 0, y: 10)
                            .position(x: imageFrame.midX, y: imageFrame.midY)
                            .accessibilityLabel(shot.title)
                    } else if imageUnavailable {
                        ContentUnavailableView("Screenshot Unavailable", systemImage: "photo")
                            .frame(width: imageFrame.width, height: imageFrame.height)
                            .position(x: imageFrame.midX, y: imageFrame.midY)
                    } else if showLoading {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel("Loading Screenshot")
                            .position(x: imageFrame.midX, y: imageFrame.midY)
                    }
                    if composition == nil, initial == nil, let screenshot, let drawing {
                        let localFrame = imageFrame.offsetBy(dx: -layout.canvas.minX, dy: -layout.canvas.minY)
                        Group {
                            if markupActive {
                                InlineMarkupCanvas(session: markup, imageFrame: localFrame,
                                                   imageSize: CGSize(width: screenshot.width, height: screenshot.height))
                            } else if !marks.isEmpty {
                                Canvas { context, _ in
                                    context.withCGContext { drawing.draw(in: $0, imageFrame: localFrame) }
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        }
                        .frame(width: layout.canvas.width, height: layout.canvas.height)
                        .clipShape(.rect(cornerRadius: 16))
                        .position(x: layout.canvas.midX, y: layout.canvas.midY)
                    }
                    if initial == nil, let toast {
                        canvasFeedback(toast, in: layout.canvas)
                    }
                    if initial == nil, composition == nil {
                        let frame = layout.metadata
                        VStack(spacing: 10) {
                            ScreenshotSidebarTabs(selection: markupActive ? .markup : .details) { showTab($0, for: shot) }
                            if reviewingOriginal {
                                Button("Return to Layout Markup") {
                                    reviewingOriginal = false
                                    startMarkup(shot)
                                }
                                .buttonStyle(.glass)
                            }
                            Group {
                                if markupActive {
                                    InlineMarkupTools(session: markup)
                                } else {
                                    screenshotSidebar(shot)
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                            .frame(width: frame.width, height: frame.height, alignment: .top)
                            .position(x: frame.midX, y: frame.midY)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .top) {
                    detailToolbar(shot, compact: compact)
                }
                .sheet(item: $workflow) { action in
                    switch action {
                    case .extract:
                        ExtractReview(url: library.files.image(for: shot.id))
                    case .bug:
                        BugReview(library: library, shot: shot)
                    case .reminder:
                        ReminderReview(shot: shot) { toast = "Reminder added." }
                    }
                }
                .sheet(isPresented: $editingEmail) {
                    EmailReview(gmail: library.gmail, initialSubject: shot.title)
                }
                .sheet(isPresented: $editingEvent) {
                    EventReview(initialTitle: shot.title) {
                        toast = "Added to Calendar"
                    }
                }

            }
        }
        .onChange(of: library.isMarkingUp) { _, active in
            if !active { markup.end(); reviewingOriginal = false }
        }
        .onDisappear { markup.end() }
        .task(id: id) { restoreLayout() }
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
        .task(id: toast) {
            guard toast != nil else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            toast = nil
        }
        .task(id: id) {
            guard quickImage == nil else { return }
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            if image == nil && !imageUnavailable { showLoading = true }
        }
        .task(id: id) {
            let url = library.files.image(for: id)
            let load = Task.detached(priority: .userInitiated) { () -> (CGImage?, ShotFiles.ImageInfo?) in
                guard !Task.isCancelled else { return (nil, nil) }
                return (ShotFiles.thumbnail(of: url, maxSize: 5_120), ShotFiles.imageInfo(of: url))
            }
            if thumbnail != nil && !reduceMotion {
                try? await Task.sleep(for: .milliseconds(24))
                guard !Task.isCancelled else { load.cancel(); return }
                willOpen()
                withAnimation(.spring(response: 0.40, dampingFraction: 0.90)) { expanded = true }
                try? await Task.sleep(for: .milliseconds(145))
            }
            let (loaded, info) = await withTaskCancellationHandler {
                await load.value
            } onCancel: {
                load.cancel()
            }
            guard !Task.isCancelled else { return }
            image = loaded
            imageInfo = info
            imageUnavailable = loaded == nil && quickImage == nil
            showLoading = false
            expanded = true
        }
    }

    private func closeDetail() {
        markup.end()
        library.isMarkingUp = false
        library.presentationIDs = nil
        dismiss()
    }

    private func showTab(_ tab: ScreenshotSidebarTabs.Tab, for shot: Shot) {
        switch tab {
        case .details:
            reviewingOriginal = false
            library.presentationIDs = nil
            library.isMarkingUp = false
        case .markup:
            beginMarkup(shot)
        case .layout:
            reviewingOriginal = false
            library.isMarkingUp = false
            if layoutDraft == nil, !saveLayout(SavedLayout(screenshots: [shot.id])) { return }
            library.presentationIDs = layoutDraft?.screenshots
        }
    }

    private func beginMarkup(_ shot: Shot) {
        guard !library.isMarkingUp, layoutDraft != nil || image != nil || quickImage != nil else { return }
        startMarkup(shot)
    }

    private func reviewOriginal(_ shot: Shot) {
        guard image != nil || quickImage != nil else { return }
        reviewingOriginal = true
        startMarkup(shot)
    }

    private func startMarkup(_ shot: Shot) {
        library.presentationIDs = nil
        if let layoutDraft, !reviewingOriginal {
            markup.begin(marks: layoutDraft.marks ?? [], redact: library.privacyMode) { marks in
                guard var updated = self.layoutDraft else { return false }
                updated.marks = marks
                return saveLayout(updated)
            }
        } else {
            markup.begin(marks: shot.markup ?? [], redact: library.privacyMode) { [weak library] marks in
                library?.saveMarkup(marks, for: shot.id) == true
            }
        }
        library.isMarkingUp = true
    }

    private func restoreLayout() {
        do {
            layoutDraft = try library.savedLayout(for: id)
            if let ids = library.presentationIDs {
                var draft = layoutDraft ?? SavedLayout(screenshots: ids)
                if draft.screenshots != ids {
                    draft.screenshots = ids
                    draft.spans = draft.spans.filter { ids.contains($0.key) }
                }
                if ids.count > 1 && layoutDraft == nil { draft.appearance.arrangement = .grid }
                if !saveLayout(draft) { library.presentationIDs = nil }
            }
        } catch {
            library.presentationIDs = nil
            library.notice = "Peeklo couldn’t reopen the saved layout. \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func saveLayout(_ draft: SavedLayout) -> Bool {
        do {
            try library.layouts.save(draft, for: id)
            layoutDraft = draft
            return true
        } catch {
            library.notice = "The layout couldn’t be saved. \(error.localizedDescription)"
            return false
        }
    }

    private func detailToolbar(_ shot: Shot, compact: Bool) -> some View {
        ScreenshotDetailToolbar(title: shot.title, back: closeDetail) {
            actions(shot, compact: compact)
                .disabled(image == nil && quickImage == nil && !imageUnavailable)
        }
    }

    private func canvasFeedback(_ message: String, in frame: CGRect) -> some View {
        Label(message, systemImage: "checkmark")
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
            .padding(12)
            .frame(width: frame.width, height: frame.height, alignment: .bottomLeading)
            .position(x: frame.midX, y: frame.midY)
            .allowsHitTesting(false)
    }

    private func actions(_ shot: Shot, compact: Bool) -> some View {
        HStack(spacing: 8) {
            GlassControls {
                if !imageUnavailable {
                    GlassControl(title: "Text", symbol: "text.viewfinder", iconOnly: true) { workflow = .extract }
                    GlassControl(title: "More Screenshot Actions", symbol: "ellipsis", iconOnly: true) { showMore.toggle() }
                        .popover(isPresented: $showMore, arrowEdge: .bottom) { moreActions(shot) }
                }
                GlassControl(title: "Move to Trash", symbol: "trash", iconOnly: true) {
                    if library.trash(shot) { closeDetail() }
                }
            }
            if !reviewingOriginal && (!imageUnavailable || layoutDraft != nil) {
                ScreenshotExportControls(compact: compact, copied: copied, saving: savingImage,
                                         copy: { copy(shot) }, save: { save(shot) })
            }
        }
    }

    private func screenshotSidebar(_ shot: Shot) -> some View {
        ScrollView {
            ScreenshotFileInfo(shot: shot, info: imageInfo, folder: library.folderName(for: shot.category))
        }
        .scrollIndicators(.automatic)
        .defaultScrollAnchor(.top)
    }

    private func copy(_ shot: Shot) {
        if layoutDraft == nil && library.privacyMode && !library.hasRedactions(shot) {
            beginMarkup(shot)
            return
        }
        Task {
            do { try await library.copyExportedImage(id); copied = true }
            catch { library.notice = error.localizedDescription }
        }
    }

    private func save(_ shot: Shot) {
        if layoutDraft == nil && library.privacyMode && !library.hasRedactions(shot) {
            beginMarkup(shot)
            return
        }
        guard !savingImage else { return }
        savingImage = true
        Task {
            defer { savingImage = false }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            if layoutDraft != nil { panel.nameFieldStringValue = "Edited Screenshot.png" }
            else if library.hasRedactions(shot) { panel.nameFieldStringValue = "Redacted Screenshot.png" }
            else if shot.markup?.isEmpty == false { panel.nameFieldStringValue = "Edited Screenshot.png" }
            else { panel.nameFieldStringValue = "Screenshot.png" }
            guard await panel.begin() == .OK, let destination = panel.url else { return }
            do {
                try await library.saveExportedImage(shot.id, to: destination)
                toast = "Image saved."
            } catch { library.notice = error.localizedDescription }
        }
    }

    private func moreActions(_ shot: Shot) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            moreAction("Draft Bug Report…") { workflow = .bug }
            moreAction("Remind Me…") { workflow = .reminder }
            moreAction("Add to Calendar…") { editingEvent = true }
            if library.gmail.hasClient {
                moreAction("Draft in Gmail…") { editingEmail = true }
            }
        }
        .buttonStyle(.borderless)
        .padding(12)
        .frame(width: 178, alignment: .leading)
        .onDisappear {
            guard let action = pendingAction else { return }
            pendingAction = nil
            DispatchQueue.main.async(execute: action)
        }
    }

    private func moreAction(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            pendingAction = action
            showMore = false
        } label: {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
    }

}

private struct ScreenshotCanvasCard: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 16
            let radius: CGFloat = 0.8
            let dots = Path { path in
                for y in stride(from: spacing / 2, to: size.height, by: spacing) {
                    for x in stride(from: spacing / 2, to: size.width, by: spacing) {
                        path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
                    }
                }
            }
            context.fill(dots, with: .color(.primary.opacity(0.22)))
        }
        .modifier(ScreenshotDetailCard())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ScreenshotDetailToolbar<Actions: View>: View {
    let title: String
    var backDisabled = false
    let back: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        WindowToolbar(inset: WindowToolbarLayout.sideInset) {
            HStack(spacing: 8) {
                GlassControls {
                    GlassControl(title: "Back", symbol: "chevron.left", iconOnly: true, action: back)
                        .disabled(backDisabled)
                }
                Text(title)
                    .font(.system(size: WindowToolbarLayout.titleSize, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
        } actions: {
            actions()
        }
        .padding(.top, WindowToolbarLayout.topInset)
    }
}

struct ScreenshotSidebarTabs: NSViewRepresentable {
    enum Tab: String, CaseIterable {
        case details = "Details"
        case markup = "Markup"
        case layout = "Layout"
    }

    let selection: Tab
    let select: (Tab) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: Tab.allCases.map(\.rawValue), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changeSelection(_:)))
        control.segmentDistribution = .fillEqually
        control.setAccessibilityLabel("Screenshot Sidebar")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.tabs = self
        control.isEnabled = isEnabled
        control.selectedSegment = Tab.allCases.firstIndex(of: selection) ?? 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: nsView.intrinsicContentSize.height)
    }

    final class Coordinator: NSObject {
        var tabs: ScreenshotSidebarTabs

        init(_ tabs: ScreenshotSidebarTabs) { self.tabs = tabs }

        @objc func changeSelection(_ control: NSSegmentedControl) {
            let index = control.selectedSegment
            guard Tab.allCases.indices.contains(index) else { return }
            // Let the SwiftUI selection drive the control if the requested tab cannot open.
            control.selectedSegment = Tab.allCases.firstIndex(of: tabs.selection) ?? 0
            tabs.select(Tab.allCases[index])
        }
    }
}

struct ScreenshotExportControls: View {
    let compact: Bool
    var copied = false
    var saving = false
    let copy: () -> Void
    let save: () -> Void

    var body: some View {
        GlassControls {
            GlassControl(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "document.on.document",
                         iconOnly: compact, tooltip: "Copy PNG", action: copy)
            GlassControl(title: "Save…", symbol: "square.and.arrow.down", iconOnly: compact,
                         tooltip: "Save as PNG", action: save)
                .disabled(saving)
        }
    }
}

struct ScreenshotInspectorCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(ScreenshotDetailCard())
    }
}

private struct ScreenshotDetailCard: ViewModifier {
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        content
            .background(Color(nsColor: WindowSurfaces.inspector), in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1 / displayScale)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct ScreenshotFileInfo: View {
    let shot: Shot
    let info: ShotFiles.ImageInfo?
    let folder: String

    var body: some View {
        rows
            .modifier(ScreenshotDetailCard())
            .accessibilityLabel("Screenshot Information")
    }

    private var rows: some View {
        Grid(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline), horizontalSpacing: 12, verticalSpacing: 12) {
            row(dateLabel, shot.capturedAt.formatted(date: .abbreviated, time: .shortened))
            if let info {
                row("Dimensions", "\(info.width) × \(info.height) px")
                if let size = info.size { row("Size", ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)) }
            }
            row("Format", "PNG")
            row("Folder", folder)
            row("Tags", shot.tags.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") } ?? "—")
        }
        .font(.system(size: 14))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dateLabel: String {
        guard let imported = shot.wasImported else { return "Date" }
        return imported ? "Imported" : "Captured"
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
            Text(value)
                .fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct EmailReview: View {
    @ObservedObject var gmail: GmailConnection
    let initialSubject: String
    @Environment(\.dismiss) private var dismiss
    @State private var recipient = ""
    @State private var subject = ""
    @State private var message = ""
    @State private var error: String?
    @State private var showGmailSettings = false
    @State private var savedAccount: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let savedAccount {
                Label("Saved to Gmail Drafts", systemImage: "checkmark.circle.fill").font(.headline)
                Text(savedAccount).foregroundStyle(.secondary)
                HStack {
                    Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    if let url = GmailProtocol.draftsURL(email: savedAccount) {
                        Button("Open Gmail Drafts") { NSWorkspace.shared.open(url) }.buttonStyle(.glassProminent)
                    }
                }
            } else {
                Text("Email draft").font(.headline)
                if let email = gmail.accountEmail { Text(email).font(.caption).foregroundStyle(.secondary) }
                TextField("To (optional)", text: $recipient).textFieldStyle(.roundedBorder).disabled(gmail.saving)
                TextField("Subject", text: $subject).textFieldStyle(.roundedBorder).disabled(gmail.saving)
                TextEditor(text: $message).frame(minHeight: 132).padding(5)
                    .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
                    .accessibilityLabel("Email body").disabled(gmail.saving)
                if let error = error ?? gmail.issue { Text(error).font(.caption).foregroundStyle(.orange) }
                HStack {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(gmail.saving)
                    Spacer()
                    Button("Copy Body") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message, forType: .string)
                    }.disabled(message.isEmpty)
                    if gmail.accountEmail == nil {
                        if gmail.hasClient {
                            Button(gmail.signingIn ? "Signing in…" : "Sign in with Google") { gmail.connect() }
                                .buttonStyle(.glassProminent).disabled(gmail.signingIn)
                        } else {
                            Button("Gmail…") { showGmailSettings = true }.buttonStyle(.glassProminent)
                        }
                    } else {
                        Button(gmail.saving ? "Saving…" : "Save to Gmail Drafts", action: save)
                            .buttonStyle(.glassProminent).disabled(gmail.saving || (subject.isEmpty && message.isEmpty && recipient.isEmpty))
                    }
                }
            }
        }
        .buttonStyle(.glass)
        .padding(19).frame(width: 480)
        .onAppear { subject = initialSubject }
        .sheet(isPresented: $showGmailSettings) { GmailSettings(gmail: gmail) }
    }

    private func save() {
        guard let email = gmail.accountEmail else { return }
        error = nil
        Task {
            do {
                _ = try await gmail.saveDraft(recipient: recipient, subject: subject, body: message)
                savedAccount = email
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct EventReview: View {
    let initialTitle: String
    let added: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var location = ""
    @State private var start = Date.now
    @State private var end = Date.now.addingTimeInterval(3600)
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add to Calendar").font(.headline)
            TextField("Event title", text: $title).textFieldStyle(.roundedBorder)
            TextField("Location", text: $location).textFieldStyle(.roundedBorder)
            DatePicker("Starts", selection: $start)
            DatePicker("Ends", selection: $end, in: start...)
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Google Calendar…", action: openGoogleCalendar).disabled(!canSave)
                Button(saving ? "Adding…" : "Add to Apple Calendar", action: save).buttonStyle(.glassProminent).disabled(!canSave)
            }.buttonStyle(.glass)
        }
        .padding(19).frame(width: 425)
        .onAppear { title = initialTitle }
        .onChange(of: start) { _, newStart in
            if end <= newStart { end = newStart.addingTimeInterval(3600) }
        }
    }

    private var canSave: Bool {
        !saving && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && end > start
    }

    private func openGoogleCalendar() {
        guard let url = GoogleHandoff.calendar(title: title, location: location, start: start, end: end),
              NSWorkspace.shared.open(url) else {
            error = "Google Calendar couldn’t open the event in your browser."
            return
        }
        dismiss()
    }

    private func save() {
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                let store = EKEventStore()
                guard try await store.requestWriteOnlyAccessToEvents() else {
                    error = "Allow Peeklo to add events in Privacy & Security → Calendars."
                    return
                }
                guard let calendar = store.defaultCalendarForNewEvents else {
                    error = "Set a default calendar in Apple Calendar and try again."
                    return
                }
                let event = EKEvent(eventStore: store)
                event.calendar = calendar
                event.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                event.location = location
                event.startDate = start
                event.endDate = end
                try store.save(event, span: .thisEvent, commit: true)
                added()
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
