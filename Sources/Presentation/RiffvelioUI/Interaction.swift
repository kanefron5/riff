import AppKit
import SwiftUI

private struct HandCursor: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    private var permission = RiffvelioPointerPermission()

    func body(content: Content) -> some View {
        content.modifier(PointerRegion(active: enabled && permission.allowed))
    }
}

@MainActor
private final class PointerOwners {
    static let shared = PointerOwners()
    private var owners: Set<UUID> = []

    func enter(_ id: UUID) {
        owners.insert(id)
        NSCursor.pointingHand.set()
    }

    func leave(_ id: UUID) {
        guard owners.remove(id) != nil else { return }
        if owners.isEmpty { NSCursor.arrow.set() }
        else { NSCursor.pointingHand.set() }
    }
}

private struct PointerRegion: ViewModifier {
    let active: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    if active { PointerOwners.shared.enter(id) }
                case .ended:
                    PointerOwners.shared.leave(id)
                }
            }
            .onChange(of: active) { _, value in
                if !value { PointerOwners.shared.leave(id) }
            }
            .onDisappear { PointerOwners.shared.leave(id) }
    }
}

public extension View {
    func handCursor() -> some View { modifier(HandCursor()) }
}

public struct RiffvelioButtonStyle: PrimitiveButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        PlainButtonStyle().makeBody(configuration: configuration).handCursor()
    }
}

struct ScalingButton<Label: View>: View {
    let enabled: Bool
    let action: () -> Void
    @ViewBuilder let label: (Bool) -> Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) { label(hovered) }
            .buttonStyle(.plain).handCursor()
            .riffvelioHover { hovered = $0 }
            .scaleEffect(hovered && enabled ? 1.055 : 1)
    }
}
