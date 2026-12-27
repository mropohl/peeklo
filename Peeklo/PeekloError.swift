import Foundation

enum PeekloError: LocalizedError {
    case unsupportedImage, captureFailed
    case service(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedImage: "Peeklo couldn't read that image."
        case .captureFailed: "Peeklo couldn't capture the screen. Try again from the menu bar."
        case .service(let message): message
        }
    }
}
