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

    private enum Display: String, CaseIterable { case text = "Text", table = "Table CSV", receipt = "Receipt CSV" }
    private var rows: [CaptureText] { lines.filter { selected.contains($0.id) } }
    private var selectedText: String { rows.map(\.text).joined(separator: "\n") }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Extract Text").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 15) {
                ScreenshotCanvas(image: image) { size in
                    ZStack(alignment: .topLeading) {
                        ForEach(lines) { line in
                            let rect = MarkupRender.scaled(line.frame, to: size)
                            Button {
                                if selected.contains(line.id) { selected.remove(line.id) } else { selected.insert(line.id) }
                            } label: {
                                Rectangle().fill(selected.contains(line.id) ? Color.cyan.opacity(0.29) : Color.clear)
                                    .overlay(Rectangle().strokeBorder(Color.cyan.opacity(selected.contains(line.id) ? 0.82 : 0.38), lineWidth: 1))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .frame(width: max(2, rect.width), height: max(4, rect.height))
                            .position(x: rect.midX, y: rect.midY)
                            .accessibilityLabel(line.text)
                            .accessibilityAddTraits(selected.contains(line.id) ? .isSelected : [])
                        }
                    }.frame(width: size.width, height: size.height)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Picker("Format", selection: $display) { ForEach(Display.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden()
                    HStack {
                        Button("Select All") { selected = Set(lines.map(\.id)) }.disabled(lines.isEmpty)
                        Button("Clear") { selected = [] }.disabled(selected.isEmpty)
                        Spacer()
                        Text("\(rows.count) selected").font(.caption).foregroundStyle(.secondary)
                    }
                    if loading {
                        ProgressView("Reading screenshot…").frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if display == .text {
                        ScrollView {
                            Text(selectedText.isEmpty ? "Select text on the image." : selectedText).textSelection(.enabled)
                                .font(.system(size: 13, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }.background(.black.opacity(0.16), in: .rect(cornerRadius: 9))
                    } else {
                        TextEditor(text: $csv).font(.system(size: 12, design: .monospaced)).accessibilityLabel("Editable CSV preview")
                        Text("Check the extracted cells before exporting.").font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(width: 312)
            }.frame(height: 366)
            HStack {
                Text(status ?? "Text recognition runs on your Mac.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if display != .text { Button("Save CSV…", action: save).disabled(csv.isEmpty || rows.isEmpty) }
                Button(display == .text ? "Copy Text" : "Copy CSV") {
                    ClipboardCopy.text(display == .text ? selectedText : csv)
                    status = "Copied."
                }.buttonStyle(.glassProminent).disabled(rows.isEmpty || (display != .text && csv.isEmpty))
            }
        }
        .buttonStyle(.glass)
        .padding(19).frame(width: 780)
        .task {
            do {
                let path = url
                let result = try await Task.detached(priority: .userInitiated) {
                    (ShotFiles.thumbnail(of: path, maxSize: 1_600), try LocalReading.lines(in: path))
                }.value
                image = result.0
                lines = result.1
                selected = Set(lines.map(\.id))
                if lines.isEmpty { status = "No text found." }
            } catch { status = error.localizedDescription }
            loading = false
        }
        .onChange(of: selected) { _, _ in refreshCSV() }
        .onChange(of: display) { _, _ in refreshCSV() }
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
