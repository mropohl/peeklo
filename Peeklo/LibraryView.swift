import AppKit
import SwiftUI

struct GalleryOrigin {
    let frame: CGRect
    let image: CGImage
}

struct ScreenshotPreview: Identifiable {
    let id: UUID
    let thumbnail: GalleryOrigin?
    let quickImage: CGImage?
    let navigationOrder: [UUID]
}

struct GalleryView: View {
    private static let selectionSpace = "gallery-selection"

    @ObservedObject var library: LibraryController
    let capture: () -> Void
    let importImages: () -> Void
    let open: (Shot, GalleryOrigin?) -> Void
    let openCaptureSetup: () -> Void
    let searchFocus: GallerySearchFocus
    @State private var fadingPreview: UUID?
    @State private var showOptions = false
    @State private var showMove = false
    @State private var afterOptions: (() -> Void)?
    @State private var openSetupAfterSettings = false
    @State private var renameShot: Shot?
    @State private var name = ""
    @State private var newFolderEntries: [Shot]?
    @State private var folderName = ""
    @State private var renamingFolder: String?
    @State private var editedFolderName = ""
    @FocusState private var folderTitleFocused: Bool
    @State private var tileFrames: [UUID: CGRect] = [:]
    @State private var marquee: Marquee?
    @State private var draggingIDs: Set<UUID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Marquee {
        let baseline: Set<UUID>
        let modifiers: NSEvent.ModifierFlags
        var rect: CGRect
    }

    var body: some View {
        ZStack {
            grid
                .opacity(keepGridVisible ? 1 : 0)
                .allowsHitTesting(library.preview == nil)
                .accessibilityHidden(library.preview != nil)
            if let preview = library.preview {
                ScreenshotDetail(
                    library: library, id: preview.id,
                    dismiss: { library.preview = nil },
                    thumbnail: preview.thumbnail, quickImage: preview.quickImage, willOpen: {
                        withAnimation(.easeOut(duration: 0.23)) { fadingPreview = preview.id }
                    }
                )
                .id(preview.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: WindowSurfaces.canvas))
        .ignoresSafeArea()
        .onChange(of: library.preview?.id) { _, id in
            if id != nil { searchFocus.endEditing() }
            else { fadingPreview = nil }
        }
        .sheet(isPresented: $library.showSettings, onDismiss: {
            UserDefaults.standard.set(true, forKey: "setupSeen")
            if openSetupAfterSettings {
                openSetupAfterSettings = false
                openCaptureSetup()
            }
        }) {
            SetupView(library: library) {
                openSetupAfterSettings = true
                library.showSettings = false
            }
        }
        .alert("Peeklo", isPresented: Binding(get: { library.notice != nil }, set: { if !$0 { library.notice = nil } })) {
            Button("OK") { library.notice = nil }
        } message: { Text(library.notice ?? "") }
        .alert("Rename screenshot", isPresented: Binding(get: { renameShot != nil }, set: { if !$0 { renameShot = nil } })) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { renameShot = nil }
            Button("Save") { if let renameShot { library.rename(renameShot, to: name) } }
        }
        .alert("New Folder", isPresented: Binding(get: { newFolderEntries != nil }, set: { if !$0 { newFolderEntries = nil } })) {
            TextField("Folder Name", text: $folderName)
            Button("Cancel", role: .cancel) { newFolderEntries = nil }
            Button("Create") {
                let entries = newFolderEntries ?? []
                guard let folder = library.createFolder(folderName) else { return }
                guard entries.isEmpty || library.move(entries, to: folder) else { return }
                browseFolder(folder)
            }
            .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: library.searchRequest) { _, _ in
            DispatchQueue.main.async {
                if library.preview == nil { searchFocus.beginEditing() }
            }
        }
    }

    private var keepGridVisible: Bool {
        guard let preview = library.preview else { return true }
        return preview.thumbnail != nil && !reduceMotion && fadingPreview != preview.id
    }

