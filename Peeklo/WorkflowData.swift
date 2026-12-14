import Foundation

struct ImageMark: Codable, Equatable, Identifiable, Sendable {
    enum Tool: String, Codable, CaseIterable, Identifiable, Sendable {
        case arrow, highlight, text, redact
        var id: Self { self }
        var label: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .arrow: "arrow.up.right"
            case .highlight: "highlighter"
            case .text: "textformat"
            case .redact: "rectangle.fill"
            }
        }
    }

    var id = UUID()
    let tool: Tool
    let start: CGPoint
    let end: CGPoint
    var text = ""
    var extendsCanvas: Bool? = nil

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
