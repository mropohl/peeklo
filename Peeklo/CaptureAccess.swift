import AppKit
import ScreenCaptureKit

@MainActor
enum CaptureAccess {
    static func snapshotDisplays(excluding windowIDs: [Int] = []) async throws -> [RegionCapture.DisplaySnapshot] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: windowIDs.isEmpty)
        let excluded = content.windows.filter { windowIDs.contains(Int($0.windowID)) }
        return try await withThrowingTaskGroup(of: RegionCapture.DisplaySnapshot.self) { group in
            for screen in NSScreen.screens {
                guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                      let display = content.displays.first(where: { $0.displayID == id }) else { continue }
                let frame = screen.frame
                let scale = screen.backingScaleFactor
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                group.addTask {
                    let config = SCScreenshotConfiguration()
                    config.showsCursor = false
                    config.displayIntent = .local
                    config.dynamicRange = .sdr
                    config.width = Int((frame.width * scale).rounded())
                    config.height = Int((frame.height * scale).rounded())
                    let result = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: config)
                    guard let image = result.sdrImage else { throw PeekloError.captureFailed }
                    return RegionCapture.DisplaySnapshot(frame: frame, image: image)
                }
            }
            var snapshots: [RegionCapture.DisplaySnapshot] = []
            for try await snapshot in group { snapshots.append(snapshot) }
            guard !snapshots.isEmpty else { throw PeekloError.captureFailed }
            return snapshots
        }
    }

    static func requiresPermission(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == SCStreamErrorDomain && (error.code == -3801 || !CGPreflightScreenCaptureAccess())
    }

    static func openInputSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    static func openSettings() {
        let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(settings)
    }
}
