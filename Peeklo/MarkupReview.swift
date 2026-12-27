import AppKit
import SwiftUI

@MainActor
final class InlineMarkupSession: ObservableObject {
    @Published var tool: ImageMark.Tool = .arrow {
        didSet { current = nil }
    }
    @Published var color: EditColor = EditColor.parse(UserDefaults.standard.string(forKey: "markupInk") ?? "") ?? .defaultInk {
        didSet { UserDefaults.standard.set(color.hex, forKey: "markupInk") }
    }
    @Published var label = ""
    @Published private(set) var marks: [ImageMark] = []
    @Published private(set) var current: ImageMark?
    @Published private(set) var issue: String?
    private var save: (([ImageMark]) -> Bool)?

    func begin(marks: [ImageMark], redact: Bool, save: @escaping ([ImageMark]) -> Bool) {
        self.save = save
        self.marks = marks
        tool = redact ? .redact : .arrow
        current = nil
        label = ""
        issue = nil
    }

    func end() {
        current = nil
        save = nil
    }

    func drag(from start: CGPoint, to end: CGPoint, finished: Bool) {
        var mark = ImageMark(tool: tool, start: start, end: end,
                             text: tool == .text ? String(label.prefix(120)) : "", extendsCanvas: true)
        mark.color = color
        if tool == .pen {
            var points = current?.start == start ? current?.points ?? [] : []
            let last = points.last ?? start
            if hypot(last.x - end.x, last.y - end.y) > 0.0005 { points.append(end) }
            mark.points = points
        }
        guard finished else { current = mark; return }
        current = nil
        switch tool {
        case .text: guard !mark.text.isEmpty else { return }
        case .pen: guard mark.points?.isEmpty == false else { return }
        case .arrow, .line: guard hypot(start.x - end.x, start.y - end.y) > 0.006 else { return }
        default: guard mark.rect.width > 0.004 && mark.rect.height > 0.004 else { return }
        }
        updateMarks(marks + [mark])
    }

    func synchronize(_ saved: [ImageMark]) {
        current = nil
        issue = nil
        marks = saved
    }

    @discardableResult
    private func updateMarks(_ updated: [ImageMark]) -> Bool {
        guard updated != marks else { return true }
        guard save?(updated) == true else {
            issue = "The last markup change couldn’t be saved."
            return false
        }
        marks = updated
        issue = nil
        return true
    }
}

struct InlineMarkupCanvas: View {
    @ObservedObject var session: InlineMarkupSession
    let imageFrame: CGRect
    let imageSize: CGSize
    var visibleCrop: CGRect? = nil

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let drawing = MarkupRender.Drawing(session.marks + (session.current.map { [$0] } ?? []), size: imageSize)
            Canvas { context, _ in
                context.withCGContext { drawing.draw(in: $0, imageFrame: imageFrame) }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                dragMark(drag, canvas: size, finished: false)
            }.onEnded { drag in
                dragMark(drag, canvas: size, finished: true)
            })
            .pointerStyle(.image(Image(nsImage: NSCursor.crosshair.image), hotSpot: .center))
            .accessibilityLabel("Markup canvas")

        }
    }

    private func dragMark(_ drag: DragGesture.Value, canvas: CGSize, finished: Bool) {
        if let visibleCrop, !visibleCrop.contains(drag.startLocation) { return }
        let point = visibleCrop.map { rect in
            CGPoint(x: min(rect.maxX, max(rect.minX, drag.location.x)),
                    y: min(rect.maxY, max(rect.minY, drag.location.y)))
        } ?? drag.location
        let start = ScreenshotDetailLayout.markupPoint(drag.startLocation, in: canvas, imageFrame: imageFrame)
        let end = ScreenshotDetailLayout.markupPoint(point, in: canvas, imageFrame: imageFrame)
        session.drag(from: start, to: end, finished: finished)
    }
}

