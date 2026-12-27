import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ScreenshotDetail: View {
    @ObservedObject var library: LibraryController
    let id: UUID
    let dismiss: () -> Void
    let destination: CGRect?
    var transitionImage: CGImage? = nil
    let willClose: (Bool) -> Void
    let quickImage: CGImage?
    let willOpen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: CGImage?
    @State private var imageInfo: ShotFiles.ImageInfo?
    @State private var opened = false
    @State private var settled = false
    @State private var leaving = false
    @State private var landing: CGRect?
    @State private var returnImage: CGImage?
    private var movingImage: CGImage? { returnImage ?? transitionImage }
    private var flightVisible: Bool {
        guard !reduceMotion, movingImage != nil else { return false }
        if leaving { return landing != nil }
        return destination != nil && (!settled || (image == nil && quickImage == nil && !imageUnavailable && layoutDraft == nil))
    }
    private var revealed: Bool { !leaving && (opened || reduceMotion) }
    @State private var imageUnavailable = false
    @State private var showLoading = false
    @State private var copied = false
    @State private var savingImage = false
    @State private var toast: String?
    @State private var showingExtraction = false
    @State private var markup = InlineMarkupSession()
    @State private var layoutDraft: SavedLayout?
    @State private var reviewingOriginal = false
    @State private var history = ScreenshotHistory()
    @State private var confirmReset = false

    private var cropping: Bool { library.preview?.cropping == true }

    var body: some View {
        GeometryReader { geometry in
            if let shot = library.shots.first(where: { $0.id == id }) {
                let markupActive = library.isMarkingUp && !cropping
                let composition = reviewingOriginal || cropping ? nil : layoutDraft
                let compact = geometry.size.width < 760
                let layout = ScreenshotDetailLayout(size: geometry.size, toolbarHeight: WindowToolbarLayout.bottom)
                let marks = shot.markup ?? []
                let screenshot = image ?? quickImage
                let source = screenshot.map { SourcePreview(image: $0, marks: marks, crop: cropping ? nil : shot.crop,
                                                           layout: layout, cropping: cropping) }
                let imageFrame = source?.frame ?? layout.imageArea
                ZStack {
                    Color.clear.allowsHitTesting(false).accessibilityHidden(true)
                    ScreenshotCanvasCard()
                            .frame(width: layout.canvas.width, height: layout.canvas.height)
                            .position(x: layout.canvas.midX, y: layout.canvas.midY)
                            .opacity(revealed ? 1 : 0)
                    if composition == nil, let source {
                        Image(decorative: source.image, scale: 1)
                            .resizable().interpolation(.high).scaledToFill()
                            .frame(width: imageFrame.width, height: imageFrame.height)
                            .clipped()
                            .opacity(revealed && !flightVisible ? 1 : 0)
                            .animation(nil, value: flightVisible)
                            .position(x: imageFrame.midX, y: imageFrame.midY)
                            .accessibilityLabel(shot.title)
                    } else if composition == nil && imageUnavailable {
                        ContentUnavailableView("Screenshot Unavailable", systemImage: "photo")
                            .frame(width: imageFrame.width, height: imageFrame.height)
                            .position(x: imageFrame.midX, y: imageFrame.midY)
                    } else if composition == nil && showLoading && !flightVisible {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel("Loading Screenshot")
                            .position(x: imageFrame.midX, y: imageFrame.midY)
                    }
                    if composition == nil, let source {
                        let localFrame = source.originalFrame.offsetBy(dx: -layout.canvas.minX, dy: -layout.canvas.minY)
                        Group {
                            if markupActive {
                                InlineMarkupCanvas(session: markup, imageFrame: localFrame,
                                                   imageSize: source.size,
                                                   visibleCrop: shot.crop == nil ? nil : imageFrame.offsetBy(
                                                       dx: -layout.canvas.minX, dy: -layout.canvas.minY))
                            } else if !marks.isEmpty {
                                Canvas { context, _ in
                                    context.withCGContext { source.drawing.draw(in: $0, imageFrame: localFrame) }
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        }
                        .frame(width: layout.canvas.width, height: layout.canvas.height)
                        .mask {
                            if shot.crop != nil && !cropping {
                                Rectangle()
                                    .frame(width: imageFrame.width, height: imageFrame.height)
                                    .position(x: imageFrame.midX - layout.canvas.minX, y: imageFrame.midY - layout.canvas.minY)
                            } else { Rectangle() }
                        }
                        .clipShape(.rect(cornerRadius: 16))
                        .opacity(revealed && !flightVisible ? 1 : 0)
                        .animation(nil, value: flightVisible)
                        .position(x: layout.canvas.midX, y: layout.canvas.midY)
                    }
                    inspector(for: shot, layout: layout)
                        .allowsHitTesting(revealed && !flightVisible)
                    if landing == nil {
                        if cropping, let source {
                            CanvasCrop(imageFrame: imageFrame.offsetBy(dx: -layout.canvas.minX, dy: -layout.canvas.minY),
                                       pixels: imageInfo.map { CGSize(width: $0.width, height: $0.height) } ?? source.size,
                                       crop: shot.crop, cancel: { library.preview?.cropping = false },
                                       apply: applyCrop)
                                .frame(width: layout.canvas.width, height: layout.canvas.height)
                                .position(x: layout.canvas.midX, y: layout.canvas.midY)
                        } else if let toast {
                            canvasFeedback(toast, in: layout.canvas)
                                .transition(.opacity.combined(with: .offset(y: 7)))
                        }
                    }
                }
                .overlay {
                    if !reduceMotion, let tile = landing ?? destination, let transitionImage = movingImage {
                        ScreenshotFlight(image: transitionImage, tile: tile, layout: layout,
                                         composed: composition != nil, expanded: revealed)
                            .opacity(flightVisible ? 1 : 0)
                            .animation(nil, value: flightVisible)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: toast)
                .task(id: library.preview?.closing) {
                    guard library.preview?.closing == true, library.preview?.id == id, !leaving else { return }
                    let viewport = CGRect(origin: .zero, size: geometry.size)
                    let visible = destination.flatMap { viewport.intersects($0) ? $0 : nil }
                    if !reduceMotion, visible != nil, transitionImage == nil {
                        // Back can arrive before the last slider or markup change has rendered.
                        returnImage = await library.galleryImage(for: id)
                        guard !Task.isCancelled, library.preview?.id == id else { return }
                        await Task.yield()
                    }
                    returnToGallery(target: movingImage == nil ? nil : visible)
                }
                .overlay(alignment: .top) {
                    detailToolbar(shot, compact: compact)
                        .opacity(revealed ? 1 : 0)
                        .offset(y: revealed ? 0 : -5)
                        .animation(reduceMotion ? nil : .easeOut(duration: revealed ? 0.14 : 0.10)
                            .delay(revealed ? 0.025 : 0), value: revealed)
                }
                .allowsHitTesting(library.preview?.closing != true)
                .sheet(isPresented: $showingExtraction) {
                    ExtractReview(url: library.files.image(for: shot.id))
                }
            }
        }
        .onChange(of: library.isMarkingUp) { _, active in
            if !active { markup.end(); reviewingOriginal = false }
        }
        .alert("Reset Markup?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) { resetEdits() }
        } message: {
            Text("This clears the crop and all marks on this screenshot, including redactions. Layout and background stay unchanged. You can undo until you close this screenshot.")
        }
        .onDisappear { markup.end() }
        .task(id: opened) {
            // Offscreen windows can suspend animation completion callbacks.
            guard opened, !settled else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            settled = true
        }
        .task(id: leaving) {
            // A hidden window can stop rendering before SwiftUI reports animation completion.
            guard leaving else { return }
            do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            finishReturnIfNeeded()
        }
        .task(id: id) {
            guard library.preview?.id == id else { return }
            restoreLayout()
            if library.isMarkingUp, let shot = library.shots.first(where: { $0.id == id }) {
                startMarkup(shot)
            }
        }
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
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, !leaving else { load.cancel(); return }
                willOpen()
                withAnimation(ScreenshotFlight.motion, completionCriteria: .logicallyComplete) {
                    opened = true
                } completion: {
                    settled = true
                }
            } else {
                settled = true
                opened = true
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
            if imageUnavailable && layoutDraft == nil { library.isMarkingUp = false }
            showLoading = false
        }
    }

    private func closeDetail() {
        if library.shots.contains(where: { $0.id == id }) {
            library.preview?.closing = true
        } else {
            finishClosing()
        }
    }

    private func returnToGallery(target: CGRect?) {
        guard !reduceMotion else { finishClosing(); return }
        willClose(target != nil)
        withAnimation(target == nil ? .easeOut(duration: 0.16) : ScreenshotFlight.motion, completionCriteria: .logicallyComplete) {
            landing = target
            leaving = true
        } completion: {
            finishReturnIfNeeded()
        }
    }

    private func finishReturnIfNeeded() {
        guard library.preview?.id == id, library.preview?.closing == true else { return }
        finishClosing()
    }

    private func finishClosing() {
        markup.end()
        library.isMarkingUp = false
        library.presentationIDs = nil
        dismiss()
    }

    private func inspector(for shot: Shot, layout: ScreenshotDetailLayout) -> some View {
        // An untouched screenshot has no saved composition until a layout control changes.
        let draft = Binding(get: { layoutDraft ?? SavedLayout(screenshots: [shot.id]) },
                            set: { _ = saveLayout($0) })
        return InlinePresentation(library: library, draft: draft, detailLayout: layout, revealed: revealed,
                                  previewThumbnail: destination == nil ? nil : movingImage, flightVisible: flightVisible,
                                  hasLayout: layoutDraft != nil, reviewingOriginal: reviewingOriginal,
                                  cropping: cropping, crop: image == nil || layoutDraft?.screenshots.contains(id) == false ? nil : { library.preview?.cropping = true },
                                  activateMarkup: { beginMarkup(shot) },
                                  returnToLayout: { reviewingOriginal = false; startMarkup(shot) },
                                  markup: markup, markupActions: editControls, extract: imageUnavailable ? nil : { showingExtraction = true },
                                  reviewSource: { reviewOriginal(shot) }) {
            ScreenshotFileInfo(shot: shot, info: imageInfo, folder: library.folderName(for: shot.category))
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
        let marks = reviewingOriginal || layoutDraft == nil ? shot.markup : layoutDraft?.marks
        markup.begin(marks: marks ?? [], redact: library.privacyMode) { marks in
            var updated = self.currentEdits
            if self.layoutDraft != nil && !self.reviewingOriginal { updated.overlay = marks }
            else { updated.source = marks }
            return self.commitEdits(updated)
        }
        library.isMarkingUp = true
    }

    private func restoreLayout() {
        do {
            layoutDraft = try library.savedLayout(for: id)
        } catch {
            library.presentationIDs = nil
            library.notice = "Peeklo couldn’t reopen the saved layout. \(error.localizedDescription)"
        }
    }

    private var editControls: InspectorActions {
        InspectorActions(undo: { applyHistory(redo: false) }, redo: { applyHistory(redo: true) },
                         canUndo: history.undoTarget != nil || !currentEdits.source.isEmpty || !currentEdits.overlay.isEmpty,
                         canRedo: history.redoTarget != nil, canReset: currentEdits != .init(),
                         reset: { confirmReset = true })
    }

    private var currentEdits: ScreenshotHistory.Change {
        let shot = library.shots.first { $0.id == id }
        return .init(source: shot?.markup ?? [], overlay: layoutDraft?.marks ?? [], crop: shot?.crop)
    }

    private func applyCrop(_ crop: CGRect?) {
        var updated = currentEdits
        updated.crop = crop
        if commitEdits(updated) { library.preview?.cropping = false }
    }

    private func resetEdits() {
        guard commitEdits(.init()) else { return }
        markup.synchronize([])
        toast = "Markup reset"
    }

    private func applyHistory(redo: Bool) {
        let before = currentEdits
        let target = redo ? history.redoTarget : history.undoTarget
        var updated = target ?? before
        if target == nil {
            // Saved marks can also be undone after reopening a screenshot.
            guard !redo else { return }
            if !updated.overlay.isEmpty && (!reviewingOriginal || updated.source.isEmpty) {
                updated.overlay.removeLast()
            } else if !updated.source.isEmpty {
                updated.source.removeLast()
            } else { return }
        }
        guard commitEdits(updated, record: false) else { return }
        if target == nil { history.removedSavedMark(before: before, after: updated) }
        else { history.didApply(redo: redo) }
        if library.isMarkingUp {
            markup.synchronize(layoutDraft != nil && !reviewingOriginal ? updated.overlay : updated.source)
        }
        toast = nil
    }

    private func commitEdits(_ updated: ScreenshotHistory.Change, record: Bool = true) -> Bool {
        let before = currentEdits
        let previous = layoutDraft
        if before.overlay != updated.overlay {
            guard var draft = layoutDraft else { return false }
            draft.marks = updated.overlay
            guard saveLayout(draft) else { return false }
        }
        if (before.source != updated.source || before.crop != updated.crop) &&
            !library.saveSourceEdits(updated.source, crop: updated.crop, for: id) {
            if before.overlay != updated.overlay { _ = saveLayout(previous) }
            return false
        }
        if record { history.record(from: before, to: updated) }
        return true
    }

    @discardableResult
    private func saveLayout(_ draft: SavedLayout?) -> Bool {
        do {
            try library.layouts.save(draft, for: id)
            if library.isMarkingUp && !reviewingOriginal && (layoutDraft == nil) != (draft == nil) {
                markup.synchronize(draft == nil ? currentEdits.source : draft?.marks ?? [])
            }
            layoutDraft = draft
            library.refreshThumbnail(id)
            if library.presentationIDs != nil { library.presentationIDs = draft?.screenshots }
            return true
        } catch {
            library.notice = "The layout couldn’t be saved. \(error.localizedDescription)"
            return false
        }
    }

    private func detailToolbar(_ shot: Shot, compact: Bool) -> some View {
        ScreenshotDetailToolbar(title: shot.title, back: closeDetail) {
            actions(shot, compact: compact)
                .disabled(cropping || (image == nil && quickImage == nil && !imageUnavailable))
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
        ScreenshotExportControls(compact: compact, copied: copied, saving: savingImage,
                                 showExport: !reviewingOriginal && (!imageUnavailable || layoutDraft != nil),
                                 copy: { copy(shot) }, save: { save(shot) },
                                 trash: { if library.trash(shot) { closeDetail() } })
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
            else if shot.crop != nil || shot.markup?.isEmpty == false { panel.nameFieldStringValue = "Edited Screenshot.png" }
            else { panel.nameFieldStringValue = "Screenshot.png" }
            guard await panel.begin() == .OK, let destination = panel.url else { return }
            do {
                try await library.saveExportedImage(shot.id, to: destination)
                toast = "Image saved."
            } catch { library.notice = error.localizedDescription }
        }
    }
}

// Keep markup in original image coordinates even when only a crop is visible.
private struct SourcePreview {
    let image: CGImage
    let size: CGSize
    let frame: CGRect
    let originalFrame: CGRect
    let drawing: MarkupRender.Drawing

    init(image: CGImage, marks: [ImageMark], crop: CGRect?, layout: ScreenshotDetailLayout,
         cropping: Bool) {
        let size = CGSize(width: image.width, height: image.height)
        self.size = size
        drawing = MarkupRender.Drawing(marks, size: size)
        if let crop {
            let region = ScreenshotCrop.pixels(crop, size: size)
            if let clipped = image.cropping(to: region) {
                self.image = clipped
                frame = layout.fit(region.size)
                let scale = frame.width / region.width
                originalFrame = CGRect(x: frame.minX - region.minX * scale, y: frame.minY - region.minY * scale,
                                       width: size.width * scale, height: size.height * scale)
                return
            }
        }
        self.image = image
        if cropping {
            let area = layout.canvas.insetBy(dx: 18, dy: 52)
            let scale = min(area.width / size.width, area.height / size.height)
            frame = CGRect(x: area.midX - size.width * scale / 2, y: area.midY - size.height * scale / 2,
                           width: size.width * scale, height: size.height * scale)
        } else {
            frame = layout.fit(size, markupBounds: drawing.bounds)
        }
        originalFrame = frame
    }
}

// The same flattened image travels both ways. The live editor keeps its final geometry.
private struct ScreenshotFlight: View {
    static let motion = Animation.spring(duration: 0.22, bounce: 0.12)
    let image: CGImage
    let tile: CGRect
    let layout: ScreenshotDetailLayout
    let composed: Bool
    let expanded: Bool

    var body: some View {
        let area = composed ? layout.canvas.insetBy(dx: 20, dy: 20) : layout.imageArea
        let scale = min(area.width / CGFloat(image.width), area.height / CGFloat(image.height))
        let frame = expanded ? CGRect(x: area.midX - CGFloat(image.width) * scale / 2,
                                      y: area.midY - CGFloat(image.height) * scale / 2,
                                      width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale) : tile
        // Interpolate the bitmap and its clipping window separately, keeping the aspect ratio fixed.
        let zoom = expanded ? scale : max(tile.width / CGFloat(image.width), tile.height / CGFloat(image.height))
        Image(decorative: image, scale: 1)
            .resizable().interpolation(.high)
            .frame(width: CGFloat(image.width) * zoom, height: CGFloat(image.height) * zoom)
            .frame(width: frame.width, height: frame.height)
            .clipShape(.rect(cornerRadius: expanded ? 0 : 22))
            .position(x: frame.midX, y: frame.midY)
            .animation(Self.motion, value: expanded)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct EditorSurface: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = scheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
        RoundedRectangle(cornerRadius: 16)
            .fill(tint)
            .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ScreenshotCanvasCard: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        EditorSurface()
            .overlay {
                Canvas { context, size in
                    let spacing: CGFloat = 16
                    let radius: CGFloat = 0.85
                    var dots = Path()
                    for y in stride(from: spacing / 2, to: size.height, by: spacing) {
                        for x in stride(from: spacing / 2, to: size.width, by: spacing) {
                            dots.addEllipse(in: CGRect(x: x - radius, y: y - radius,
                                                       width: 2 * radius, height: 2 * radius))
                        }
                    }
                    context.fill(dots, with: .color(.primary.opacity(scheme == .dark ? 0.18 : 0.14)))
                }
                .clipShape(.rect(cornerRadius: 16))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct ScreenshotDetailToolbar<Actions: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        WindowToolbar(inset: WindowToolbarLayout.sideInset) {
            HStack(spacing: 8) {
                ToolbarBackButton(title: "Back to Gallery", action: back)
                Text(title)
                    .peekloTitle()
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
        } actions: {
            actions()
        }
        .padding(.top, WindowToolbarLayout.topInset)
    }
}

struct ScreenshotExportControls: View {
    let compact: Bool
    var copied = false
    var saving = false
    let showExport: Bool
    let copy: () -> Void
    let save: () -> Void
    let trash: () -> Void

    var body: some View {
        GlassControls(iconEdges: showExport ? (compact ? .horizontal : .trailing) : []) {
            if showExport {
                GlassControl(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "document.on.document",
                             iconOnly: compact, tooltip: "Copy PNG", action: copy)
                GlassControl(title: "Save…", symbol: "square.and.arrow.down", iconOnly: compact,
                             tooltip: "Save as PNG", action: save)
                    .disabled(saving)
            }
            GlassControl(title: "Move to Trash", symbol: "trash", iconOnly: true, role: .destructive, action: trash)
        }
    }
}

struct InspectorActions {
    var undo: (() -> Void)? = nil
    var redo: (() -> Void)? = nil
    var canUndo = false
    var canRedo = false
    let canReset: Bool
    let reset: () -> Void
}

struct ScreenshotInspectorCard<Content: View>: View {
    let title: String
    var actions: InspectorActions? = nil
    @ViewBuilder let content: () -> Content

    private func icon(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                Text(title).peekloHeadline().accessibilityAddTraits(.isHeader)
                Spacer(minLength: 2)
                if let actions {
                    if let undo = actions.undo, let redo = actions.redo {
                        icon("Undo", "arrow.uturn.backward", undo)
                            .keyboardShortcut("z", modifiers: .command).disabled(!actions.canUndo)
                        icon("Redo", "arrow.uturn.forward", redo)
                            .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!actions.canRedo)
                    }
                    icon("Reset \(title)", "arrow.counterclockwise", actions.reset)
                        .disabled(!actions.canReset)
                }
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { EditorSurface() }
    }
}

private struct ScreenshotFileInfo: View {
    let shot: Shot
    let info: ShotFiles.ImageInfo?
    let folder: String

    var body: some View {
        VStack(spacing: 10) {
            ScreenshotInspectorCard(title: "Details") {
                if let info {
                    row("Dimensions", "\(info.width) × \(info.height) px")
                    if let size = info.size {
                        row("Size", ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    }
                }
                row("Format", "PNG")
                if let colors = shot.colors, !colors.isEmpty {
                    HStack {
                        Text("Colors").foregroundStyle(.secondary)
                        Spacer()
                        ForEach(colors.prefix(5), id: \.self) { color in
                            Circle().fill(color.swatch)
                                .overlay(Circle().strokeBorder(.primary.opacity(0.2)))
                                .frame(width: 14, height: 14)
                                .help(color.rawValue.capitalized)
                                .accessibilityLabel(color.rawValue.capitalized)
                        }
                    }
                }
                Divider()
                if let context = shot.captureContext {
                    row("Method", context.method)
                    if let app = context.activeApp { row("Active App", app) }
                    if let display = context.display { row("Display", display) }
                }
                row(dateLabel, shot.capturedAt.formatted(date: .abbreviated, time: .shortened))
            }
            ScreenshotInspectorCard(title: "Library") {
                row("Folder", folder)
                if let tags = shot.tags, !tags.isEmpty {
                    row("Tags", tags.joined(separator: ", "))
                }
            }
        }
        .textSelection(.enabled)
    }

    private var dateLabel: String {
        guard let imported = shot.wasImported else { return "Date" }
        return imported ? "Imported" : "Captured"
    }

    private func row(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(value).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label).foregroundStyle(.secondary)
                Text(value).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
