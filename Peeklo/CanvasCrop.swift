import SwiftUI

struct CanvasCrop: View {
    let imageFrame: CGRect
    let pixels: CGSize
    let cancel: () -> Void
    let apply: (CGRect?) -> Void
    @State private var selection: CGRect
    @State private var origin: CGRect?
    @State private var ratio = ScreenshotCrop.Ratio.free
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(imageFrame: CGRect, pixels: CGSize, crop: CGRect?, cancel: @escaping () -> Void,
         apply: @escaping (CGRect?) -> Void) {
        self.imageFrame = imageFrame
        self.pixels = pixels
        self.cancel = cancel
        self.apply = apply
        _selection = State(initialValue: crop ?? ScreenshotCrop.full)
    }

    private var box: CGRect {
        MarkupRender.scaled(selection, to: imageFrame.size)
            .offsetBy(dx: imageFrame.minX, dy: imageFrame.minY)
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                var shade = Path(CGRect(origin: .zero, size: size))
                shade.addRect(box)
                context.fill(shade, with: .color(.black.opacity(0.48)), style: FillStyle(eoFill: true))
                var guides = Path()
                for fraction in [1.0 / 3, 2.0 / 3] {
                    let x = box.minX + fraction * box.width
                    let y = box.minY + fraction * box.height
                    guides.move(to: CGPoint(x: x, y: box.minY))
                    guides.addLine(to: CGPoint(x: x, y: box.maxY))
                    guides.move(to: CGPoint(x: box.minX, y: y))
                    guides.addLine(to: CGPoint(x: box.maxX, y: y))
                }
                context.stroke(guides, with: .color(.white.opacity(0.52)), lineWidth: 0.75)
                context.stroke(Path(box), with: .color(.white), lineWidth: 1.5)
            }
            .allowsHitTesting(false)
            Rectangle().fill(.clear).contentShape(.rect)
                .frame(width: box.width, height: box.height)
                .position(x: box.midX, y: box.midY)
                .gesture(drag(x: 0, y: 0))
                .accessibilityLabel("Move crop")
            ForEach(0..<9, id: \.self) { index in
                let x = index % 3 - 1
                let y = index / 3 - 1
                if index != 4 {
                    Circle().fill(.white)
                        .overlay(Circle().strokeBorder(.black.opacity(0.35)))
                        .frame(width: 11, height: 11)
                        .shadow(radius: 2)
                        .frame(width: 24, height: 24)
                        .contentShape(.rect)
                        .position(x: box.midX + CGFloat(x) * box.width / 2,
                                  y: box.midY + CGFloat(y) * box.height / 2)
                        .gesture(drag(x: x, y: y))
                        .accessibilityLabel("Resize crop")
                }
            }
            VStack {
                let size = ScreenshotCrop.pixels(selection, size: pixels)
                HStack(spacing: 8) {
                    ratioMenu
                    Text("\(Int(size.width)) × \(Int(size.height))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.5), in: .capsule)
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, 6)
                Spacer()
                HStack(spacing: 6) {
                    Button { ratio = .free; selection = ScreenshotCrop.full } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .accessibilityLabel("Restore full image").help("Restore full image")
                    Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                    Button("Apply") { apply(selection == ScreenshotCrop.full ? nil : selection) }
                        .keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(.vertical, 9)
        }
        .clipShape(.rect(cornerRadius: 16))
    }

    private var ratioMenu: some View {
        Menu {
            ForEach(ScreenshotCrop.Ratio.allCases, id: \.self) { preset in
                if preset == .square || preset == .portrait { Divider() }
                Button {
                    ratio = preset
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) {
                        selection = preset.fit(selection, pixels: pixels)
                    }
                } label: {
                    if ratio == preset { Label(preset.rawValue, systemImage: "checkmark") }
                    else { Text(preset.rawValue) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "aspectratio")
                Text(ratio.rawValue).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9).frame(height: 26)
            .glassEffect(.regular, in: .capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Aspect ratio")
        .accessibilityValue(ratio.rawValue)
        .help("Choose an aspect ratio. Shift-drag locks the current ratio in Freeform.")
    }

    private func drag(x: Int, y: Int) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let start = origin ?? selection
                origin = start
                let locked = ratio != .free || NSEvent.modifierFlags.contains(.shift)
                let step = ratio.block.map { $0.width / (pixels.width * start.width) }
                selection = ScreenshotCrop.adjust(start, x: x, y: y, delta: value.translation,
                                                  frame: imageFrame.size, locked: locked, pixelStep: step)
            }
            .onEnded { _ in origin = nil }
    }
}
