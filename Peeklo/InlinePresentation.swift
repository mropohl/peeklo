import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum BuiltInLayoutWallpaper: String, CaseIterable, Identifiable {
    case apricot = "Apricot"
    case prism = "Prism"
    case veil = "Veil"
    case ember = "Ember"
    var id: Self { self }
    var url: URL? { Bundle.main.url(forResource: rawValue, withExtension: "jpg", subdirectory: "Wallpapers") }
    var preview: CGImage? { Self.previews[self] }

    private static let previews: [Self: CGImage] = Dictionary(uniqueKeysWithValues: allCases.compactMap { preset in
        guard let url = preset.url, let image = ShotFiles.thumbnail(of: url, maxSize: 160) else { return nil }
        return (preset, image)
    })
}

struct InlinePresentation<Details: View>: View {
    @ObservedObject var library: LibraryController
    @Binding var draft: SavedLayout
    let detailLayout: ScreenshotDetailLayout
    var revealed = true
    var previewThumbnail: CGImage? = nil
    var flightVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let hasLayout: Bool
    let reviewingOriginal: Bool
    let cropping: Bool
    let crop: (() -> Void)?
    let activateMarkup: () -> Void
    let returnToLayout: () -> Void
    let markup: InlineMarkupSession
    let markupActions: InspectorActions
    let extract: (() -> Void)?
    let reviewSource: () -> Void
    @ViewBuilder let details: () -> Details

    @State private var presetsAvailable = false
    @State private var presets: [LayoutPreset] = []
    @State private var showSavePreset = false
    @State private var presetName = ""
    @State private var deletingPreset: LayoutPreset?
    @State private var loadedImages: [UUID: PresentationImage] = [:]
    @State private var selected: UUID?
    @State private var wallpaper: CGImage?
    @State private var loadedWallpaper: LayoutAppearance.Wallpaper?
    @State private var failedWallpaper: LayoutAppearance.Wallpaper?
    @State private var pendingImport: URL?
    @State private var importingWallpaper = false
    @State private var failedIDs: Set<UUID> = []
    @State private var loadError: String?
    @State private var issue: String?
    @State private var status: String?

    private var ids: [UUID] { draft.screenshots }
    private var ordered: [PresentationImage] { ids.compactMap { loadedImages[$0] } }
    private var ready: Bool { !ids.isEmpty && ordered.count == ids.count }
    private var sources: [PresentationSource] {
        let included = Set(ids)
        return library.shots.compactMap { shot in
            guard included.contains(shot.id) else { return nil }
            return PresentationSource(id: shot.id, url: library.files.image(for: shot.id),
                                      marks: shot.markup ?? [], crop: shot.crop)
        }
    }
    private var arrangement: PresentationLayout.Arrangement { draft.appearance.arrangement }
    private var canvasLayout: PresentationLayout { draft.geometry(for: ordered.map(\.size)) }
    private var style: PresentationStyle {
        PresentationStyle(appearance: draft.appearance,
                          wallpaper: loadedWallpaper == draft.appearance.wallpaper ? wallpaper : nil)
    }

