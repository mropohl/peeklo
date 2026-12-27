import Foundation

struct EditColor: Codable, Equatable, Sendable {
    var red: Double = 0.94
    var green: Double = 0.93
    var blue: Double = 0.97
    var opacity: Double = 1

    static let defaultInk = Self(red: 1, green: 0.26, blue: 0.19)

    var hex: String {
        let bytes = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }

    static func parse(_ input: String, opacity: Double = 1) -> Self? {
        var digits = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.first == "#" { digits.removeFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = Int(digits, radix: 16) else { return nil }
        return Self(red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
                    blue: Double(value & 255) / 255, opacity: opacity)
    }

    var needsDarkText: Bool {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return linear(red) * 0.2126 + linear(green) * 0.7152 + linear(blue) * 0.0722 > 0.179
    }
}

struct ImageMark: Codable, Equatable, Identifiable, Sendable {
    enum Tool: String, Codable, CaseIterable, Identifiable, Sendable {
        case arrow, line, rectangle, oval, pen, text, highlight, redact
        var id: Self { self }
        var label: String { rawValue.capitalized }
        var hint: String {
            switch self {
            case .arrow: "Drag toward the point you want to call out."
            case .line: "Drag to draw a straight line."
            case .rectangle: "Drag to outline a rectangular area."
            case .oval: "Drag to draw an oval around a detail."
            case .pen: "Drag to draw a freehand stroke."
            case .text: "Type a label, then click to place it."
            case .highlight: "Drag a translucent box over an area. Text stays visible."
            case .redact: "Drag a solid box to hide information in the exported image."
            }
        }
    }

    var id = UUID()
    let tool: Tool
    let start: CGPoint
    let end: CGPoint
    var text = ""
    var extendsCanvas: Bool? = nil
    var points: [CGPoint]? = nil
    var color: EditColor? = nil

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    var redactsImage: Bool {
        tool == .redact && !rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)).isEmpty
    }

    static func redaction(_ rect: CGRect) -> Self {
        func bound(_ value: CGFloat) -> CGFloat { value.isFinite ? min(1, max(0, value)) : 0 }
        return Self(tool: .redact, start: CGPoint(x: bound(rect.minX), y: bound(rect.minY)),
                    end: CGPoint(x: bound(rect.maxX), y: bound(rect.maxY)))
    }
}

struct CaptureText: Equatable, Identifiable, Sendable {
    struct Word: Equatable, Sendable { let text: String; let frame: CGRect }
    let id: Int
    let text: String
    let frame: CGRect
    let words: [Word]
}

struct BugDraft: Codable, Equatable, Sendable {
    var title = ""
    var observed = ""
    var expected = ""
    var steps = ""

    var markdown: String {
        let heading = title.split(whereSeparator: \.isNewline).joined(separator: " ")
        return "# \(heading.isEmpty ? "Bug report" : heading)\n\n## Observed\n\(observed)\n\n## Expected\n\(expected)\n\n## Steps to reproduce\n\(steps)\n"
    }
}

enum ScreenshotCSV {
    private struct Cell {
        var text: String
        let x: CGFloat
    }
    static func table(_ lines: [CaptureText], aspectRatio: CGFloat) -> String {
        let sorted = lines.sorted { $0.frame.midY < $1.frame.midY }
        var rows: [[CaptureText]] = []
        for line in sorted {
            if let first = rows.last?.first,
               abs(line.frame.midY - first.frame.midY) < max(line.frame.height, first.frame.height) * 0.55 {
                rows[rows.count - 1].append(line)
            } else { rows.append([line]) }
        }
        let cells = rows.map { row -> [Cell] in
            let words = row.flatMap { line in
                line.words.isEmpty ? [CaptureText.Word(text: line.text, frame: line.frame)] : line.words
            }.sorted { $0.frame.minX < $1.frame.minX }
            var cells: [Cell] = []
            let cellGap = max(0.009, (row.map(\.frame.height).min() ?? 0.014) * 0.85 / max(0.25, aspectRatio))
            var end: CGFloat?
            for word in words {
                if let end, word.frame.minX - end < cellGap, !cells.isEmpty {
                    cells[cells.count - 1].text += " " + word.text
                } else { cells.append(Cell(text: word.text, x: word.frame.minX)) }
                end = word.frame.maxX
            }
            return cells
        }
        guard let reference = cells.max(by: { $0.count < $1.count }) else { return "" }
        return encode(cells.map { row in
            if row.count == reference.count { return row.map(\.text) }
            var result = Array(repeating: "", count: reference.count)
            var start = 0
            for (offset, cell) in row.enumerated() {
                let last = reference.count - (row.count - offset)
                let i = (start...last).min { abs(reference[$0].x - cell.x) < abs(reference[$1].x - cell.x) } ?? start
                result[i] = cell.text
                start = i + 1
            }
            return result
        })
    }

