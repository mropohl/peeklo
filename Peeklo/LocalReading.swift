import CoreGraphics
import Foundation
import Vision

enum LocalReading {
    static func lines(in url: URL) throws -> [CaptureText] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(url: url).perform([request])
        var lines: [CaptureText] = []
        let observations: [VNRecognizedTextObservation] = request.results ?? []
        for (index, observation) in observations.prefix(400).enumerated() {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            var words: [CaptureText.Word] = []
            for range in ranges(#"\S+"#, in: text).prefix(160) {
                if let rectangle = try? candidate.boundingBox(for: range) {
                    words.append(CaptureText.Word(text: String(text[range]), frame: rectangle.boundingBox.topLeft))
                }
            }
            lines.append(CaptureText(id: index, text: text, frame: observation.boundingBox.topLeft, words: words))
        }
        lines.sort { left, right in
            if left.frame.minY == right.frame.minY { return left.frame.minX < right.frame.minX }
            return left.frame.minY < right.frame.minY
        }
        return lines
    }

    private static func ranges(_ expression: String, in text: String) -> [Range<String.Index>] {
        guard let regex = try? NSRegularExpression(pattern: expression) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).compactMap { Range($0.range, in: text) }
    }
}

private extension CGRect {
    var topLeft: CGRect { CGRect(x: minX, y: 1 - maxY, width: width, height: height) }
}
