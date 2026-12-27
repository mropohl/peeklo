import AppKit
import ServiceManagement
import SwiftUI

enum LoginItem {
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem) != nil
    }
}

struct LoginItemSettings: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Open at Login", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval },
                set: update
            ))
            if status == .requiresApproval {
                HStack {
                    Text("Allow Peeklo in System Settings to start at login.")
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        .buttonStyle(.glass)
                }
                .font(.caption)
            } else {
                Text("Start in the menu bar. Closing the gallery keeps the capture shortcut active.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let failure {
                Text(failure).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
            failure = nil
        }
    }

    private func update(_ enabled: Bool) {
        failure = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            failure = "Couldn’t change Open at Login. " + error.localizedDescription
        }
        status = SMAppService.mainApp.status
    }
}