    private var grid: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let inset = WindowToolbarLayout.sideInset
            let shots = library.visibleShots
            let counts = library.showsFolderTiles ? library.folderCounts : [:]
            let folders = library.showsFolderTiles ? library.galleryFolders : []
            VStack(alignment: .leading, spacing: 0) {
                toolbar(inset: inset, width: width, selected: shots.filter { library.selection.ids.contains($0.id) })
                    .opacity(library.preview == nil ? 1 : 0)
                    .zIndex(1)
                if shots.isEmpty && folders.isEmpty {
                    emptyGallery
                } else {
                    shotGrid(shots, folders: folders, counts: counts, inset: inset, tileWidth: width < 560 ? 174 : 222)
                    .id(library.category)
                    .transition(.opacity)
                    .scrollIndicators(.automatic)
                    .scrollClipDisabled()
                    .mask {
                        GeometryReader { geometry in
                            let fade = min(22 / max(geometry.size.height, 1), 0.25)
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white, location: fade),
                                .init(color: .white, location: 1 - fade),
                                .init(color: .clear, location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .accessibilityLabel("Screenshot Library")
                }
            }
            .padding(.top, WindowToolbarLayout.topInset)
            .onChange(of: shots.map(\.id)) { _, ids in
                marquee = nil
                library.retainSelection(in: Set(ids))
            }
        }
    }