    var body: some View {
        let canvas = detailLayout.canvas
        let sidebar = detailLayout.sidebar
        ZStack {
            if hasLayout && !reviewingOriginal && !cropping {
                preview
                    .padding(20)
                    .frame(width: canvas.width, height: canvas.height)
                    .opacity(revealed && !flightVisible ? 1 : 0)
                    .animation(nil, value: flightVisible)
                    .position(x: canvas.midX, y: canvas.midY)
            }
            inspector
                .disabled(cropping)
                .frame(width: sidebar.width, height: sidebar.height)
                .position(x: sidebar.midX, y: sidebar.midY)
                .opacity(revealed ? 1 : 0)
                .offset(x: revealed ? 0 : 12)
                .animation(reduceMotion ? nil : .easeOut(duration: revealed ? 0.16 : 0.11)
                    .delay(revealed ? 0.045 : 0), value: revealed)
        }
        .onChange(of: ids) { _, updated in
            if let selected, !updated.contains(selected) { self.selected = nil }
        }
        .task { loadPresets() }
        .task(id: hasLayout ? sources : nil) {
            if hasLayout { await loadScreenshots() }
            else { loadedImages = [:]; selected = nil }
        }
        .task(id: draft.appearance.wallpaper) { await loadWallpaper() }
        .task(id: pendingImport) { await importWallpaper() }
        .task(id: status) {
            guard status != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            status = nil
        }
        .fileImporter(isPresented: $importingWallpaper, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): pendingImport = url
            case .failure(let error): issue = error.localizedDescription
            }
        }
        .alert("Save Layout Preset", isPresented: $showSavePreset) {
            TextField("Preset Name", text: $presetName)
            Button("Cancel", role: .cancel) {}
            Button("Save", action: savePreset).disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Delete Layout Preset?", isPresented: Binding(get: { deletingPreset != nil },
                            set: { if !$0 { deletingPreset = nil } }), presenting: deletingPreset) { preset in
            Button("Delete “\(preset.name)”", role: .destructive) { updatePresets(presets.filter { $0.id != preset.id }) }
        }
    }

    private enum SectionID: Int, CaseIterable {
        case markup = 1, layout, details
    }

    private var inspector: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    InlineMarkupTools(session: markup, drawing: library.isMarkingUp, activate: activateMarkup, crop: crop, actions: markupActions)
                        .id(SectionID.markup)
                    if reviewingOriginal {
                        Button("Back to Layout", systemImage: "chevron.left", action: returnToLayout)
                            .buttonStyle(.glass)
                    } else if hasLayout && library.privacyMode {
                        Button("Review Original Redactions", action: reviewSource).buttonStyle(.glass)
                    }
                    settings.disabled(reviewingOriginal)
                    ScreenshotInspectorCard(title: "OCR") {
                        Button { extract?() } label: {
                            Label("Extract Text", systemImage: "text.viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .disabled(extract == nil)
                        .help("Extract text, tables or receipts on this Mac")
                        Text("Reads the original screenshot, including redacted text.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    details().id(SectionID.details)
                }
                .padding(.vertical, 2)
            }
            .modifier(InspectorScrollFade())
            .accessibilityLabel("Screenshot inspector")
            .onAppear {
                if library.presentationIDs != nil { proxy.scrollTo(SectionID.layout, anchor: .top) }
            }
            .background {
                ForEach(SectionID.allCases, id: \.self) { section in
                    Button("") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                            proxy.scrollTo(section, anchor: .top)
                        }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(section.rawValue))), modifiers: .command)
                }
                .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private func resetActions(background: Bool) -> InspectorActions {
        var reset = draft.appearance
        if background { reset.resetBackground() } else { reset.resetLayout() }
        return InspectorActions(canReset: reset != draft.appearance || (background && pendingImport != nil)) {
            if background { pendingImport = nil }
            draft.appearance = reset
            status = nil
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            if ids.count > 1 {
                ScreenshotInspectorCard(title: "Screenshots") {
                    Toggle("Move & Resize", isOn: Binding(
                        get: { !library.isMarkingUp },
                        set: { enabled in
                            if enabled {
                                library.isMarkingUp = false
                                library.presentationIDs = ids
                            } else { activateMarkup() }
                        }
                    ))
                    .toggleStyle(.switch).controlSize(.small)
                    Picker("Arrange", selection: $draft.appearance.arrangement) {
                        ForEach(PresentationLayout.Arrangement.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    if !library.isMarkingUp, let selected {
                        Divider()
                        selectedScreenshotControls(selected)
                    }
                }
            }
            ScreenshotInspectorCard(title: "Layout", actions: resetActions(background: false)) {
                presetMenu.disabled(!presetsAvailable)
                slider("Padding", value: $draft.appearance.padding, limit: 120, suffix: " px")
                slider("Corners", value: $draft.appearance.corners, limit: 48, suffix: " px")
                slider("Shadow", value: $draft.appearance.shadowStrength, limit: 100, suffix: "%")
            }
            .id(SectionID.layout)
            ScreenshotInspectorCard(title: "Background", actions: resetActions(background: true)) { backgroundControls }
            if let issue {
                Text(issue).foregroundStyle(.red).font(.callout)
            } else if let status {
                Label(status, systemImage: "checkmark").foregroundStyle(.secondary).font(.callout)
            }
        }
    }

    private var presetMenu: some View {
        Menu {
            ForEach(presets) { preset in
                Button(preset.name) {
                    pendingImport = nil
                    var updated = draft
                    updated.appearance = preset.appearance
                    updated.spans = Dictionary(uniqueKeysWithValues: zip(ids, preset.tileSpans ?? []).filter { $0.1 != 2 })
                    draft = updated
                    status = nil
                }
            }
            if !presets.isEmpty { Divider() }
            Button("Save Current Layout…") {
                presetName = ""
                showSavePreset = true
            }
            .disabled(pendingImport != nil)
            if !presets.isEmpty {
                Menu("Delete Preset") {
                    ForEach(presets) { preset in
                        Button(preset.name) { deletingPreset = preset }
                    }
                }
            }
        } label: {
            EditorSelectorLabel(title: "Presets") {
                Image(systemName: "rectangle.on.rectangle").font(.system(size: 14, weight: .medium))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Choose or manage layout presets")
    }

    private func selectedScreenshotControls(_ id: UUID) -> some View {
        let limit = PresentationLayout.maximumSpan(for: arrangement, count: ids.count)
        let span = min(draft.spans[id] ?? 2, limit)
        return HStack(spacing: 6) {
            Text("Tile size").font(.callout)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Button("Smaller", systemImage: "minus") { resizeScreenshot(id, to: span - 1) }
                    .help("Make selected tile smaller").disabled(span <= 1)
                Button("Larger", systemImage: "plus") { resizeScreenshot(id, to: span + 1) }
                    .help("Make selected tile larger").disabled(span >= limit)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.small)
            Button("Remove from layout", systemImage: "minus.circle") { removeScreenshot(id) }
                .labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.small).help("Remove from layout")
        }
    }

    private func slider(_ title: String, value: Binding<Double>, limit: Double, suffix: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue))\(suffix)").monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.callout)
            LayoutSlider(title: title, value: value, limit: limit, suffix: suffix)
        }
    }

    private var backgroundColor: Binding<EditColor> {
        Binding(get: { draft.appearance.color }, set: { value in
            pendingImport = nil
            var appearance = draft.appearance
            appearance.color = value
            appearance.wallpaper = nil
            draft.appearance = appearance
        })
    }

    private var backgroundControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            EditorColorPicker(title: "Background Color", selection: backgroundColor, supportsOpacity: true)
            if draft.appearance.wallpaper != nil {
                Button("Use Color") { backgroundColor.wrappedValue = draft.appearance.color }
                    .buttonStyle(.glass).controlSize(.small)
            }
            HStack(spacing: 5) {
                ForEach(BuiltInLayoutWallpaper.allCases) { option in
                    if let image = option.preview {
                        let active = draft.appearance.wallpaper == .bundled(option.rawValue)
                        Button {
                            pendingImport = nil
                            draft.appearance.wallpaper = .bundled(option.rawValue)
                        } label: {
                            Color.clear.frame(height: 42)
                                .overlay {
                                    GeometryReader { geometry in
                                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                                            .frame(width: geometry.size.width, height: geometry.size.height)
                                    }
                                }
                                .clipShape(.rect(cornerRadius: 9))
                                .padding(2)
                                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 11))
                                .overlay {
                                    if active {
                                        RoundedRectangle(cornerRadius: 11).strokeBorder(PeekloPalette.accent, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.rawValue)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .help(option.rawValue)
                    }
                }
            }
            Button { importingWallpaper = true } label: {
                Label("Choose Image…", systemImage: "photo").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    private var preview: some View {
        ZStack {
            if let previewThumbnail, !ready && failedIDs != Set(ids) {
                Image(decorative: previewThumbnail, scale: 1).resizable().scaledToFit()
            } else if ready && failedIDs != Set(ids) {
                LayoutCanvas(items: ordered, layout: canvasLayout, style: style, marks: draft.marks ?? [],
                             markupSession: library.isMarkingUp && ready ? markup : nil, arrangement: arrangement,
                             spans: draft.spans, selected: $selected, canEdit: !library.isMarkingUp && ready,
                             title: { id in library.shots.first { $0.id == id }?.title ?? "Screenshot" },
                             move: moveScreenshot, resize: resizeScreenshot, remove: removeScreenshot)
            } else if failedIDs == Set(ids) {
                Text(loadError ?? "Couldn’t open the selected screenshots.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if (!ready && failedIDs != Set(ids)) || pendingImport != nil ||
                (loadedWallpaper != draft.appearance.wallpaper && failedWallpaper != draft.appearance.wallpaper) {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: ordered.isEmpty ? .center : .bottomTrailing)
                    .accessibilityLabel("Preparing Layout")
            }
        }
    }

    private func loadPresets() {
        do {
            presets = try library.layouts.presets()
            presetsAvailable = true
        } catch {
            issue = "Presets couldn’t be opened. \(error.localizedDescription)"
        }
    }

    private func savePreset() {
        let name = presetName.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, name.count <= 48 else {
            issue = "Use a preset name between 1 and 48 characters."
            return
        }
        guard !presets.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            issue = "A preset named “\(name)” already exists."
            return
        }
        let tileSpans = ids.map { draft.spans[$0] ?? 2 }
        if updatePresets(presets + [LayoutPreset(name: name, appearance: draft.appearance, tileSpans: tileSpans)]) {
            status = "Preset saved"
        }
    }

    @discardableResult
    private func updatePresets(_ replacement: [LayoutPreset]) -> Bool {
        do {
            try library.layouts.savePresets(replacement)
            presets = replacement
            issue = nil
            return true
        } catch {
            issue = "Presets couldn’t be saved. \(error.localizedDescription)"
            return false
        }
    }

    private func removeScreenshot(_ id: UUID) {
        guard ids.count > 1, ids.contains(id) else { return }
        var updated = draft
        updated.screenshots.removeAll { $0 == id }
        updated.spans[id] = nil
        draft = updated
        if selected == id { selected = nil }
        if ids.count == 1 { activateMarkup() }
        status = nil
    }

    private func moveScreenshot(_ id: UUID, to index: Int) {
        guard let origin = draft.screenshots.firstIndex(of: id), draft.screenshots.indices.contains(index), origin != index else { return }
        var ids = draft.screenshots
        ids.remove(at: origin)
        ids.insert(id, at: index)
        draft.screenshots = ids
    }

    private func resizeScreenshot(_ id: UUID, to span: Int) {
        guard (draft.spans[id] ?? 2) != span else { return }
        draft.spans[id] = span == 2 ? nil : span
    }

    private func loadScreenshots() async {
        failedIDs = []
        do {
            let loaded = try await library.loadPresentation(ids)
            try Task.checkCancellation()
            loadedImages = Dictionary(uniqueKeysWithValues: loaded.map { ($0.source.id, $0) })
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error.localizedDescription
            failedIDs = Set(ids)
        }
    }

    private func loadWallpaper() async {
        let desired = draft.appearance.wallpaper
        guard desired != loadedWallpaper else { return }
        failedWallpaper = nil
        guard let desired else {
            wallpaper = nil
            loadedWallpaper = nil
            return
        }
        let url = desired.url(in: library.layouts)
        let image = await Task.detached(priority: .userInitiated) { url.flatMap { ShotFiles.thumbnail(of: $0, maxSize: 2_880) } }.value
        guard !Task.isCancelled, draft.appearance.wallpaper == desired else { return }
        guard let image else {
            failedWallpaper = desired
            issue = "Peeklo couldn’t open the saved background image."
            return
        }
        wallpaper = image
        loadedWallpaper = desired
        issue = nil
    }

    private func importWallpaper() async {
        guard let url = pendingImport else { return }
        do {
            let snapshot = try await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let image = ShotFiles.thumbnail(of: url, maxSize: 2_880) else { throw PeekloError.unsupportedImage }
                return (image, try MarkupRender.encodePNG(image))
            }.value
            guard !Task.isCancelled, pendingImport == url else { return }
            let reference = LayoutAppearance.Wallpaper.imported(try library.layouts.importWallpaper(snapshot.1))
            wallpaper = snapshot.0
            loadedWallpaper = reference
            draft.appearance.wallpaper = reference
            issue = nil
        } catch {
            guard !Task.isCancelled, pendingImport == url else { return }
            issue = "Peeklo couldn’t import that background. \(error.localizedDescription)"
        }
        pendingImport = nil
    }

}
private struct LayoutSlider: NSViewRepresentable {
    let title: String
    @Binding var value: Double
    let limit: Double
    let suffix: String
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: value, minValue: 0, maxValue: limit,
                              target: context.coordinator, action: #selector(Coordinator.changeValue(_:)))
        slider.trackFillColor = NSColor(PeekloPalette.accent)
        slider.numberOfTickMarks = 0
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.input = self
        slider.isEnabled = isEnabled
        if slider.doubleValue != value { slider.doubleValue = value }
        slider.setAccessibilityValueDescription("\(Int(value))\(suffix)")
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSlider, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: nsView.intrinsicContentSize.height)
    }

    final class Coordinator: NSObject {
        var input: LayoutSlider

        init(_ input: LayoutSlider) { self.input = input }

        @objc func changeValue(_ slider: NSSlider) {
            let snapped = slider.doubleValue.rounded()
            slider.doubleValue = snapped
            if input.value != snapped { input.value = snapped }
        }
    }
}

