import Foundation

enum WindowToolbarLayout {
    static let topInset: CGFloat = 40
    static let sideInset: CGFloat = 20
    static let groupSpacing: CGFloat = 8
    static let controlSpacing: CGFloat = 2
    static let iconEdgeInset: CGFloat = 4
    static let labelInset: CGFloat = 12
    static let labelSpacing: CGFloat = 6
    static let iconSize: CGFloat = 15
    static let controlSize: CGFloat = 34
    static let titleSize: CGFloat = 24
    static let glassInset: CGFloat = 2
    static let searchPadding: CGFloat = 18
    static let searchSpacing: CGFloat = 12
    static let searchIconWidth: CGFloat = 20
    static let searchClearWidth: CGFloat = 28
    static let height = controlSize + 2 * glassInset
    static let bottom = topInset + height

    static func searchWidth(for width: CGFloat) -> CGFloat {
        max(0, min(540, width - 2 * sideInset))
    }
}
