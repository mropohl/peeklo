import AppKit
import SwiftUI

@MainActor
final class InlineMarkupSession: ObservableObject {
    @Published var tool: ImageMark.Tool = .arrow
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
        let mark = ImageMark(tool: tool, start: start, end: end, text: String(label.prefix(120)), extendsCanvas: true)
        guard finished else { current = mark; return }
        current = nil
        if mark.tool == .text {
            if !mark.text.isEmpty { updateMarks(marks + [mark]) }
        } else if mark.tool == .arrow {
            if hypot(mark.start.x - mark.end.x, mark.start.y - mark.end.y) > 0.012 { updateMarks(marks + [mark]) }
        } else if mark.rect.width > 0.004 && mark.rect.height > 0.004 {
            updateMarks(marks + [mark])
        }
    }

    func undo() {
        if !marks.isEmpty { updateMarks(Array(marks.dropLast())) }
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
        let start = ScreenshotDetailLayout.markupPoint(drag.startLocation, in: canvas, imageFrame: imageFrame)
        let end = ScreenshotDetailLayout.markupPoint(drag.location, in: canvas, imageFrame: imageFrame)
        session.drag(from: start, to: end, finished: finished)
    }
}

struct InlineMarkupTools: View {
    @ObservedObject var session: InlineMarkupSession
    var reviewSource: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ScreenshotInspectorCard(title: "Markup") {
                    Picker("Tool", selection: $session.tool) {
                        ForEach(ImageMark.Tool.allCases) { tool in
                            Label(tool.label, systemImage: tool.symbol).tag(tool)
                        }
                    }
                    if session.tool == .text {
                        TextField("Label text", text: $session.label)
                            .textFieldStyle(.roundedBorder)
                            .help("Type a label, then click the canvas")
                    }
                    Button("Undo Last Mark", systemImage: "arrow.uturn.backward") { session.undo() }
                        .buttonStyle(.glass)
                        .disabled(session.marks.isEmpty)
                    if let issue = session.issue {
                        Label(issue, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let reviewSource {
                    Button("Review Original Redactions", action: reviewSource)
                        .buttonStyle(.glass)
                }
            }
        }
        .scrollIndicators(.automatic)
        .defaultScrollAnchor(.top)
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
