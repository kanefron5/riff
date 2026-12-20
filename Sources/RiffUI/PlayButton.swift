import SwiftUI

public struct PlayButton: View {
    private let playing: Bool
    private let side: CGFloat
    private let light: Bool
    private let action: () -> Void
    @State private var hovered = false

    public init(playing: Bool = false, side: CGFloat = 56, light: Bool = false, action: @escaping () -> Void) {
        self.playing = playing
        self.side = side
        self.light = light
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: side * 0.36, weight: .bold)).offset(x: playing ? 0 : side * 0.026)
                .foregroundStyle(.black).frame(width: side, height: side)
                .background(light ? Color.white : .greenRI, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).handCursor()
        .hoverScale($hovered)
        .accessibilityLabel(playing ? "Пауза" : "Слушать").help(playing ? "Пауза" : "Слушать")
    }
}
