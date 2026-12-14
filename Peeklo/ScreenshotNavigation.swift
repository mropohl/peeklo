import Foundation

enum ScreenshotNavigation: Int {
    case previous = -1
    case next = 1

    func neighbor(of id: UUID, in order: [UUID]) -> UUID? {
        guard let index = order.firstIndex(of: id) else { return nil }
        let neighbor = index + rawValue
        return order.indices.contains(neighbor) ? order[neighbor] : nil
    }
}
