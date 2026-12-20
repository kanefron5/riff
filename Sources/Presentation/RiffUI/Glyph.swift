import SwiftUI

public struct Glyph: View {
    private let symbol: String
    private let label: String
    private let size: CGFloat
    private let side: CGFloat
    private let active: Bool
    private let background: Color
    private let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    public init(_ symbol: String, _ label: String, size: CGFloat = 16, side: CGFloat = 32,
         active: Bool = false, background: Color = .clear, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.side = side
        self.active = active; self.background = background; self.action = action
    }

    public var body: some View {
        ScalingButton(enabled: enabled, action: action) { hovered in
            Image(systemName: symbol).icon(size)
                .foregroundStyle(active ? Color.greenRI : hovered ? .white : .muted)
                .frame(width: side, height: side)
                .background(background, in: Circle()).contentShape(Rectangle())
        }
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel(label).help(label)
    }
}