    private func shotGrid(_ shots: [Shot], folders: [String], counts: [String: Int],
                          inset: CGFloat, tileWidth: CGFloat) -> some View {
        GeometryReader { viewport in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !folders.isEmpty {
                        folderStrip(folders, counts: counts, inset: inset)
                            .padding(.bottom, 14)
                    }
                    if library.showsFolderTiles && !shots.isEmpty {
                        sectionTitle("Most Recent", inset: inset)
                            .padding(.bottom, 13)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 26)], spacing: 29) {
                        ForEach(shots) { shot in
                            screenshotTile(shot)
                        }
                    }
                    .padding(.horizontal, inset)
                }
                .padding(.top, 28)
                .padding(.bottom, 48)
                .frame(minHeight: viewport.size.height, alignment: .top)
                .background {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture {
                            searchFocus.endEditing()
                            library.replaceSelection([])
                        }
                        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.selectionSpace))
                            .onChanged { updateMarquee($0, in: shots) }
                            .onEnded {
                                updateMarquee($0, in: shots)
                                marquee = nil
                            })
                }
                .overlay(alignment: .topLeading) {
                    if let rect = marquee?.rect {
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.14))
                            .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .coordinateSpace(name: Self.selectionSpace)
                .onPreferenceChange(GalleryTileFrames.self) { tileFrames = $0 }
            }
        }
    }

    private func sectionTitle(_ text: String, inset: CGFloat) -> some View {
        Text(text)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, inset)
    }

    private func folderStrip(_ folders: [String], counts: [String: Int], inset: CGFloat) -> some View {
        let tileWidth: CGFloat = 156
        return VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Folders", inset: inset)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 16) {
                    ForEach(folders, id: \.self) { folder in
                        GalleryFolderTile(name: library.folderName(for: folder), count: counts[folder] ?? 0,
                                          open: { browseFolder(folder) }, move: { ids in
                            draggingIDs = []
                            let entries = library.shots.filter { ids.contains($0.id) }
                            return !entries.isEmpty && withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86)) {
                                library.move(entries, to: folder)
                            }
                        })
                        .frame(width: tileWidth)
                        .contextMenu {
                            Button("Open") { browseFolder(folder) }
                            Button("Rename…") {
                                browseFolder(folder)
                                beginFolderRename(folder)
                            }
                        }
                    }
                }
                .padding(.horizontal, inset)
                .padding(.top, 10)
                .padding(.bottom, 17)
            }
            .frame(height: tileWidth / 1.22 + 27)
            .scrollIndicators(.automatic)
            .accessibilityLabel("Folders")
        }
    }

    private func screenshotTile(_ shot: Shot) -> some View {
        GalleryTile(shot: shot, url: library.files.image(for: shot.id),
                    selected: library.selection.ids.contains(shot.id),
                    toggleSelection: { activate(shot, origin: nil, modifiers: .command) },
                    acceptsGroupDrop: { !draggingIDs.isEmpty && !draggingIDs.contains(shot.id) },
                    group: { ids in
            draggingIDs = []
            if let folder = library.groupScreenshots(ids, onto: shot.id) { browseFolder(folder) }
        }) { origin in
            activate(shot, origin: origin, modifiers: NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags)
        }
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: GalleryTileFrames.self,
                                       value: [shot.id: geo.frame(in: .named(Self.selectionSpace))])
            }
            .allowsHitTesting(false)
        }
        .contextMenu { shotMenu(shot) }
        .onDrag {
            searchFocus.endEditing()
            let ids = library.selection.ids.contains(shot.id) ? library.selection.ids : [shot.id]
            draggingIDs = ids
            return GalleryFolderDrop.provider(for: ids)
        }
    }

    private func activate(_ shot: Shot, origin: GalleryOrigin?, modifiers: NSEvent.ModifierFlags) {
        searchFocus.endEditing()
        let extending = modifiers.contains(.shift)
        let toggling = modifiers.contains(.command)
        library.clickShot(shot.id, extending: extending, toggling: toggling)
        if !extending && !toggling { open(shot, origin) }
    }

    private func updateMarquee(_ drag: DragGesture.Value, in shots: [Shot]) {
        searchFocus.endEditing()
        let start = drag.startLocation
        let end = drag.location
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x - start.x), height: abs(end.y - start.y))
        var active = marquee ?? Marquee(baseline: library.selection.ids, modifiers: NSEvent.modifierFlags, rect: rect)
        active.rect = rect
        marquee = active
        let hits = shots.compactMap { shot in tileFrames[shot.id]?.intersects(rect) == true ? shot.id : nil }
        let ids: Set<UUID>
        if active.modifiers.contains(.command) { ids = active.baseline.symmetricDifference(hits) }
        else if active.modifiers.contains(.shift) { ids = active.baseline.union(hits) }
        else { ids = Set(hits) }
        library.replaceSelection(ids, anchor: hits.first(where: ids.contains) ?? library.selection.anchor)
    }

    private var emptyGallery: some View {
        let filtering = !library.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || library.tag != nil
        let title = filtering ? "No Matching Screenshots" : (library.category == nil ? "No Screenshots Yet" : "This Folder Is Empty")
        return VStack(spacing: 14) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if filtering {
                Button("Clear Filters") {
                    library.query = ""
                    library.tag = nil
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            } else if library.shots.isEmpty && library.category == nil {
                HStack(spacing: 8) {
                    Button(action: capture) { Label("Capture Region", systemImage: "viewfinder") }
                        .buttonStyle(.glassProminent)
                    Button("Import…", action: importImages).buttonStyle(.glass)
                }
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func toolbar(inset: CGFloat, width: CGFloat, selected: [Shot]) -> some View {
        WindowToolbar(inset: inset) {
            if let folder = library.category {
                HStack(spacing: 10) {
                    GlassControls {
                        toolbarButton("Back to Library", symbol: "chevron.left") { browseFolder(nil) }
                    }
                    folderTitle(for: folder)
                }
            } else {
                HStack(spacing: 7) {
                    if selected.isEmpty, library.tag == nil,
                   let background = NSImage(named: "PeekloAvatar") {
                        GalleryTitleAvatar(background: background)
                            .frame(width: 31, height: 31)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    Text(selected.isEmpty ? library.tag.map { "Tag: \($0)" } ?? "Peeklo" : "\(selected.count) Selected")
                        .font(.system(size: WindowToolbarLayout.titleSize, weight: .semibold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        } actions: {
            if selected.isEmpty {
                GlassControls {
                    if library.category == nil {
                        toolbarButton("New Folder", symbol: "folder.badge.plus") { createFolder(moving: []) }
                    }
                    toolbarButton("Gallery Options", symbol: "ellipsis") { showOptions.toggle() }
                    .popover(isPresented: $showOptions, arrowEdge: .top) {
                        options.onDisappear {
                            guard let action = afterOptions else { return }
                            afterOptions = nil
                            DispatchQueue.main.async(execute: action)
                        }
                    }
                    toolbarButton("Capture", symbol: "viewfinder", tooltip: "Capture Region  \(library.shortcut)", action: capture)
                }
            } else {
                GlassControls {
                    toolbarButton("Copy", symbol: "document.on.document", iconOnly: width < 600) {
                        library.copySelectedImages()
                    }
                    toolbarButton("Create Layout…", symbol: "square.grid.2x2", iconOnly: width < 720) {
                        openPresentation(selected)
                    }
                    toolbarButton("Move to Folder", symbol: "folder") { showMove.toggle() }
                        .popover(isPresented: $showMove, arrowEdge: .top) { folderList(moving: selected) }
                    toolbarButton("Move to Trash", symbol: "trash") { library.trash(selected) }
                    toolbarButton("Deselect All", symbol: "xmark") { library.replaceSelection([]) }
                }
            }
            GallerySearchBar(query: $library.query, focus: searchFocus)
                .frame(width: WindowToolbarLayout.searchWidth(for: width))
                .disabled(library.preview != nil)
        }
    }

    private func toolbarButton(_ title: String, symbol: String, iconOnly: Bool = true, tooltip: String? = nil,
                               action: @escaping () -> Void) -> some View {
        GlassControl(title: title, symbol: symbol, iconOnly: iconOnly, tooltip: tooltip) {
            searchFocus.endEditing()
            action()
        }
    }

    private func folderList(moving entries: [Shot]) -> some View {
        let destinations = [Shot.inbox] + library.folders
        return VStack(alignment: .leading, spacing: 5) {
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(destinations, id: \.self) { folder in
                        Button {
                            showMove = false
                            library.move(entries, to: folder)
                        } label: {
                            Text(library.folderName(for: folder))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                .contentShape(.rect)
                        }
                    }
                }
            }
            .frame(height: min(CGFloat(destinations.count) * 27, 242))
            Divider()
            Button("New Folder…") { createFolder(moving: entries) }
        }
        .buttonStyle(.borderless)
        .padding(12)
        .frame(width: 208)
    }

    private func folderTitle(for folder: String) -> some View {
        Group {
            if renamingFolder == folder {
                TextField("Folder Name", text: $editedFolderName)
                    .textFieldStyle(.plain)
                    .focused($folderTitleFocused)
                    .onAppear { folderTitleFocused = true }
                    .onSubmit { finishFolderRename(save: true) }
                    .onExitCommand { finishFolderRename(save: false) }
                    .onChange(of: folderTitleFocused) { wasFocused, focused in
                        if wasFocused && !focused { finishFolderRename(save: true) }
                    }
            } else {
                Button { beginFolderRename(folder) } label: {
                    Text(library.folderName(for: folder))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
                .buttonStyle(.plain)
                .help("Rename Folder")
                .accessibilityHint("Edit the folder name")
            }
        }
        .font(.system(size: WindowToolbarLayout.titleSize, weight: .semibold))
    }

    private func beginFolderRename(_ folder: String) {
        searchFocus.endEditing()
        editedFolderName = library.folderName(for: folder)
        renamingFolder = folder
    }

    private func finishFolderRename(save: Bool) {
        guard let folder = renamingFolder else { return }
        renamingFolder = nil
        folderTitleFocused = false
        if save { library.renameFolder(folder, to: editedFolderName) }
    }

    private func browseFolder(_ folder: String?) {
        finishFolderRename(save: true)
        searchFocus.endEditing()
        library.replaceSelection([])
        marquee = nil
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.88)) {
            library.category = folder
            library.tag = nil
            if !library.query.isEmpty { library.query = "" }
        }
    }

    private func createFolder(moving entries: [Shot]) {
        showMove = false
        folderName = ""
        DispatchQueue.main.async {
            newFolderEntries = entries
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !library.showsFolderTiles {
                ForEach(LibraryController.Sort.allCases) { sort in
                    Button {
                        library.sort = sort
                        showOptions = false
                    } label: {
                        HStack {
                            Text(sort.rawValue)
                            Spacer()
                            if library.sort == sort { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                        }
                    }
                }
                Divider().padding(.vertical, 3)
            }
            if !library.tags.isEmpty {
                Menu("Tags") {
                    Button("All Tags") { library.tag = nil; showOptions = false }
                    ForEach(library.tags, id: \.self) { tag in
                        Button { library.tag = tag; showOptions = false } label: {
                            if library.tag == tag { Label(tag, systemImage: "checkmark") } else { Text(tag) }
                        }
                    }
                }
                Divider().padding(.vertical, 3)
            }
            Button("Import…") { closeOptions(then: importImages) }
            Button("Settings…") { closeOptions { library.showSettings = true } }
        }
        .buttonStyle(.borderless)
        .padding(12)
        .frame(width: 165)
    }

    private func closeOptions(then action: @escaping () -> Void) {
        afterOptions = action
        showOptions = false
    }

    private func openPresentation(_ shots: [Shot]) {
        guard let first = shots.first else { return }
        searchFocus.endEditing()
        open(first, nil)
        library.presentationIDs = shots.map(\.id)
    }

    @ViewBuilder private func shotMenu(_ shot: Shot) -> some View {
        if library.selection.ids.contains(shot.id) {
            let selected = library.selectedShots
            Button("Copy") { library.copySelectedImages() }
            Button("Create Layout…") { openPresentation(selected) }
            moveMenu(selected)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(selected.map { library.files.image(for: $0.id) }) }
            Divider()
            Button("Move to Trash", role: .destructive) { library.trash(selected) }
        } else {
            Button("Open") { open(shot, nil) }
            Button("Copy Image") { library.copyImage(shot.id) }
            Button("Create Layout…") { openPresentation([shot]) }
            Button("Rename…") { name = shot.title; renameShot = shot }
            moveMenu([shot])
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([library.files.image(for: shot.id)]) }
            Divider()
            Button("Move to Trash", role: .destructive) { library.trash(shot) }
        }
    }

    private func moveMenu(_ entries: [Shot]) -> some View {
        Menu("Move to Folder") {
            ForEach([Shot.inbox] + library.folders, id: \.self) { folder in
                Button(library.folderName(for: folder)) { library.move(entries, to: folder) }
            }
            Divider()
            Button("New Folder…") { createFolder(moving: entries) }
        }
    }

}

private struct GalleryTitleAvatar: NSViewRepresentable {
    let background: NSImage

    func makeNSView(context: Context) -> PeekloAvatarView {
        PeekloAvatarView(frame: .zero, background: background)
    }

    func updateNSView(_ view: PeekloAvatarView, context: Context) {}
}

private struct GalleryTileFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
    }
}

private struct GalleryTile: View {
    let shot: Shot
    let url: URL
    let selected: Bool
    let toggleSelection: () -> Void
    let acceptsGroupDrop: () -> Bool
    let group: (Set<UUID>) -> Void
    let open: (GalleryOrigin?) -> Void
    @State private var image: CGImage?
    @State private var anchor = TileAnchor()
    @State private var hovered = false
    @State private var grouping = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    private let tileShape = RoundedRectangle(cornerRadius: 22)

    var body: some View {
        Button {
            if let image, let view = anchor.view, let window = view.window {
                let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
                open(GalleryOrigin(frame: frame, image: image))
            } else { open(nil) }
        } label: {
            Color(nsColor: .controlBackgroundColor).opacity(0.28)
                .aspectRatio(1.22, contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        if let image {
                            Image(decorative: image, scale: 1).resizable().scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                    }
                }
                .clipShape(tileShape)
                .overlay(tileShape.strokeBorder(.white.opacity(hovered ? 0.40 : 0.20)))
                .overlay {
                    if selected || focused || grouping || contrast == .increased {
                        let highlighted = selected || focused || grouping
                        tileShape.strokeBorder(highlighted ? Color.accentColor : Color.primary,
                                               lineWidth: highlighted ? 3 : 1)
                    }
                }
                .overlay(alignment: .bottom) {
                    if grouping {
                        Label("New Folder", systemImage: "folder.badge.plus")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(.regularMaterial, in: .capsule)
                            .padding(10)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(9)
                            .accessibilityHidden(true)
                    }
                }
                .shadow(color: .black.opacity(hovered ? 0.20 : 0.14), radius: hovered ? 19 : 14, x: 0, y: hovered ? 10 : 6)
                .shadow(color: .black.opacity(0.09), radius: 4, x: 0, y: 2)
                .rotationEffect(.degrees(hovered && !grouping && !selected && !reduceMotion ? 3.2 : 0))
                .offset(y: (grouping || hovered && !selected) && !reduceMotion ? -3 : 0)
                .contentShape(tileShape)
                .background(GeometryAnchor(anchor: anchor).allowsHitTesting(false))
        }
        .buttonStyle(.plain)
        .focused($focused)
        .accessibilityLabel(shot.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: Text("Toggle Selection"), toggleSelection)
        .accessibilityValue(shot.capturedAt.formatted(date: .abbreviated, time: .shortened))
        .help("\(shot.title) · \(shot.capturedAt.formatted(date: .abbreviated, time: .shortened))")
        .onDrop(of: [GalleryFolderDrop.type],
                delegate: GalleryFolderDrop.Target(targeted: $grouping, accepts: acceptsGroupDrop, receive: group))
        .zIndex(hovered || focused || grouping ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: grouping)
        .onHover { active in withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) { hovered = active } }
        .task(id: url) {
            let path = url
            let loaded = await Task.detached(priority: .utility) { ShotFiles.galleryThumbnail(of: path) }.value
            if !Task.isCancelled { image = loaded }
        }
    }
}