struct InlineMarkupTools: View {
    @ObservedObject var session: InlineMarkupSession
    let drawing: Bool
    let activate: () -> Void
    let crop: (() -> Void)?
    let actions: InspectorActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScreenshotInspectorCard(title: "Markup", actions: actions) {
            EditorColorPicker(title: "Markup Color", selection: $session.color)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(ImageMark.Tool.allCases) { tool in
                    toolButton(tool)
                }
            }
            Button { crop?() } label: {
                Label("Crop", systemImage: "crop")
                    .font(.callout.weight(.medium))
                    .editorControlBackground()
            }
            .buttonStyle(.plain)
            .disabled(crop == nil)
            .keyboardShortcut("c", modifiers: [])
            .help("Crop  C  ·  Shift-drag to keep the current ratio")
            if drawing && session.tool == .text {
                TextField("Label text", text: $session.label)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: session.label) { _, text in
                        if text.count > 120 { session.label = String(text.prefix(120)) }
                    }
            }
            Text(drawing ? session.tool.hint : "Choose a tool to start drawing.").font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let issue = session.issue {
                Label(issue, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: session.tool)
    }

    @ViewBuilder
    private func toolSample(_ tool: ImageMark.Tool) -> some View {
        let ink = session.color.display
        switch tool {
        case .highlight:
            ZStack {
                VStack(spacing: 3) {
                    Capsule().frame(width: 15, height: 1.5)
                    Capsule().frame(width: 12, height: 1.5)
                }.foregroundStyle(.primary)
                Rectangle().fill(ink.opacity(0.46))
                    .overlay { Rectangle().strokeBorder(ink, lineWidth: 1) }
            }.frame(height: 13)
        case .redact:
            Rectangle().fill(ink).frame(height: 12)
                .overlay { Rectangle().strokeBorder(.primary.opacity(0.3), lineWidth: 0.75) }
        case .text:
            Text("Aa").font(.system(size: 10, weight: .bold)).foregroundStyle(ink)
                .frame(width: 19, height: 15).background(session.color.needsDarkText ? Color.black : .white, in: .rect(cornerRadius: 3))
        case .rectangle: Rectangle().strokeBorder(ink, lineWidth: 2).frame(height: 13)
        case .oval: Ellipse().strokeBorder(ink, lineWidth: 2).frame(height: 14)
        case .arrow: Image(systemName: "arrow.up.right").font(.system(size: 15, weight: .bold)).foregroundStyle(ink)
        case .line: Capsule().fill(ink).frame(width: 19, height: 2).rotationEffect(.degrees(-35))
        case .pen: Image(systemName: "scribble").font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
        }
    }

    private func toolButton(_ tool: ImageMark.Tool) -> some View {
        let active = drawing && tool == session.tool
        return Button {
            if !drawing { activate() }
            session.tool = tool
        } label: {
            HStack(spacing: 5) {
                toolSample(tool).frame(width: 19, height: 16)
                    .shadow(color: session.color.needsDarkText ? .black.opacity(0.35) : .white.opacity(0.28), radius: 1)
                    .accessibilityHidden(true)
                Text(tool.label).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(active ? PeekloPalette.accent : Color.primary)
            .editorControlBackground(selected: active)
        }
        .buttonStyle(.plain)
        .help(tool.hint)
        .accessibilityHint(tool.hint)
        .accessibilityLabel(tool.label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ScreenshotCanvas<Content: View>: View {
    let image: CGImage?
    @ViewBuilder let overlay: (CGSize) -> Content

    var body: some View {
        GeometryReader { geometry in
            if let image {
                let scale = min(geometry.size.width / CGFloat(image.width), geometry.size.height / CGFloat(image.height))
                let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: size.width, height: size.height)
                    .overlay { overlay(size) }
                    .clipped()
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            } else {
                ProgressView().position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
        }
        .background(.black.opacity(0.18), in: .rect(cornerRadius: 13))
    }
}
