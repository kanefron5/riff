import SwiftUI

public struct Glyph: View {
    let symbol: String
    let label: String
    var size: CGFloat = 16
    var side: CGFloat = 32
    var active = false
    var background: Color = .clear
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    public init(_ symbol: String, _ label: String, size: CGFloat = 16, side: CGFloat = 32,
         active: Bool = false, background: Color = .clear, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.side = side
        self.active = active; self.background = background; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol).icon(size)
                .foregroundStyle(active ? Color.greenRI : hovered ? .white : .muted)
                .frame(width: side, height: side)
                .background(background, in: Circle()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).handCursor()
        .hoverScale($hovered, enabled: enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel(label).help(label)
    }
}
