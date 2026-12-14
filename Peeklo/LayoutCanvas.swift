import SwiftUI

struct LayoutCanvas: View {
    let items: [PresentationImage]
    let layout: PresentationLayout
    let style: PresentationStyle
    let marks: [ImageMark]
    let markupSession: InlineMarkupSession?
    let arrangement: PresentationLayout.Arrangement
    let spans: [UUID: Int]
    @Binding var selected: UUID?
    let canEdit: Bool
    let title: (UUID) -> String
    let move: (UUID, Int) -> Void
    let resize: (UUID, Int) -> Void
    let remove: (UUID) -> Void

    @State private var drag: MoveDrag?
    @State private var resizing: ResizeDrag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let coordinateSpace = "layout-canvas"
    private var maximumSpan: Int { PresentationLayout.maximumSpan(for: arrangement, count: items.count) }

    private struct MoveDrag {
        let id: UUID
        var offset: CGSize
        var target: Int?
    }

    private struct ResizeDrag {
        let id: UUID
        let span: Int
        let stride: CGFloat
        let zoom: CGFloat
        let aspect: CGFloat
    }

    var body: some View {
        GeometryReader { geometry in
            if layout.size.width > 0, layout.size.height > 0 {
                let drawing = MarkupRender.Drawing(marks, size: layout.size)
                let bounds = drawing.bounds
                let zoom = max(0, min(geometry.size.width / bounds.width, geometry.size.height / bounds.height))
                let size = CGSize(width: layout.size.width * zoom, height: layout.size.height * zoom)
                let imageFrame = CGRect(x: geometry.size.width / 2 - bounds.midX * zoom,
                                        y: geometry.size.height / 2 - bounds.midY * zoom,
                                        width: size.width, height: size.height)
                ZStack {
                    ZStack {
                        Color(cgColor: style.color).contentShape(.rect)
                            .onTapGesture { selected = nil }
                        if let wallpaper = style.wallpaper {
                            Image(decorative: wallpaper, scale: 1).resizable().interpolation(.high).scaledToFill()
                                .frame(width: size.width, height: size.height)
                                .clipped()
                                .allowsHitTesting(false)
                        }
                        ForEach(items.indices, id: \.self) { index in
                            tile(index, zoom: zoom)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .position(x: imageFrame.midX, y: imageFrame.midY)
                    if let markupSession, zoom > 0 {
                        InlineMarkupCanvas(session: markupSession, imageFrame: imageFrame, imageSize: layout.size)
                    } else if !marks.isEmpty, zoom > 0 {
                        Canvas { context, _ in
                            context.withCGContext { drawing.draw(in: $0, imageFrame: imageFrame) }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
        .coordinateSpace(name: coordinateSpace)
        .accessibilityLabel("Layout preview")
        .onChange(of: canEdit) { _, editing in
            if !editing { drag = nil; resizing = nil }
        }
    }

    private func tile(_ index: Int, zoom: CGFloat) -> some View {
        let item = items[index]
        let id = item.source.id
        let frame = layout.frames[index]
        let active = canEdit && selected == id
        let moving = drag?.id == id
        let shape = RoundedRectangle(cornerRadius: style.radius(for: frame) * zoom)
        let width = frame.width * zoom
        let height = frame.height * zoom
        return ZStack {
            Image(decorative: item.image, scale: 1).resizable().interpolation(.high)
                .frame(width: width, height: height)
                .clipShape(shape)
                .shadow(color: .black.opacity(style.shadowOpacity), radius: 14 * zoom, y: 5 * zoom)
                .contentShape(shape)
                .onTapGesture { if canEdit { selected = id } }
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(coordinateSpace))
                    .onChanged { moveDrag(id, index: index, offset: $0.translation, zoom: zoom) }
                    .onEnded { _ in finishMove(id) })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title(id))
                .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { if canEdit { selected = id } }
                .accessibilityAction(named: Text("Move Earlier")) { moveBy(id, index: index, offset: -1) }
                .accessibilityAction(named: Text("Move Later")) { moveBy(id, index: index, offset: 1) }
                .accessibilityAdjustableAction { direction in
                    guard canEdit, items.count > 1 else { return }
                    switch direction {
                    case .increment: resizeBy(id, offset: 1)
                    case .decrement: resizeBy(id, offset: -1)
                    @unknown default: break
                    }
                }
            if active || (drag?.target == index && !moving) {
                shape.strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .topTrailing) {
            if active && items.count > 1 && width >= 30 && height >= 24 && !moving {
                Button { remove(id) } label: { handle("xmark") }
                    .buttonStyle(.plain)
                    .padding(3)
                    .accessibilityLabel("Remove \(title(id))")
                    .help("Remove from Layout")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if active && items.count > 1 && width >= 30 && height >= 50 && !moving {
                handle("arrow.up.left.and.arrow.down.right")
                    .padding(3)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(coordinateSpace))
                        .onChanged { resizeDrag(id, frame: frame, offset: $0.translation, zoom: zoom) }
                        .onEnded { _ in resizing = nil })
                    .accessibilityHidden(true)
                    .help("Drag to Resize")
            }
        }
        .position(x: frame.midX * zoom, y: frame.midY * zoom)
        .offset(moving ? drag?.offset ?? .zero : .zero)
        .zIndex(moving ? 2 : active ? 1 : 0)
    }

    private func handle(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 22, height: 22)
            .background(.regularMaterial, in: .circle)
            .contentShape(.circle)
    }

    private func moveDrag(_ id: UUID, index: Int, offset: CGSize, zoom: CGFloat) {
        guard canEdit, items.count > 1, zoom > 0, resizing == nil else { return }
        selected = id
        let frame = layout.frames[index]
        let point = CGPoint(x: frame.midX + offset.width / zoom, y: frame.midY + offset.height / zoom)
        let target = layout.frames.firstIndex { $0.contains(point) } ?? layout.frames.indices.min {
            distanceSquared(point, from: layout.frames[$0]) < distanceSquared(point, from: layout.frames[$1])
        }
        drag = MoveDrag(id: id, offset: offset, target: target)
    }

    private func finishMove(_ id: UUID) {
        guard let drag, drag.id == id else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
            self.drag = nil
            if let target = drag.target { move(id, target) }
        }
    }

    private func moveBy(_ id: UUID, index: Int, offset: Int) {
        guard canEdit, items.indices.contains(index + offset) else { return }
        selected = id
        move(id, index + offset)
    }

    private func resizeDrag(_ id: UUID, frame: CGRect, offset: CGSize, zoom: CGFloat) {
        guard canEdit, zoom > 0, frame.width > 0, drag == nil else { return }
        if resizing?.id != id {
            let span = min(spans[id] ?? 2, maximumSpan)
            let stride = arrangement == .grid ? PresentationLayout.gridStride : frame.width / CGFloat(span)
            resizing = ResizeDrag(id: id, span: span, stride: stride, zoom: zoom, aspect: frame.height / frame.width)
        }
        guard let resizing else { return }
        let projected = (offset.width + resizing.aspect * offset.height) / (1 + resizing.aspect * resizing.aspect)
        let span = CGFloat(resizing.span) + projected / (resizing.stride * resizing.zoom)
        resize(id, Int(min(max(span.rounded(), 1), CGFloat(maximumSpan))))
    }

    private func resizeBy(_ id: UUID, offset: Int) {
        selected = id
        let span = min(spans[id] ?? 2, maximumSpan)
        resize(id, min(max(span + offset, 1), maximumSpan))
    }

    private func distanceSquared(_ point: CGPoint, from rect: CGRect) -> CGFloat {
        let dx = point.x - rect.midX
        let dy = point.y - rect.midY
        return dx * dx + dy * dy
    }
}
