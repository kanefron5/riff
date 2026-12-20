import SwiftUI

private struct HandCursor: ViewModifier {
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content.pointerStyle(enabled ? .link : nil)
    }
}

public extension View {
    func handCursor() -> some View { modifier(HandCursor()) }
}

public struct RiffButtonStyle: PrimitiveButtonStyle {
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
            .onHover { hovered = $0 }
            .scaleEffect(hovered && enabled ? 1.055 : 1)
    }
}
