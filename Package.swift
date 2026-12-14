// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Peeklo",
    platforms: [.macOS("26.0")],
    targets: [.executableTarget(name: "Peeklo", path: "Peeklo")],
    swiftLanguageModes: [.v5]
)
