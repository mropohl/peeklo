import AppKit
import SwiftUI

struct ScreenshotPreview: Identifiable {
    let id: UUID
    let quickImage: CGImage?
    let navigationOrder: [UUID]
    var openingImage: CGImage?
    var openingVersion = 0
    var cropping = false
    var closing = false
}

struct ToolbarAvatar: View {
    var body: some View {
        let diameter = WindowToolbarLayout.height
        // The 256 px asset has transparent margins. Fill the circle with its central 208 px.
        let artwork = diameter * 256 / 208
        PeekloMascot(blinkOnHover: true)
            .frame(width: artwork, height: artwork)
            .frame(width: diameter, height: diameter)
            .clipShape(.circle)
            .contentShape(.circle)
            .accessibilityHidden(true)
    }
}

struct GalleryView: View {
    private static let selectionSpace = "gallery-selection"

    @ObservedObject var library: LibraryController
    let capture: () -> Void
    let importImages: () -> Void
    let open: (Shot, CGImage?) -> Void
    let openCaptureSetup: () -> Void
    let searchFocus: GallerySearchFocus
    @State private var galleryHidden = false
    @State private var visibleTiles: [UUID: GalleryTileInfo] = [:]
    @State private var returningID: UUID?
    @State private var flyingBack = false
    @State private var showFilters = false
    @State private var showMove = false
    @State private var openSetupAfterSettings = false
    @State private var renameShot: Shot?
    @State private var name = ""
    @State private var newFolderEntries: [Shot]?
    @State private var folderName = ""
    @State private var deletingFolder: String?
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
                    destination: visibleTiles[preview.id]?.frame,
                    transitionImage: currentThumbnail(preview),
                    willClose: { fly in
                        flyingBack = fly
                        withAnimation(.easeInOut(duration: 0.15).delay(0.025)) { returningID = preview.id }
                    },
                    quickImage: preview.quickImage, willOpen: {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { galleryHidden = true }
                    }
                )
                .id(preview.id)
                .transition(.identity)
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: "gallery-window")
        .onPreferenceChange(GalleryTileLocations.self) { visibleTiles = $0 }
        .background { WindowGlass() }
        .tint(PeekloPalette.accent)
        .ignoresSafeArea()
        .onChange(of: library.preview?.id) { _, id in
            returningID = nil
            flyingBack = false
            if id != nil { searchFocus.endEditing() }
            else { galleryHidden = false }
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
        .alert("Delete “\(deletingFolder.map { library.folderName(for: $0) } ?? "")”?",
               isPresented: Binding(get: { deletingFolder != nil }, set: { if !$0 { deletingFolder = nil } }),
               presenting: deletingFolder) { folder in
            Button("Cancel", role: .cancel) {}
            Button("Delete Folder", role: .destructive) {
                let wasOpen = library.category == folder
                if library.deleteFolder(folder), wasOpen { browseFolder(nil) }
            }
        } message: { folder in
            if library.shots.contains(where: { $0.category == folder }) {
                Text("All screenshots in this folder will move to Unsorted and stay in your library.")
            } else {
                Text("This folder is empty.")
            }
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

    private func currentThumbnail(_ preview: ScreenshotPreview) -> CGImage? {
        let version = library.galleryVersions[preview.id, default: 0]
        if let tile = visibleTiles[preview.id], tile.version == version { return tile.image }
        return preview.openingVersion == version ? preview.openingImage : nil
    }

    private func hideTile(_ id: UUID) -> Bool {
        guard !reduceMotion, let preview = library.preview, preview.id == id else { return false }
        if returningID == id { return flyingBack }
        return visibleTiles[id] != nil && currentThumbnail(preview) != nil
    }

    private var keepGridVisible: Bool {
        guard let preview = library.preview else { return true }
        return returningID == preview.id || (!reduceMotion && !galleryHidden)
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
                    .zIndex(1)
                if shots.isEmpty && folders.isEmpty {
                    emptyGallery.padding(.bottom, 82)
                } else {
                    shotGrid(shots, folders: folders, counts: counts, inset: inset, tileWidth: width < 560 ? 174 : 222)
                    .id(library.category)
                    .transition(.opacity)
                    .scrollIndicators(library.preview == nil ? .automatic : .never)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                GallerySearchBar(query: $library.query, focus: searchFocus,
                                 indexing: library.indexing, results: shots.count)
                    .frame(width: WindowToolbarLayout.searchWidth(for: width))
                    .padding(.bottom, inset)
                    .disabled(library.preview != nil)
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
                    }
                    if library.showsFolderTiles && !shots.isEmpty {
                        sectionTitle("Most Recent", inset: inset)
                            .padding(.bottom, 10)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: inset)], spacing: inset) {
                        ForEach(shots) { shot in
                            screenshotTile(shot)
                        }
                    }
                    .padding(.horizontal, inset)
                }
                .padding(.top, inset)
                .padding(.bottom, 104)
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
                            .fill(PeekloPalette.accent.opacity(0.14))
                            .strokeBorder(PeekloPalette.accent.opacity(0.8), lineWidth: 1)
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
            .peekloTitle(size: 15)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, inset)
    }

    private func folderStrip(_ folders: [String], counts: [String: Int], inset: CGFloat) -> some View {
        let tileWidth: CGFloat = 156
        return VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Folders", inset: inset)
            ScrollView(.horizontal) {
                LazyHStack(spacing: inset) {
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
                            Divider()
                            Button("Delete Folder…", role: .destructive) { deletingFolder = folder }
                        }
                    }
                }
                .padding(.horizontal, inset)
                .padding(.top, 10)
                .padding(.bottom, inset)
            }
            .frame(height: tileWidth / 1.22 + 10 + inset)
            .scrollIndicators(library.preview == nil ? .automatic : .never)
            .accessibilityLabel("Folders")
        }
    }

    private func screenshotTile(_ shot: Shot) -> some View {
        let textMatch = !library.query.isEmpty &&
            shot.match(library.searchTerms, folder: library.folderName(for: shot.category)) == .text
        return GalleryTile(shot: shot, textMatch: textMatch, library: library,
                    version: library.galleryVersions[shot.id, default: 0],
                    selected: library.selection.ids.contains(shot.id),
                    toggleSelection: { activate(shot, thumbnail: nil, modifiers: .command) },
                    edit: { thumbnail in
                        searchFocus.endEditing()
                        library.clickShot(shot.id, extending: false, toggling: false)
                        open(shot, thumbnail)
                    },
                    copyImage: { library.copyImage(shot.id) },
                    trash: { library.trash(shot) },
                    acceptsGroupDrop: { !draggingIDs.isEmpty && !draggingIDs.contains(shot.id) },
                    group: { ids in
            draggingIDs = []
            if let folder = library.groupScreenshots(ids, onto: shot.id) { browseFolder(folder) }
        }) { thumbnail in
            activate(shot, thumbnail: thumbnail, modifiers: NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags)
        }
        .opacity(hideTile(shot.id) ? 0 : 1)
        .animation(nil, value: hideTile(shot.id))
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

    private func activate(_ shot: Shot, thumbnail: CGImage?, modifiers: NSEvent.ModifierFlags) {
        searchFocus.endEditing()
        let extending = modifiers.contains(.shift)
        let toggling = modifiers.contains(.command)
        library.clickShot(shot.id, extending: extending, toggling: toggling)
        if !extending && !toggling { open(shot, thumbnail) }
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
        let title = filtering ? (library.indexing ? "Searching on This Mac…" : "No Matching Screenshots") : (library.category == nil ? "Take your first screenshot" : "This Folder Is Empty")
        return VStack(spacing: 14) {
            if filtering || library.category != nil {
                Image(systemName: filtering ? "magnifyingglass" : "folder")
                    .font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else {
                PeekloMascot(blink: true).frame(width: 82, height: 82)
                    .shadow(color: PeekloPalette.tangerine.opacity(0.22), radius: 12, y: 6)
            }
            Text(title)
                .peekloTitle(size: 22)
                .accessibilityAddTraits(.isHeader)
            if filtering {
                Button("Clear Filters") {
                    library.query = ""
                    library.tag = nil
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            } else if library.category != nil {
                Text("Drag screenshots onto this folder in the library.").foregroundStyle(.secondary)
                Button("Back to Library") { browseFolder(nil) }.buttonStyle(.glass)
            } else if library.shots.isEmpty {
                Text("Press \(library.shortcut) and drag to capture an area.").foregroundStyle(.secondary)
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
                    ToolbarBackButton(title: "Back to Library") { browseFolder(nil) }
                    folderTitle(for: folder)
                }
            } else {
                HStack(spacing: 7) {
                    if selected.isEmpty, library.tag == nil {
                        ToolbarAvatar()
                    }
                    Text(selected.isEmpty ? library.tag.map { "Tag: \($0)" } ?? "Peeklo" : "\(selected.count) Selected")
                        .peekloTitle()
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected.count)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        } actions: {
            if selected.isEmpty {
                GlassControls(iconEdges: .horizontal) {
                    if library.category == nil {
                        toolbarButton("New Folder", symbol: "folder.badge.plus") { createFolder(moving: []) }
                    } else if let folder = library.category, folder != Shot.inbox {
                        toolbarButton("Delete Folder…", symbol: "folder.badge.minus") {
                            finishFolderRename(save: true)
                            deletingFolder = folder
                        }
                    }
                    if !library.showsFolderTiles || !library.tags.isEmpty || library.tag != nil {
                        toolbarButton("Sort and Filter", symbol: "line.3.horizontal.decrease") { showFilters.toggle() }
                            .popover(isPresented: $showFilters, arrowEdge: .top) { filters }
                    }
                    toolbarButton("Import Screenshots…", symbol: "square.and.arrow.down", action: importImages)
                }
                GlassControls(prominent: true) {
                    toolbarButton("Screenshot", symbol: "viewfinder", iconOnly: false,
                                  tooltip: "Capture Region  \(library.shortcut)", action: capture)
                }
            } else {
                GlassControls(iconEdges: width < 600 ? .horizontal : .trailing) {
                    toolbarButton("Copy", symbol: "document.on.document", iconOnly: width < 600) {
                        library.copySelectedImages()
                    }
                    toolbarButton("Move to Folder", symbol: "folder") { showMove.toggle() }
                        .popover(isPresented: $showMove, arrowEdge: .top) { folderList(moving: selected) }
                    toolbarButton("Move to Trash", symbol: "trash") { library.trash(selected) }
                    toolbarButton("Deselect All", symbol: "xmark") { library.replaceSelection([]) }
                }
            }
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
        .peekloTitle()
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

    private var filters: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !library.showsFolderTiles {
                ForEach(LibraryController.Sort.allCases) { sort in
                    Button {
                        library.sort = sort
                        showFilters = false
                    } label: {
                        HStack {
                            Text(sort.rawValue)
                            Spacer()
                            if library.sort == sort { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                        }
                    }
                }
            }
            if !library.tags.isEmpty || library.tag != nil {
                if !library.showsFolderTiles { Divider().padding(.vertical, 3) }
                Menu("Tags") {
                    Button("All Tags") { library.tag = nil; showFilters = false }
                    ForEach(library.tags, id: \.self) { tag in
                        Button { library.tag = tag; showFilters = false } label: {
                            if library.tag == tag { Label(tag, systemImage: "checkmark") } else { Text(tag) }
                        }
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        .padding(12)
        .frame(width: 165)
    }

    @ViewBuilder private func shotMenu(_ shot: Shot) -> some View {
        if library.selection.ids.contains(shot.id) {
            let selected = library.selectedShots
            Button("Copy") { library.copySelectedImages() }
            moveMenu(selected)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(selected.map { library.files.image(for: $0.id) }) }
            Divider()
            Button("Move to Trash", role: .destructive) { library.trash(selected) }
        } else {
            Button("Edit") { open(shot, nil) }
            Button("Copy Image") { library.copyImage(shot.id) }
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

private struct GalleryTileInfo: Equatable {
    let frame: CGRect
    let image: CGImage?
    let version: Int
}

private struct GalleryTileLocations: PreferenceKey {
    static let defaultValue: [UUID: GalleryTileInfo] = [:]
    static func reduce(value: inout [UUID: GalleryTileInfo], nextValue: () -> [UUID: GalleryTileInfo]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
    }
}

private struct GalleryTileFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
    }
}

private struct GalleryTile: View {
    let shot: Shot
    let textMatch: Bool
    let library: LibraryController
    let version: Int
    let selected: Bool
    let toggleSelection: () -> Void
    let edit: (CGImage?) -> Void
    let copyImage: () -> Void
    let trash: () -> Void
    let acceptsGroupDrop: () -> Bool
    let group: (Set<UUID>) -> Void
    let open: (CGImage?) -> Void
    @State private var rendered: CGImage?
    @State private var renderedVersion = -1
    private var image: CGImage? { renderedVersion == version ? rendered : nil }
    @State private var hovered = false
    @State private var grouping = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    private let tileShape = RoundedRectangle(cornerRadius: 22)

    private func quickAction(_ title: String, symbol: String, destructive: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button {
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            if flags.contains(.command) || flags.contains(.shift) {
                open(image)
            } else {
                action()
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .frame(width: CaptureThumbnailLayout.buttonSize, height: CaptureThumbnailLayout.buttonSize)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }

    var body: some View {
        Button { open(image) } label: {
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
                .overlay {
                    if hovered && !grouping { Color.black.opacity(0.10) }
                }
                .clipShape(tileShape)
                .overlay(tileShape.strokeBorder(.white.opacity(hovered ? 0.40 : 0.20)))
                .overlay {
                    if selected || focused || grouping || contrast == .increased {
                        let highlighted = selected || focused || grouping
                        tileShape.strokeBorder(highlighted ? PeekloPalette.accent : Color.primary,
                                               lineWidth: highlighted ? 3 : 1)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if textMatch && !grouping && !hovered {
                        Label("Text match", systemImage: "text.viewfinder")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glassEffect(.regular, in: .capsule)
                            .padding(10)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    if grouping {
                        Label("New Folder", systemImage: "folder.badge.plus")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .glassEffect(.regular, in: .capsule)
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
                            .foregroundStyle(.white, PeekloPalette.accent)
                            .padding(9)
                            .accessibilityHidden(true)
                    }
                }
                .shadow(color: .black.opacity(hovered ? 0.14 : 0.085), radius: hovered ? 13 : 9, x: 0, y: hovered ? 6 : 3)
                .background {
                    tileShape.fill(.black.opacity(0.01))
                        .overlay(tileShape.stroke(.black.opacity(0.17), lineWidth: 1))
                        .blur(radius: 0.55)
                }
                .rotationEffect(.degrees(hovered && !grouping && !selected && !reduceMotion ? 3.2 : 0))
                .offset(y: (grouping || hovered && !selected) && !reduceMotion ? -3 : 0)
                .contentShape(tileShape)
        }
        .buttonStyle(.plain)
        .focused($focused)
        .accessibilityLabel(textMatch ? shot.title + ", text match" : shot.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: Text("Toggle Selection"), toggleSelection)
        .accessibilityValue(shot.capturedAt.formatted(date: .abbreviated, time: .shortened))
        .help("\(shot.title) · \(shot.capturedAt.formatted(date: .abbreviated, time: .shortened))")
        .overlay {
            if hovered && !grouping {
                HStack(spacing: CaptureThumbnailLayout.buttonGap) {
                    quickAction("Edit", symbol: "pencil") { edit(image) }
                    quickAction("Copy Image", symbol: "document.on.document", action: copyImage)
                    quickAction("Move to Trash", symbol: "trash", destructive: true, action: trash)
                }
                .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .onDrop(of: [GalleryFolderDrop.type],
                delegate: GalleryFolderDrop.Target(targeted: $grouping, accepts: acceptsGroupDrop, receive: group))
        .zIndex(hovered || focused || grouping ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: grouping)
        .onHover { active in withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) { hovered = active } }
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: GalleryTileLocations.self,
                    value: [shot.id: GalleryTileInfo(frame: geo.frame(in: .named("gallery-window")), image: image, version: renderedVersion)])
            }
            .allowsHitTesting(false)
        }
        .task(id: version) {
            if version > 0 && library.preview != nil {
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            }
            let loaded = await library.galleryImage(for: shot.id)
            if !Task.isCancelled {
                rendered = loaded
                renderedVersion = version
            }
        }
    }
}

private struct SetupView: View {
    @ObservedObject var library: LibraryController
    let captureSetup: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showBackup = false
    @AppStorage("windowTransparency") private var transparency = WindowGlass.defaultTransparency
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 11) {
                PeekloMascot(blink: true).frame(width: 36, height: 36)
                Text("Peeklo settings").peekloTitle()
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.glass)
            }
            HStack {
                Label("Capture shortcut  \(library.shortcut)", systemImage: "keyboard").peekloHeadline()
                Spacer()
                Button("Capture Setup…", action: captureSetup).buttonStyle(.glass)
            }
            Divider()
            LoginItemSettings()
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Require redactions before copying or saving", isOn: $library.privacyMode)
                Text("New captures stay off the clipboard until you review them in Markup.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: 12) {
                Label("Window transparency", systemImage: "square.on.square")
                Spacer()
                if reduceTransparency || contrast == .increased {
                    Text("Off in Accessibility").foregroundStyle(.secondary)
                        .help("Reduce Transparency or Increase Contrast is enabled in macOS.")
                } else {
                    Slider(value: $transparency, in: WindowGlass.range, step: 0.05)
                        .frame(width: 146)
                        .accessibilityLabel("Window transparency")
                        .accessibilityValue(transparency.formatted(.percent))
                    Text(transparency.formatted(.percent)).monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
            }
            Divider()
            HStack {
                Label("Data & Backup", systemImage: "externaldrive.badge.timemachine").font(.system(size: 12, weight: .medium))
                Spacer()
                Button("Manage…") { showBackup = true }.buttonStyle(.glass)
            }
        }
        .padding(25)
        .frame(width: 500)
        .sheet(isPresented: $showBackup) { BackupSettings(library: library) }
    }

}
