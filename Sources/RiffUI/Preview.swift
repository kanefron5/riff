#if DEBUG
import SwiftUI

#Preview("RiffUI") {
    VStack(alignment: .leading, spacing: 16) {
        HStack {
            PlayButton {}
            PlayButton(playing: true, side: 32, light: true) {}
            Glyph("plus.circle", "Добавить") {}
            Glyph("checkmark.circle.fill", "Добавлено", active: true) {}
            Glyph("backward.fill", "Назад") {}.disabled(true)
        }
        HStack {
            Chip(title: "Все", active: true) {}
            Chip(title: "Треки") {}
            GreenButton(title: "Моя волна", icon: "waveform") {}
        }
        SearchField("Поиск по настройкам", text: .constant(""))
        SearchField("Найти трек", text: .constant(""), style: .compact)
        TrackSummary("Название трека", detail: "Исполнитель", style: .queue, current: true)
        TrackSummary("Название • Исполнитель", detail: "Альбом", style: .history)
    }
    .padding().pane().preferredColorScheme(.dark)
}
#endif