private final class TileAnchor {
    weak var view: NSView?
}

private struct GeometryAnchor: NSViewRepresentable {
    let anchor: TileAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

private struct SetupView: View {
    @ObservedObject var library: LibraryController
    let captureSetup: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showGmail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 11) {
                Image(systemName: "viewfinder").font(.system(size: 25, weight: .medium)).foregroundStyle(.secondary)
                Text("Peeklo settings").font(.system(size: 24, weight: .semibold, design: .rounded))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.glass)
            }
            HStack {
                Label("Capture shortcut  \(library.shortcut)", systemImage: "keyboard").font(.headline)
                Spacer()
                Button("Capture Setup…", action: captureSetup).buttonStyle(.glass)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Require redactions before copying or saving", isOn: $library.privacyMode)
                Text("New captures stay off the clipboard until you review them in Markup.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if library.gmail.hasClient {
                Divider()
                HStack {
                    Label("Gmail", systemImage: "envelope").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("Manage Gmail…") { showGmail = true }.buttonStyle(.glass)
                }
            }
            Divider()
            HStack {
                Label("Local screenshot storage", systemImage: "internaldrive").font(.system(size: 12, weight: .medium))
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.open(library.files.root) }.buttonStyle(.glass)
            }
        }
        .padding(25)
        .frame(width: 500)
        .sheet(isPresented: $showGmail) { GmailSettings(gmail: library.gmail) }
    }

}
