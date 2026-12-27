import AppKit
import CoreGraphics
import SwiftUI

struct CaptureSetupView: View {
    @ObservedObject var library: LibraryController
    let stepChanged: (CaptureSetupStep) -> Void
    let complete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: CaptureSetupStep
    let permissionRecovery: Bool
    @State private var inputAccess = CGPreflightListenEventAccess()
    @State private var askedForScreen = false
    @State private var askedForInput = false
    @AppStorage("capturePasteDismissalEnabled") private var dismissAfterPaste = false
    @State private var screenAccess = CGPreflightScreenCaptureAccess()

    init(library: LibraryController, initialStep: CaptureSetupStep, permissionRecovery: Bool = false,
         stepChanged: @escaping (CaptureSetupStep) -> Void,
         complete: @escaping () -> Void) {
        self.library = library
        self.permissionRecovery = permissionRecovery
        self.stepChanged = stepChanged
        self.complete = complete
        _step = State(initialValue: initialStep)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Text("Peeklo").peekloTitle(size: 21, design: .rounded)
                Spacer()
                if !permissionRecovery {
                    Text("Step \(step.rawValue + 1) of \(CaptureSetupStep.allCases.count)")
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                    HStack(spacing: 4) {
                        ForEach(CaptureSetupStep.allCases, id: \.rawValue) { item in
                            Capsule()
                                .fill(item.rawValue <= step.rawValue ? PeekloPalette.accent : Color.secondary.opacity(0.2))
                                .frame(width: item == step ? 27 : 12, height: 6)
                        }
                    }.accessibilityHidden(true)
                }
            }
            illustration
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .peekloTitle(size: 27)
                        .accessibilityAddTraits(.isHeader)
                    switch step {
                    case .screenAccess: permissions
                    case .shortcut: shortcuts
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(step)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(x: step == .shortcut ? 18 : -18)),
                    removal: .opacity))
            }
            .scrollIndicators(.automatic)
            Divider()
            HStack {
                if let previous = step.previous {
                    Button("Back") { advance(to: previous) }
                } else if !permissionRecovery {
                    Button("Set Up Later", action: complete)
                }
                Spacer()
                if permissionRecovery {
                    Button(screenAccess ? "Done" : "Close", action: complete).buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(nextTitle) {
                        if let next = step.next { advance(to: next) }
                        else { complete() }
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == .screenAccess && !screenAccess)
                }
            }
        }
        .buttonStyle(.glass)
        .tint(PeekloPalette.accent)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { WindowGlass() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    private var illustration: some View {
        ZStack {
            PeekloPalette.atmosphere.opacity(0.78)
            Canvas { context, size in
                for x in stride(from: 10.0, to: size.width, by: 16) {
                    for y in stride(from: 10.0, to: size.height, by: 16) {
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)),
                                     with: .color(PeekloPalette.tangerine.opacity(0.20)))
                    }
                }
            }
            HStack(spacing: 18) {
                BrandIcon()
                    .frame(width: 106, height: 106)
                    .shadow(color: PeekloPalette.brick.opacity(0.22), radius: 8, y: 4)
                if step == .shortcut {
                    HStack(spacing: 7) {
                        ForEach(Array(library.shortcut), id: \.self) { key in
                            Text(String(key)).font(.system(size: 25, weight: .medium, design: .rounded))
                                .frame(width: 48, height: 48)
                                .background(.background, in: .rect(cornerRadius: 10))
                                .shadow(color: PeekloPalette.tangerine.opacity(0.22), radius: 0, y: 4)
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.28), value: library.shortcut)
        }
        .frame(height: step == .screenAccess ? 114 : 146)
        .clipShape(.rect(cornerRadius: 20))
        .accessibilityHidden(true)
    }

    private var title: String {
        switch step {
        case .screenAccess: "Capture permissions"
        case .shortcut: "Choose your capture shortcut"
        }
    }

    private var nextTitle: String {
        switch step {
        case .screenAccess: "Continue"
        case .shortcut: "Done"
        }
    }

    private func refreshPermissions() {
        screenAccess = CGPreflightScreenCaptureAccess()
        inputAccess = CGPreflightListenEventAccess()
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 12) {
                permissionRow("Screen Recording", symbol: "display", granted: screenAccess,
                              explanation: "Required to capture a selected area.") {
                    if !screenAccess {
                        Button(askedForScreen ? "Open Settings" : "Grant Access") {
                            switch PermissionAction(granted: CGPreflightScreenCaptureAccess(), alreadyAsked: askedForScreen) {
                            case .granted: break
                            case .openSettings: CaptureAccess.openSettings()
                            case .request:
                                askedForScreen = true
                                _ = CGRequestScreenCaptureAccess()
                            }
                            refreshPermissions()
                        }.buttonStyle(.glassProminent)
                    } else if permissionRecovery {
                        Button("Settings", action: CaptureAccess.openSettings)
                    }
                }
                Divider()
                permissionRow("Input Monitoring", symbol: "keyboard", granted: inputAccess,
                              explanation: "Optional. Dismiss previews after ⌘V.") {
                    if inputAccess {
                        Toggle("Dismiss previews after paste", isOn: $dismissAfterPaste)
                            .toggleStyle(.switch).labelsHidden()
                            .accessibilityLabel("Dismiss previews after paste")
                    } else {
                        Button(askedForInput ? "Open Settings" : "Enable") {
                            dismissAfterPaste = true
                            switch PermissionAction(granted: CGPreflightListenEventAccess(), alreadyAsked: askedForInput) {
                            case .granted: break
                            case .openSettings: CaptureAccess.openInputSettings()
                            case .request:
                                askedForInput = true
                                _ = CGRequestListenEventAccess()
                            }
                            refreshPermissions()
                        }
                    }
                }
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            HStack(alignment: .center, spacing: 12) {
                Text(permissionRecovery || askedForScreen || askedForInput
                     ? "If access hasn’t updated, quit and reopen Peeklo after granting it in System Settings."
                     : "You can change access in System Settings → Privacy & Security.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Check Again", systemImage: "arrow.clockwise", action: refreshPermissions)
                    .buttonStyle(.borderless)
            }
        }
    }

    private func permissionRow<Actions: View>(_ name: String, symbol: String, granted: Bool,
                                              explanation: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(name).peekloHeadline()
                    Label(granted ? "Granted" : "Not granted", systemImage: granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(granted ? Color.green : Color.secondary)
                        .font(.caption.weight(.medium))
                }
                Text(explanation).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            actions()
        }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Press \(library.shortcut), then drag to frame your shot.").peekloHeadline()
            HStack {
                Button("Use ⌥⌘⇧4") { library.changeShortcut?(false) }.disabled(!library.useSystemChord && library.shortcutError == nil)
                Button("Use ⌘⇧4") { library.changeShortcut?(true) }.disabled(library.useSystemChord && library.shortcutError == nil)
            }
            Text("For ⌘⇧4, go to Keyboard Shortcuts → Screenshots and turn off “Save picture of selected area as a file.”")
                .font(.callout).foregroundStyle(.secondary)
            Button("Open Keyboard Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
            }
            if let error = library.shortcutError { Text(error).font(.caption).foregroundStyle(.orange) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func advance(to next: CaptureSetupStep) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.09)) { step = next }
        stepChanged(next)
    }
}
