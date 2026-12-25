import SwiftUI

public struct Chip: View {
    private let title: String
    private let active: Bool
    private let action: () -> Void
    @State private var hovered = false

    public init(title: String, active: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.active = active
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title).lineLimit(1).font(.riffBody)
                .foregroundStyle(active ? Color.riffOnText : .riffText)
                .padding(.horizontal, 12).frame(height: 32)
                .background(active ? Color.riffText : Color.riffOverlay.opacity(hovered ? 0.2 : 0.1), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).handCursor().riffHover { hovered = $0 }.fixedSize()
    }
}
