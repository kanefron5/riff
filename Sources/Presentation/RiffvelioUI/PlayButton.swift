import RiffvelioLocalization
import SwiftUI

public struct PlayButton: View {
    private let playing: Bool
    private let side: CGFloat
    private let light: Bool
    private let action: () -> Void

    public init(playing: Bool = false, side: CGFloat = 56, light: Bool = false, action: @escaping () -> Void) {
        self.playing = playing
        self.side = side
        self.light = light
        self.action = action
    }

    public var body: some View {
        ScalingButton(enabled: true, action: action) { _ in
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: side * 0.36, weight: .bold)).offset(x: playing ? 0 : side * 0.026)
                .foregroundStyle(light ? Color.riffvelioOnText : .riffvelioOnAccent).frame(width: side, height: side)
                .background(light ? Color.riffvelioText : .greenRI, in: Circle()).contentShape(Circle())
        }
        .accessibilityLabel(playing ? L("pause") : L("player.listen.action")).help(playing ? L("pause") : L("player.listen.action"))
    }
}
