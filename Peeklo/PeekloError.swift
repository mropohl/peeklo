import Foundation
import Security

enum PeekloError: LocalizedError {
    case unsupportedImage, captureFailed, keychain(OSStatus)
    case service(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedImage: "Peeklo couldn't read that image."
        case .captureFailed: "Peeklo couldn't capture the screen. Try again from the menu bar."
        case .keychain(let code): "Keychain error (\(code))."
        case .service(let message): message
        }
    }
}
