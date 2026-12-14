import AppKit

final class PeekloAvatarView: NSView {
    private let background: NSImage
    private var blinkStart: TimeInterval?
    private var eyeScale: CGFloat = 1

    init(frame: NSRect, background: NSImage) {
        self.background = background
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    func blink() {
        guard blinkStart == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        blinkStart = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.advanceBlink(timer)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func advanceBlink(_ timer: Timer) {
        guard let blinkStart, window?.isVisible == true,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishBlink(timer)
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - blinkStart
        guard elapsed < CaptureAvatarBlink.duration else {
            finishBlink(timer)
            return
        }
        let scale = CaptureAvatarBlink.eyeScale(at: elapsed)
        if scale != eyeScale {
            eyeScale = scale
            needsDisplay = true
        }
    }

    private func finishBlink(_ timer: Timer) {
        timer.invalidate()
        blinkStart = nil
        eyeScale = 1
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        background.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
        NSColor(srgbRed: 0.99, green: 0.97, blue: 0.92, alpha: 1).setFill()
        let positions: [(x: CGFloat, height: CGFloat)] = [(0.368, 0.253), (0.523, 0.239)]
        let width = bounds.width * 0.108
        for position in positions {
            let height = bounds.height * position.height * eyeScale
            let centerY = bounds.height * (0.36 + position.height / 2)
            let eye = CGRect(x: bounds.width * position.x, y: centerY - height / 2, width: width, height: height)
            let radius = min(width, height) / 2
            NSBezierPath(roundedRect: eye, xRadius: radius, yRadius: radius).fill()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