    static func receipt(_ lines: [CaptureText]) -> String {
        let strings = lines.map(\.text)
        let vendor = strings.first(where: { $0.range(of: #"[A-Za-z]{2,}"#, options: .regularExpression) != nil }) ?? ""
        let datePattern = #"\b(?:[12]\d{3}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}|(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:tember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\s+\d{1,2},?\s+\d{4})\b"#
        let date = strings.compactMap { text in text.range(of: datePattern, options: [.regularExpression, .caseInsensitive]).map { String(text[$0]) } }.first ?? ""
        let amount = #"(?:[$€£¥]\s*)?\d+(?:[.,]\d{3})*[.,]\d{2}\b"#
        let totals = strings.enumerated().filter { _, row in
            row.range(of: #"\b(?:grand\s+total|total\s+(?:paid|due)|amount\s+due|total)\b"#, options: [.regularExpression, .caseInsensitive]) != nil &&
            row.range(of: #"\b(?:sub\s*total|tax\s+total|total\s+tax|total\s+savings)\b"#, options: [.regularExpression, .caseInsensitive]) == nil
        }
        let values = totals.compactMap { index, row -> String? in
            if let range = row.range(of: amount, options: .regularExpression) { return String(row[range]) }
            guard index + 1 < strings.count else { return nil }
            let next = strings[index + 1].trimmingCharacters(in: .whitespaces)
            return next.range(of: "^" + amount + "$", options: .regularExpression) != nil ? next : nil
        }
        let distinct = Set(values)
        return encode([["Merchant", "Date (as shown)", "Total (as shown)"], [vendor, date, distinct.count == 1 ? values[0] : ""]])
    }

    static func encode(_ rows: [[String]]) -> String {
        guard !rows.isEmpty else { return "" }
        return rows.map { row in
            row.map { value in
                // Treat content extracted from a screenshot as data when opened in a spreadsheet.
                let first = value.drop(while: \.isWhitespace).first
                let safe = first.map { "=+-@".contains($0) } == true ? "'" + value : value
                return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",")
        }.joined(separator: "\r\n") + "\r\n"
    }
}

enum ScreenshotLink {
    static func open(_ id: UUID) -> URL {
        URL(string: "peeklo://screenshot/\(id.uuidString)")!
    }

    static func id(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == "peeklo", url.host?.lowercased() == "screenshot", url.pathComponents.count == 2 else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}

// Earlier libraries can still contain these records. Keep them when saving other edits.
struct CalendarSuggestion: Codable, Equatable, Sendable {
    let title: String
    let start: String
    let end: String
    let location: String

}

struct EmailSuggestion: Codable, Equatable, Sendable {
    let subject: String
    let body: String
}

// Crops use the original screenshot's top-left coordinate space, like markup.
enum ScreenshotCrop {
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)

    static func pixels(_ crop: CGRect, size: CGSize) -> CGRect {
        let rect = crop.intersection(full)
        guard !rect.isEmpty else { return .zero }
        let x = min(size.width - 1, (rect.minX * size.width).rounded())
        let y = min(size.height - 1, (rect.minY * size.height).rounded())
        // Round the dimensions once so moving across a half pixel cannot change a preset's ratio.
        let width = max(1, (rect.width * size.width).rounded())
        let height = max(1, (rect.height * size.height).rounded())
        return CGRect(x: min(x, size.width - width), y: min(y, size.height - height), width: width, height: height)
    }

    enum Ratio: String, CaseIterable {
        case free = "Freeform", original = "Original", square = "1:1"
        case standard = "4:3", photo = "3:2", wide = "16:9"
        case portrait = "4:5", vertical = "3:4", tall = "2:3", story = "9:16"

        // Smallest integer pixel block for exact preset exports.
        var block: CGSize? {
            switch self {
            case .free, .original: nil
            case .square: CGSize(width: 1, height: 1)
            case .standard: CGSize(width: 4, height: 3)
            case .photo: CGSize(width: 3, height: 2)
            case .wide: CGSize(width: 16, height: 9)
            case .portrait: CGSize(width: 4, height: 5)
            case .vertical: CGSize(width: 3, height: 4)
            case .tall: CGSize(width: 2, height: 3)
            case .story: CGSize(width: 9, height: 16)
            }
        }

        func fit(_ rect: CGRect, pixels: CGSize) -> CGRect {
            guard self != .free, pixels.width > 0, pixels.height > 0 else { return rect }
            let unit = block ?? pixels
            let w = unit.width / pixels.width
            let h = unit.height / pixels.height
            let limit = min(pixels.width / unit.width, pixels.height / unit.height)
            // Preserve the selected area and focal point when switching orientations.
            var count = min(limit, sqrt(rect.width * rect.height / (w * h)))
            if block != nil && limit >= 1 { count = min(floor(limit), max(1, count.rounded())) }
            let width = min(1, w * count)
            let height = min(1, h * count)
            return CGRect(x: min(1 - width, max(0, rect.midX - width / 2)),
                          y: min(1 - height, max(0, rect.midY - height / 2)), width: width, height: height)
        }
    }

    static func adjust(_ start: CGRect, x: Int, y: Int, delta: CGSize, frame: CGSize,
                       locked: Bool = false, pixelStep: CGFloat? = nil) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return start }
        let dx = delta.width / frame.width
        let dy = delta.height / frame.height
        if x == 0 && y == 0 {
            return CGRect(x: min(1 - start.width, max(0, start.minX + dx)),
                          y: min(1 - start.height, max(0, start.minY + dy)),
                          width: start.width, height: start.height)
        }
        if locked && start.width > 0 && start.height > 0 {
            // Project the drag onto the active handle's path. Corners pin the
            // opposite corner, while edge handles expand around the midpoint.
            let vx = CGFloat(x) * start.width * frame.width
            let vy = CGFloat(y) * start.height * frame.height
            let scale = 1 + (delta.width * vx + delta.height * vy) / (vx * vx + vy * vy)
            let anchorX = start.midX - CGFloat(x) * start.width / 2
            let anchorY = start.midY - CGFloat(y) * start.height / 2
            let roomX = x == 0 ? 2 * min(anchorX, 1 - anchorX) : (x < 0 ? anchorX : 1 - anchorX)
            let roomY = y == 0 ? 2 * min(anchorY, 1 - anchorY) : (y < 0 ? anchorY : 1 - anchorY)
            let limit = min(roomX / start.width, roomY / start.height)
            let minimum = min(1, max(36 / (start.width * frame.width), 36 / (start.height * frame.height)))
            var factor = min(limit, max(minimum, scale))
            if let step = pixelStep, step > 0, step <= 1 {
                let blocks = min(floor(limit / step + 1e-8), max(1, (factor / step).rounded()))
                factor = blocks * step
            }
            let width = min(1, factor * start.width)
            let height = min(1, factor * start.height)
            return CGRect(x: min(1 - width, max(0, anchorX - CGFloat(1 - x) * width / 2)),
                          y: min(1 - height, max(0, anchorY - CGFloat(1 - y) * height / 2)),
                          width: width, height: height)
        }
        let w = min(start.width, 36 / frame.width)
        let h = min(start.height, 36 / frame.height)
        let left = x < 0 ? max(0, min(start.maxX - w, start.minX + dx)) : start.minX
        let right = x > 0 ? min(1, max(start.minX + w, start.maxX + dx)) : start.maxX
        let top = y < 0 ? max(0, min(start.maxY - h, start.minY + dy)) : start.minY
        let bottom = y > 0 ? min(1, max(start.minY + h, start.maxY + dy)) : start.maxY
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
