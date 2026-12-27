import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExtractReview: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var lines: [CaptureText] = []
    @State private var selected: Set<Int> = []
    @State private var display = Display.text
    @State private var csv = ""
    @State private var loading = true
    @State private var status: String?

    private enum Display: String, CaseIterable { case text = "Text", table = "Table", receipt = "Receipt" }
    private var rows: [CaptureText] { lines.filter { selected.contains($0.id) } }
    private var selectedText: String { rows.map(\.text).joined(separator: "\n") }
    private var output: String { display == .text ? selectedText : csv }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Extract Text").peekloTitle(size: 21)
                Spacer()
                GlassControls {
                    GlassControl(title: "Close", symbol: "xmark", iconOnly: true) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            HStack(spacing: 14) {
                VStack(spacing: 10) {
                    HStack {
                        Text("\(selected.count) of \(lines.count) selected")
                            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        Spacer()
                        Button(selected.count == lines.count && !lines.isEmpty ? "Clear Selection" : "Select All") {
                            selected = selected.count == lines.count ? [] : Set(lines.map(\.id))
                        }
                        .buttonStyle(.borderless).disabled(lines.isEmpty)
                    }
                    .frame(height: 28)
                    source
                }
                VStack(spacing: 10) {
                    Picker("Format", selection: $display) {
                        ForEach(Display.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(height: 28)
                    result
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(.primary.opacity(0.045), in: .rect(cornerRadius: 12))
                        .clipShape(.rect(cornerRadius: 12))
                }
                .frame(width: 310)
            }
            .frame(height: 350)
            HStack(spacing: 10) {
                Label(status ?? "Processed on this Mac using the original image.", systemImage: "lock")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 4)
                if display != .text {
                    Button("Save CSV…", action: save).buttonStyle(.glass).disabled(output.isEmpty || selected.isEmpty)
                }
                Button(display == .text ? "Copy Text" : "Copy CSV", systemImage: "document.on.document") {
                    ClipboardCopy.text(output)
                    status = "Copied."
                }
                .buttonStyle(.glassProminent).disabled(output.isEmpty || selected.isEmpty)
            }
        }
        .padding(20).frame(width: 760)
        .task {
            do {
                let path = url
                let result = try await Task.detached(priority: .userInitiated) {
                    (ShotFiles.thumbnail(of: path, maxSize: 1_600), try LocalReading.lines(in: path))
                }.value
                image = result.0
                lines = result.1
                selected = Set(lines.map(\.id))
            } catch { status = error.localizedDescription }
            loading = false
        }
        .onChange(of: selected) { _, _ in refreshCSV() }
        .onChange(of: display) { _, _ in refreshCSV() }
        .task(id: status) {
            guard status == "Copied." || status == "CSV saved." else { return }
            do { try await Task.sleep(for: .seconds(2)); status = nil } catch {}
        }
    }

    @ViewBuilder private var source: some View {
        if loading {
            ProgressView("Reading screenshot…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let image {
            ScreenshotCanvas(image: image) { size in
                ZStack(alignment: .topLeading) {
                    ForEach(lines) { line in
                        let rect = MarkupRender.scaled(line.frame, to: size)
                        let active = selected.contains(line.id)
                        Button {
                            if active { selected.remove(line.id) } else { selected.insert(line.id) }
                        } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(PeekloPalette.gold.opacity(active ? 0.32 : 0))
                                .strokeBorder(PeekloPalette.accent.opacity(active ? 0.9 : 0.35), lineWidth: 1)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(2, rect.width), height: max(4, rect.height))
                        .position(x: rect.midX, y: rect.midY)
                        .accessibilityLabel(line.text)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.frame(width: size.width, height: size.height)
            }
        } else {
            ContentUnavailableView("Preview Unavailable", systemImage: "photo")
        }
    }

    @ViewBuilder private var result: some View {
        if loading {
            Color.clear
        } else if selected.isEmpty {
            ContentUnavailableView(lines.isEmpty ? "No Text Found" : "Select Lines",
                                   systemImage: "text.viewfinder",
                                   description: Text(lines.isEmpty ? "Try a clearer screenshot." : "Click lines in the screenshot to include them."))
        } else if display == .text {
            ScrollView {
                Text(selectedText).textSelection(.enabled)
                    .font(.body).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: $csv)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("Editable CSV preview")
                Text("Review and edit the CSV before exporting.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
        }
    }

    private func refreshCSV() {
        let aspect = image.map { CGFloat($0.width) / CGFloat($0.height) } ?? 1
        switch display {
        case .text: break
        case .table: csv = ScreenshotCSV.table(rows, aspectRatio: aspect)
        case .receipt: csv = rows.isEmpty ? "" : ScreenshotCSV.receipt(rows)
        }
    }

    private func save() {
        let payload = Data(csv.utf8)
        Task {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.nameFieldStringValue = display == .receipt ? "Receipt.csv" : "Screenshot Table.csv"
            guard await panel.begin() == .OK, let destination = panel.url else { return }
            do { try payload.write(to: destination, options: .atomic); status = "CSV saved." }
            catch { status = error.localizedDescription }
        }
    }
}
