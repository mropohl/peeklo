import Foundation

struct PresentationLayout: Sendable {
    enum Arrangement: String, Codable, CaseIterable, Identifiable, Sendable {
        case row = "Row"
        case column = "Column"
        case grid = "Masonry"
        var id: Self { self }
    }

    private static let gap: CGFloat = 24
    private static let trackWidth: CGFloat = 144
    static var gridStride: CGFloat { trackWidth + gap }

    let size: CGSize
    let frames: [CGRect]
    private let sourceScale: CGFloat

    init(images: [CGSize], arrangement: Arrangement, padding: CGFloat, spans: [Int] = []) {
        guard !images.isEmpty, images.allSatisfy({ $0.width > 0 && $0.height > 0 }) else {
            size = .zero
            frames = []
            sourceScale = 1
            return
        }
        let spanLimits = 1...Self.maximumSpan(for: arrangement, count: images.count)
        let spans = images.indices.map { index in
            min(max(spans.indices.contains(index) ? spans[index] : 2, spanLimits.lowerBound), spanLimits.upperBound)
        }
        if arrangement == .grid && images.count > 1 {
            frames = Self.masonry(images: images, spans: spans, tracks: spanLimits.upperBound, padding: padding)
        } else {
            let longest = images.map { max($0.width, $0.height) }.max() ?? 1
            let scale = min(1, 600 / longest)
            let sizes = zip(images, spans).map { image, span in
                CGSize(width: image.width * scale * CGFloat(span) / 2,
                       height: image.height * scale * CGFloat(span) / 2)
            }
            frames = Self.line(sizes: sizes, horizontal: arrangement != .column, padding: padding)
        }
        let occupied = frames.reduce(CGRect.null) { $0.union($1) }
        size = CGSize(width: occupied.maxX + padding, height: occupied.maxY + padding)
        sourceScale = min(1, zip(frames, images).map { $0.width / $1.width }.min() ?? 1)
    }

    static func maximumSpan(for arrangement: Arrangement, count: Int) -> Int {
        arrangement == .grid && count > 1 ? (count < 5 ? 4 : 6) : 6
    }

    private static func line(sizes: [CGSize], horizontal: Bool, padding: CGFloat) -> [CGRect] {
        let across = sizes.map { horizontal ? $0.height : $0.width }.max() ?? 0
        var cursor = padding
        return sizes.map { tile in
            let cross = padding + (across - (horizontal ? tile.height : tile.width)) / 2
            let origin = horizontal ? CGPoint(x: cursor, y: cross) : CGPoint(x: cross, y: cursor)
            cursor += (horizontal ? tile.width : tile.height) + gap
            return CGRect(origin: origin, size: tile)
        }
    }

    private static func masonry(images: [CGSize], spans: [Int], tracks: Int, padding: CGFloat) -> [CGRect] {
        var bottoms = Array(repeating: padding, count: tracks)
        return zip(images, spans).map { image, span in
            let lanes = (0...(tracks - span)).map { start in
                (start: start, top: bottoms[start..<(start + span)].max() ?? padding)
            }
            let lane = lanes.min { $0.top < $1.top } ?? (start: 0, top: padding)
            let width = CGFloat(span) * gridStride - gap
            let tile = CGRect(x: padding + CGFloat(lane.start) * gridStride, y: lane.top,
                              width: width, height: width * image.height / image.width)
            for track in lane.start..<(lane.start + span) { bottoms[track] = tile.maxY + gap }
            return tile
        }
    }

    var exportSize: CGSize {
        let longest = max(size.width, size.height)
        guard longest > 0 else { return .zero }
        let scale = min(max(2, 1 / sourceScale), 4096 / longest)
        return CGSize(width: max(1, (size.width * scale).rounded(.up)),
                      height: max(1, (size.height * scale).rounded(.up)))
    }
}
