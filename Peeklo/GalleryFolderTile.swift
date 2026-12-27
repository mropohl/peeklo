import AppKit
import SwiftUI

enum GalleryFolderDrop {
    static let type = "app.peeklo.screenshots.gallery-drag"

    static func provider(for ids: Set<UUID>) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .ownProcess) { completion in
            do { completion(try JSONEncoder().encode(ids), nil) }
            catch { completion(nil, error) }
            return nil
        }
        return provider
    }

    struct Target: DropDelegate {
        @Binding var targeted: Bool
        var accepts: () -> Bool = { true }
        let receive: @MainActor (Set<UUID>) -> Void

        func validateDrop(info: DropInfo) -> Bool { accepts() }

        func dropEntered(info: DropInfo) { targeted = accepts() }
        func dropExited(info: DropInfo) { targeted = false }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: accepts() ? .move : .cancel) }

        func performDrop(info: DropInfo) -> Bool {
            targeted = false
            guard accepts(), let source = info.itemProviders(for: [GalleryFolderDrop.type]).first else { return false }
            source.loadDataRepresentation(forTypeIdentifier: GalleryFolderDrop.type) { data, _ in
                guard let data, let ids = try? JSONDecoder().decode(Set<UUID>.self, from: data), !ids.isEmpty else { return }
                Task { @MainActor in receive(ids) }
            }
            return true
        }
    }
}

struct GalleryFolderTile: View {
    let name: String
    let count: Int
    let open: () -> Void
    let move: (Set<UUID>) -> Bool
    @State private var targeted = false
    @State private var hovered = false
    @State private var dropped = false
    @State private var feedbackTask: Task<Void, Never>?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        let active = targeted || dropped
        let raised = active || hovered
        Button(action: open) {
            shape.fill(.clear)
                .aspectRatio(1.22, contentMode: .fit)
                .overlay {
                    VStack(spacing: 5) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 49, weight: .medium))
                            .foregroundStyle(PeekloPalette.icon)
                            .rotationEffect(.degrees(targeted && !reduceMotion ? -6 : 0))
                            .overlay(alignment: .bottomTrailing) {
                                if active {
                                    Image(systemName: dropped ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                                        .font(.system(size: 19, weight: .semibold))
                                        .foregroundStyle(.white, PeekloPalette.accent)
                                        .offset(x: 5, y: 3)
                                        .transition(.opacity.combined(with: .scale))
                                }
                            }
                        Text(name).peekloHeadline().lineLimit(1)
                        Text(count == 1 ? "1 screenshot" : "\(count) screenshots")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 12)
                }
                .overlay {
                    shape.fill(active ? PeekloPalette.accent.opacity(0.09) : Color.primary.opacity(hovered ? 0.05 : 0))
                        .allowsHitTesting(false)
                }
                .overlay {
                    shape.strokeBorder(active || focused ? PeekloPalette.accent : Color(nsColor: .separatorColor),
                                       lineWidth: active || focused ? 2 : hovered ? 1 : 0.5)
                }
                .glassEffect(.regular, in: shape)
                .contentShape(shape)
                .scaleEffect(reduceMotion ? 1 : (dropped ? 0.97 : targeted ? 1.035 : hovered ? 1.015 : 1))
                .offset(y: raised && !reduceMotion ? -3 : 0)
                .shadow(color: .black.opacity(raised ? 0.14 : 0.06), radius: raised ? 13 : 7, y: raised ? 7 : 4)
        }
        .buttonStyle(.plain)
        .focused($focused)
        .accessibilityLabel(name)
        .accessibilityValue(count == 1 ? "1 screenshot" : "\(count) screenshots")
        .accessibilityHint("Open folder")
        .onDrop(of: [GalleryFolderDrop.type], delegate: GalleryFolderDrop.Target(targeted: $targeted, receive: accept))
        .onHover { hovered = $0 }
        .zIndex(raised ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: hovered)
        .animation(reduceMotion ? nil : .spring(response: 0.31, dampingFraction: 0.69), value: targeted)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.74), value: dropped)
        .onDisappear { feedbackTask?.cancel() }
    }

    private func accept(_ ids: Set<UUID>) {
        guard move(ids) else { return }
        feedbackTask?.cancel()
        dropped = true
        feedbackTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(520)) } catch { return }
            dropped = false
        }
    }

}
