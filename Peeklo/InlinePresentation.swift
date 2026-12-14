import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum BuiltInLayoutWallpaper: String, CaseIterable, Identifiable {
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
    let tab: ScreenshotSidebarTabs.Tab
    let markup: InlineMarkupSession
    let selectTab: (ScreenshotSidebarTabs.Tab) -> Void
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
    @State private var pickingScreenshots = false
    @State private var failedIDs: Set<UUID> = []
    @State private var loadError: String?
    @State private var issue: String?
    @State private var status: String?

    private var ids: [UUID] { draft.screenshots }
    private var ordered: [PresentationImage] { ids.compactMap { loadedImages[$0] } }
    private var ready: Bool { !ids.isEmpty && ordered.count == ids.count }
    private var sourceMarks: [UUID: [ImageMark]] {
        let included = Set(ids)
        return Dictionary(uniqueKeysWithValues: library.shots.compactMap { shot in
            included.contains(shot.id) ? (shot.id, shot.markup ?? []) : nil
        })
    }
    private var arrangement: PresentationLayout.Arrangement { draft.appearance.arrangement }
    private var canvasLayout: PresentationLayout { draft.geometry(for: ordered.map(\.size)) }
    private var style: PresentationStyle {
        PresentationStyle(appearance: draft.appearance,
                          wallpaper: loadedWallpaper == draft.appearance.wallpaper ? wallpaper : nil)
    }

    var body: some View {
        let canvas = detailLayout.canvas
        let sidebar = detailLayout.metadata
        ZStack {
            preview
                .padding(20)
                .frame(width: canvas.width, height: canvas.height)
                .position(x: canvas.midX, y: canvas.midY)
            VStack(spacing: 10) {
                ScreenshotSidebarTabs(selection: tab, select: selectTab)
                switch tab {
                case .details: details()
                case .markup:
                    InlineMarkupTools(session: markup, reviewSource: library.privacyMode ? reviewSource : nil)
                case .layout: settings
                }
            }
            .frame(width: sidebar.width, height: sidebar.height, alignment: .top)
            .position(x: sidebar.midX, y: sidebar.midY)
        }
        .task { loadPresets() }
        .task(id: sourceMarks) { await loadScreenshots() }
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

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ScreenshotInspectorCard(title: "Arrangement") {
                    if ids.count > 1 {
                        Picker("Arrangement", selection: $draft.appearance.arrangement) {
                            ForEach(PresentationLayout.Arrangement.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    Button(pickingScreenshots ? "Done Adding" : "Add Screenshots",
                           systemImage: pickingScreenshots ? "checkmark" : "plus") {
                        pickingScreenshots.toggle()
                    }
                    .buttonStyle(.glass)
                    if pickingScreenshots {
                        PresentationScreenshotPicker(library: library, ids: ids, toggle: toggleScreenshot)
                    }
                    if let selected, ids.count > 1 {
                        selectedScreenshotControls(selected)
                    }
                    presetMenu
                        .disabled(!presetsAvailable)
                }
                ScreenshotInspectorCard(title: "Appearance") {
                    slider("Padding", value: $draft.appearance.padding, limit: 120)
                    slider("Corner Radius", value: $draft.appearance.corners, limit: 48)
                    slider("Shadow Strength", value: $draft.appearance.shadowStrength, limit: 100, suffix: "%")
                }
                ScreenshotInspectorCard(title: "Background") { backgroundControls }
                if let issue {
                    Text(issue).foregroundStyle(.red).font(.callout)
                } else if let status {
                    Label(status, systemImage: "checkmark").foregroundStyle(.secondary).font(.callout)
                }
            }
        }
        .scrollIndicators(.automatic)
        .defaultScrollAnchor(.top)
    }

    private var presetMenu: some View {
        Menu("Presets", systemImage: "rectangle.on.rectangle") {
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
        }
    }

    private func selectedScreenshotControls(_ id: UUID) -> some View {
        let limit = PresentationLayout.maximumSpan(for: arrangement, count: ids.count)
        let span = min(draft.spans[id] ?? 2, limit)
        return HStack(spacing: 5) {
            GlassControls {
                GlassControl(title: "Make Smaller", symbol: "minus", iconOnly: true) { resizeScreenshot(id, to: span - 1) }
                    .disabled(span <= 1)
                GlassControl(title: "Make Larger", symbol: "plus", iconOnly: true) { resizeScreenshot(id, to: span + 1) }
                    .disabled(span >= limit)
            }
            GlassControls {
                GlassControl(title: "Remove Screenshot", symbol: "xmark", iconOnly: true) { toggleScreenshot(id) }
            }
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

    private var backgroundColor: Binding<Color> {
        Binding(get: { Color(nsColor: color(draft.appearance.color)) }, set: { value in
            guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
            pendingImport = nil
            var appearance = draft.appearance
            appearance.color = .init(red: rgb.redComponent, green: rgb.greenComponent,
                                     blue: rgb.blueComponent, opacity: rgb.alphaComponent)
            appearance.wallpaper = nil
            draft.appearance = appearance
        })
    }

    private var backgroundControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            ColorPicker("Color", selection: backgroundColor, supportsOpacity: true)
            HStack(spacing: 5) {
                ForEach(BuiltInLayoutWallpaper.allCases) { option in
                    if let image = option.preview {
                        let active = draft.appearance.wallpaper == .bundled(option.rawValue)
                        Button {
                            pendingImport = nil
                            draft.appearance.wallpaper = .bundled(option.rawValue)
                        } label: {
                            Color.clear.frame(height: 36)
                                .overlay {
                                    GeometryReader { geometry in
                                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                                            .frame(width: geometry.size.width, height: geometry.size.height)
                                    }
                                }
                                .clipShape(.rect(cornerRadius: 5))
                                .overlay {
                                    if active {
                                        RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 2)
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
            Button("Choose Image…", systemImage: "photo") { importingWallpaper = true }
                .buttonStyle(.glass)
            if draft.appearance.wallpaper != nil {
                Button("Use Color") {
                    pendingImport = nil
                    draft.appearance.wallpaper = nil
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var preview: some View {
        ZStack {
            if ready && failedIDs != Set(ids) {
                LayoutCanvas(items: ordered, layout: canvasLayout, style: style, marks: draft.marks ?? [],
                             markupSession: tab == .markup && ready ? markup : nil, arrangement: arrangement,
                             spans: draft.spans, selected: $selected, canEdit: tab == .layout && ready,
                             title: { id in library.shots.first { $0.id == id }?.title ?? "Screenshot" },
                             move: moveScreenshot, resize: resizeScreenshot, remove: toggleScreenshot)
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

    private func color(_ value: LayoutAppearance.BackgroundColor) -> NSColor {
        NSColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: value.opacity)
    }

    private func toggleScreenshot(_ id: UUID) {
        var updated = draft
        if updated.screenshots.contains(id) {
            guard updated.screenshots.count > 1 else { return }
            updated.screenshots.removeAll { $0 == id }
            updated.spans[id] = nil
            if selected == id { selected = nil }
        } else {
            updated.screenshots.append(id)
            updated.appearance.arrangement = .grid
            selected = id
        }
        draft = updated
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

private struct PresentationScreenshotPicker: View {
    @ObservedObject var library: LibraryController
    let ids: [UUID]
    let toggle: (UUID) -> Void
    @State private var query = ""

    private var results: [Shot] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.shots.filter { text.isEmpty || $0.title.localizedStandardContains(text) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField("Find screenshots", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(results) { shot in
                        let selected = ids.contains(shot.id)
                        Button { toggle(shot.id) } label: {
                            HStack(spacing: 8) {
                                PresentationPickerImage(url: library.files.image(for: shot.id))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(shot.title).lineLimit(1)
                                    Text(shot.capturedAt, format: .dateTime.month().day().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            }
                            .padding(3).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .disabled(selected && ids.count == 1)
                    }
                    if results.isEmpty { Text("No screenshots found").foregroundStyle(.secondary) }
                }
            }
        }
        .frame(height: 200)
    }
}

private struct PresentationPickerImage: View {
    let url: URL
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(.quaternary)
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            }
        }
        .frame(width: 40, height: 28)
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
        .task(id: url) {
            let loaded = await Task.detached(priority: .utility) { ShotFiles.galleryThumbnail(of: url) }.value
            if !Task.isCancelled { image = loaded }
        }
    }
}
