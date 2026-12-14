import AppKit
import CoreGraphics
import SwiftUI

struct CaptureSetupView: View {
    @ObservedObject var library: LibraryController
    let stepChanged: (CaptureSetupStep) -> Void
    let complete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: CaptureSetupStep
    @State private var screenAccess = CGPreflightScreenCaptureAccess()

    init(library: LibraryController, initialStep: CaptureSetupStep, stepChanged: @escaping (CaptureSetupStep) -> Void,
         complete: @escaping () -> Void) {
        self.library = library
        self.stepChanged = stepChanged
        self.complete = complete
        _step = State(initialValue: initialStep)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Set Up Peeklo").peekloTitle(size: 22)
                    Text("Step \(step.rawValue + 1) of \(CaptureSetupStep.allCases.count)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ProgressView(value: Double(step.rawValue + 1), total: Double(CaptureSetupStep.allCases.count))
                    .frame(width: 90)
                    .accessibilityHidden(true)
            }
            Divider()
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
                .transition(.opacity)
            }
            Divider()
            HStack {
                if let previous = step.previous {
                    Button("Back") { advance(to: previous) }
                } else {
                    Button("Set Up Later", action: complete)
                }
                Spacer()
                Button(nextTitle) {
                    if let next = step.next { advance(to: next) }
                    else { complete() }
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .buttonStyle(.glass)
        .accentColor(Color(nsColor: WindowSurfaces.accent))
        .tint(Color(nsColor: WindowSurfaces.accent))
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: WindowSurfaces.canvas))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenAccess = CGPreflightScreenCaptureAccess()
        }
    }

    private var title: String {
        switch step {
        case .screenAccess: "Screen Access"
        case .shortcut: "Capture Shortcut"
        }
    }

    private var nextTitle: String {
        switch step {
        case .screenAccess: screenAccess ? "Continue" : "Continue for Now"
        case .shortcut: "Done"
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if screenAccess {
                Label("Screen capture is allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Text("macOS asks for Screen & System Audio Recording access so Peeklo can capture the area you select.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Allow Screen Capture") {
                        screenAccess = CGRequestScreenCaptureAccess() || CGPreflightScreenCaptureAccess()
                    }
                    Button("Open System Settings", action: CaptureAccess.openSettings)
                }
                Text("If macOS asks, quit and reopen the copy in Applications after granting access.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Current shortcut: \(library.shortcut)").font(.headline)
            Button("Use ⌥⌘⇧4") { library.changeShortcut?(false) }
            Text("To use ⌘⇧4, open Keyboard → Keyboard Shortcuts → Screenshots and turn off “Save picture of selected area as a file.” Then return here and choose Use ⌘⇧4.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Open Keyboard Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                }
                Button("Use ⌘⇧4") { library.changeShortcut?(true) }
            }
            if let error = library.shortcutError { Text(error).font(.caption).foregroundStyle(.orange) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func advance(to next: CaptureSetupStep) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { step = next }
        stepChanged(next)
    }
}
