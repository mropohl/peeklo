import SwiftUI

extension EditColor {
    var display: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity) }
}

struct EditorColorPicker: View {
    let title: String
    @Binding var selection: EditColor
    var supportsOpacity = false
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            EditorSelectorLabel(title: title) {
                Circle().fill(selection.display)
                    .overlay { Circle().strokeBorder(.primary.opacity(0.22)) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(selection.hex)
        .help("Choose \(title.lowercased())  \(selection.hex)")
        .popover(isPresented: $showing, arrowEdge: .leading) {
            ColorPalette(title: title, initial: selection, supportsOpacity: supportsOpacity) { value in
                selection = value
                showing = false
            }
        }
    }
}

private struct ColorPalette: View {
    let title: String
    let supportsOpacity: Bool
    let apply: (EditColor) -> Void
    @State private var hue: Double
    @State private var saturation: Double
    @State private var brightness: Double
    @State private var opacity: Double
    @State private var hex: String
    @Environment(\.dismiss) private var dismiss

    private static let colors = [
        "FFFFFF","D8E7FA","97B3D9","53627B","252B36","000000",
        "FF4230","FF8929","FFD633","34BA70","1686FF","9357EC",
        "ED458B","FFBCA8","FFF0AC","A2EACD","77CAFA","C7B8FF"
    ].compactMap { EditColor.parse($0) }

    init(title: String, initial: EditColor, supportsOpacity: Bool, apply: @escaping (EditColor) -> Void) {
        self.title = title
        self.supportsOpacity = supportsOpacity
        self.apply = apply
        let rgb = NSColor(srgbRed: initial.red, green: initial.green, blue: initial.blue, alpha: 1)
        _hue = State(initialValue: rgb.hueComponent)
        _saturation = State(initialValue: rgb.saturationComponent)
        _brightness = State(initialValue: rgb.brightnessComponent)
        _opacity = State(initialValue: supportsOpacity ? initial.opacity : 1)
        _hex = State(initialValue: initial.hex)
    }

    private var custom: EditColor? { EditColor.parse(hex, opacity: opacity) }

    private func updateHex() {
        guard let rgb = NSColor(Color(hue: hue, saturation: saturation, brightness: brightness))
            .usingColorSpace(.sRGB) else { return }
        hex = EditColor(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent).hex
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).peekloHeadline()
                Spacer()
                Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
                ForEach(Self.colors, id: \.hex) { sample in
                    Button {
                        var color = sample
                        color.opacity = opacity
                        apply(color)
                    } label: {
                        Circle().fill(sample.display).frame(width: 28, height: 28)
                            .overlay { Circle().strokeBorder(.primary.opacity(0.16)) }
                            .overlay {
                                if sample.hex == custom?.hex {
                                    Image(systemName: "checkmark").font(.caption.bold())
                                        .foregroundStyle(sample.needsDarkText ? .black : .white)
                                }
                            }
                    }
                    .buttonStyle(.plain).accessibilityLabel(sample.hex).help(sample.hex)
                }
            }
            Divider()
            spectrum
            if supportsOpacity {
                HStack {
                    Text("Opacity")
                    Slider(value: $opacity).labelsHidden().accessibilityLabel("Opacity")
                    Text(opacity.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                }.font(.callout)
            }
            HStack {
                RoundedRectangle(cornerRadius: 6).fill(custom?.display ?? .clear)
                    .frame(width: 26, height: 26).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.18)) }
                TextField("#RRGGBB", text: $hex).font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder).accessibilityLabel("Hex color")
                    .onSubmit { if let custom { apply(custom) } }
                Button("Apply") { if let custom { apply(custom) } }.disabled(custom == nil).buttonStyle(.glassProminent)
            }
        }
        .padding(16).frame(width: 264)
    }

    private var spectrum: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                ZStack {
                    Color(hue: hue, saturation: 1, brightness: 1)
                    LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                }
                .clipShape(.rect(cornerRadius: 9))
                .overlay {
                    marker.position(x: saturation * proxy.size.width, y: (1 - brightness) * proxy.size.height)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged {
                    saturation = min(1, max(0, $0.location.x / proxy.size.width))
                    brightness = min(1, max(0, 1 - $0.location.y / proxy.size.height))
                    updateHex()
                })
                .accessibilityRepresentation {
                    Slider(value: $saturation) { Text("Saturation") }.onChange(of: saturation) { updateHex() }
                    Slider(value: $brightness) { Text("Brightness") }.onChange(of: brightness) { updateHex() }
                }
            }.frame(height: 102)
            GeometryReader { proxy in
                LinearGradient(colors: (0...12).map { Color(hue: Double($0)/12, saturation: 1, brightness: 1) },
                               startPoint: .leading, endPoint: .trailing)
                    .clipShape(.capsule)
                    .overlay { marker.position(x: hue * proxy.size.width, y: proxy.size.height / 2) }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged {
                        hue = min(1, max(0, $0.location.x / proxy.size.width))
                        updateHex()
                    })
                    .accessibilityRepresentation {
                        Slider(value: $hue) { Text("Hue") }.onChange(of: hue) { updateHex() }
                    }
            }.frame(height: 14)
        }.padding(.horizontal, 4)
    }

    private var marker: some View {
        Circle().stroke(.white, lineWidth: 2).frame(width: 13, height: 13)
            .shadow(color: .black.opacity(0.8), radius: 2).allowsHitTesting(false)
    }
}
