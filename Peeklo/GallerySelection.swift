import Foundation

struct GallerySelection {
    private(set) var ids: Set<UUID> = []
    private(set) var anchor: UUID?

    mutating func click(_ id: UUID, order: [UUID], extending: Bool, toggling: Bool) {
        if extending, let anchor, let start = order.firstIndex(of: anchor), let end = order.firstIndex(of: id) {
            let range = Set(order[min(start, end)...max(start, end)])
            ids = toggling ? ids.union(range) : range
        } else if toggling {
            ids.formSymmetricDifference([id])
            anchor = id
        } else {
            replace(extending ? [id] : [], anchor: id)
        }
    }

    mutating func replace(_ ids: Set<UUID>, anchor: UUID? = nil) {
        self.ids = ids
        self.anchor = anchor
    }
}
