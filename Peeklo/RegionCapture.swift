import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class RegionCapture {
    struct DisplaySnapshot: Sendable {
        let frame: CGRect
        let image: CGImage

        func crop(_ selection: CGRect) throws -> CGImage {
            // The flipped canvas and CGImage crop both measure down from the top of the display.
            let scaleX = CGFloat(image.width) / frame.width
            let scaleY = CGFloat(image.height) / frame.height
            let pixels = CGRect(x: selection.minX * scaleX, y: selection.minY * scaleY,
                                width: selection.width * scaleX, height: selection.height * scaleY)
            guard let crop = image.cropping(to: pixels) else { throw PeekloError.captureFailed }
            return crop
        }
    }

    struct Selection {
        let image: CGImage
        let displayFrame: CGRect
    }

    private var windows: [CaptureWindow] = []
    private var completion: ((Result<Selection?, Error>) -> Void)?

    func begin(_ snapshots: [DisplaySnapshot], completion: @escaping (Result<Selection?, Error>) -> Void) {
        self.completion = completion
        for snapshot in snapshots {
            let window = CaptureWindow(contentRect: snapshot.frame, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
            window.setFrame(snapshot.frame, display: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
            window.backgroundColor = .black
            window.hasShadow = false
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            let canvas = RegionCanvas(snapshot: snapshot)
            canvas.autoresizingMask = [.width, .height]
            canvas.finish = { [weak self] rect in
                self?.finish(Result { Selection(image: try snapshot.crop(rect), displayFrame: snapshot.frame) })
            }
            window.contentView = canvas
            window.cancel = { [weak self] in self?.finish(.success(nil)) }
            windows.append(window)
            window.orderFrontRegardless()
        }
        if let window = windows.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? windows.first {
            window.makeKey()
        } else {
            finish(.failure(PeekloError.captureFailed))
        }
    }

    private func finish(_ result: Result<Selection?, Error>) {
        guard let completion else { return }
        self.completion = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        completion(result)
    }

    static func save(_ image: CGImage, to url: URL) throws {
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw PeekloError.captureFailed
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw PeekloError.captureFailed }
    }
}

private final class CaptureWindow: NSPanel {
    var cancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { cancel?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancel?() } else { super.keyDown(with: event) }
    }
}

private final class RegionCanvas: NSView {
    var finish: ((CGRect) -> Void)?
    private let desktop: NSImage
    private var origin: CGPoint?
    private var selection = CGRect.null
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(snapshot: RegionCapture.DisplaySnapshot) {
        desktop = NSImage(cgImage: snapshot.image, size: snapshot.frame.size)
        super.init(frame: CGRect(origin: .zero, size: snapshot.frame.size))
    }

    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        desktop.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        let backdrop = CGMutablePath()
        backdrop.addRect(bounds)
        if !selection.isNull { backdrop.addRect(selection) }
        context.addPath(backdrop)
        context.setFillColor(NSColor.black.withAlphaComponent(0.30).cgColor)
        context.fillPath(using: .evenOdd)
        if !selection.isNull {
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.90).cgColor)
            context.setLineWidth(1)
            context.stroke(selection.insetBy(dx: 0.5, dy: 0.5))
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        origin = convert(event.locationInWindow, from: nil)
        selection = .null
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let end = convert(event.locationInWindow, from: nil)
        selection = CGRect(x: min(origin.x, end.x), y: min(origin.y, end.y),
                           width: abs(origin.x - end.x), height: abs(origin.y - end.y)).intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard !selection.isNull, selection.width >= 3, selection.height >= 3 else {
            origin = nil
            selection = .null
            needsDisplay = true
            return
        }
        finish?(selection)
    }
}
