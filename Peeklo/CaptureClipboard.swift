import AppKit

@MainActor
final class CaptureClipboard {
    private struct Image {
        let id: UUID
        let url: URL
        let data: Data
    }

    private let pasteboard: NSPasteboard
    private var pending: [Image] = []
    private var lastID: UUID?
    private var changeCount: Int?

    init(pasteboard: NSPasteboard? = nil) {
        self.pasteboard = pasteboard ?? .general
    }

    var latestCapture: UUID? { ownsContents ? lastID : nil }

    func append(_ id: UUID, url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let previous = ownsContents ? pending : []
        try publish(previous + [Image(id: id, url: url, data: data)])
    }

    func removePending(_ ids: Set<UUID>) throws {
        guard ownsContents, pending.contains(where: { ids.contains($0.id) }) else { return }
        let remaining = pending.filter { !ids.contains($0.id) }
        if remaining.isEmpty { clear() }
        else { try publish(remaining) }
    }

    private func publish(_ batch: [Image]) throws {
        let items = try batch.map { image in
            let item = NSPasteboardItem()
            // Publish the data up front. Clipboard managers can read it at any time.
            guard item.setData(image.data, forType: .png),
                  item.setString(image.url.absoluteString, forType: .fileURL) else { throw copyError }
            return item
        }

        pasteboard.clearContents()
        guard pasteboard.writeObjects(items) else {
            reset()
            throw copyError
        }
        pending = batch
        lastID = batch.last?.id
        changeCount = pasteboard.changeCount
    }

    func consumePasteShortcut() -> Set<UUID> {
        guard ownsContents else {
            reset()
            return []
        }
        let pasted = Set(pending.map(\.id))
        pending.removeAll()
        // Keep the system clipboard available for another paste.
        return pasted
    }

    func clear() {
        if ownsContents { pasteboard.clearContents() }
        reset()
    }

    private var ownsContents: Bool { changeCount == pasteboard.changeCount }

    private var copyError: PeekloError {
        .service("Peeklo couldn’t add the capture to the clipboard.")
    }

    private func reset() {
        changeCount = nil
        lastID = nil
        pending.removeAll()
    }
}
