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

extension View {
    func hoverScale(_ hovered: Binding<Bool>, enabled: Bool = true) -> some View {
        onHover { hovered.wrappedValue = $0 }
            .scaleEffect(hovered.wrappedValue && enabled ? 1.055 : 1)
    }
}
