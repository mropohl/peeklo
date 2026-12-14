import Foundation

enum WindowToolbarLayout {
    static let topInset: CGFloat = 40
    static let sideInset: CGFloat = 20
    static let controlSize: CGFloat = 34
    static let titleSize: CGFloat = 24
    static let glassInset: CGFloat = 2
    static let searchPadding: CGFloat = 9
    static let searchSpacing: CGFloat = 8
    static let searchIconWidth: CGFloat = 14
    static let searchClearWidth: CGFloat = 22
    static let height = controlSize + 2 * glassInset
    static let bottom = topInset + height

    static func searchWidth(for width: CGFloat) -> CGFloat {
        min(248, max(132, 132 + (width - 460) / 3))
    }
}
