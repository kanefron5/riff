import RiffPlayback
import RiffUI
import SwiftUI

package struct CrossfadeSettings: View {
    package init(player: Player) {
        self.player = player
    }

    @ObservedObject var player: Player

    package var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Плавный переход между треками")
                Spacer()
                Text("\(player.crossfade) сек.").monospacedDigit().foregroundStyle(Color.greenRI)
            }
            Text("Изменить время затухания и наложения отрывков.").foregroundStyle(Color.muted)
            HStack(spacing: 12) {
                Text("0 сек.")
                Slider(value: Binding(get: { Double(player.crossfade) },
                                      set: { player.crossfade = Int($0.rounded()) }), in: 0...12).handCursor()
                    .accessibilityLabel("Плавный переход между треками")
                    .accessibilityValue("\(player.crossfade) сек.")
                Text("12 сек.")
            }.foregroundStyle(Color.muted).padding(.top, 6)
        }.font(.riffBody)
    }
}