private struct InspectorScrollFade: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition()
    @State private var metrics = Metrics()
    @State private var dragStart: CGFloat?
    @State private var hovering = false
    @State private var scrolling = false

    private struct Metrics: Equatable {
        var offset: CGFloat = 0
        var visible: CGFloat = 0
        var total: CGFloat = 0
        var limit: CGFloat { max(0, total - visible) }
        var length: CGFloat { min(visible, max(28, visible * visible / max(1, total))) }
        var travel: CGFloat { max(0, visible - length) }
        var thumb: CGFloat { min(1, max(0, offset / max(1, limit))) * travel }
    }

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Metrics.self) { geometry in
                Metrics(offset: geometry.visibleRect.minY, visible: geometry.containerSize.height,
                        total: geometry.contentSize.height)
            } action: { _, updated in metrics = updated }
            .onScrollPhaseChange { _, phase in scrolling = phase != .idle }
            .overlay(alignment: .top) { frost(top: true, distance: metrics.offset) }
            .overlay(alignment: .bottom) { frost(top: false, distance: metrics.limit - metrics.offset) }
            // Use the existing window gutter so the indicator never crosses a blurred edge.
            .padding(.trailing, 12)
            .overlay(alignment: .trailing) {
                if metrics.limit > 1 {
                    Capsule()
                        .fill(.primary.opacity(dragStart == nil ? 0.36 : 0.65))
                        .frame(width: 2.5, height: metrics.length)
                        .frame(width: 12)
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                let start = dragStart ?? metrics.thumb
                                dragStart = start
                                let progress = min(1, max(0, (start + value.translation.height) / max(1, metrics.travel)))
                                position.scrollTo(y: progress * metrics.limit)
                            }
                            .onEnded { _ in dragStart = nil })
                        .opacity(hovering || scrolling || dragStart != nil ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering || scrolling)
                        .offset(y: metrics.thumb)
                        .frame(height: metrics.visible, alignment: .top)
                        .contentShape(.rect)
                        .onHover { hovering = $0 }
                        .accessibilityHidden(true)
                }
            }
            .padding(.trailing, -12)
    }

    private func frost(top: Bool, distance: CGFloat) -> some View {
        Rectangle().fill(.ultraThinMaterial)
            .frame(height: 26)
            .mask(LinearGradient(colors: [.black, .clear], startPoint: top ? .top : .bottom,
                                 endPoint: top ? .bottom : .top))
            .opacity(opaque ? 0 : min(1, max(0, distance / 22)))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
