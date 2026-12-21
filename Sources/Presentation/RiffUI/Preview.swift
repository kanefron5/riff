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

#Preview("Статистика прослушивания") {
    VStack(spacing: 16) {
        HStack {
            MetricCard("Запуски", "104")
            MetricCard("Повторы", "8")
        }
        ListeningChart("Последние 7 дней", values: [0, 30, 20, 40, 90, 15, 5], label: { "День \($0 + 1)" }) {
            EmptyView()
        }
        RankingCard("Жанры", rows: [
            .init("Rock", share: 0.6, detail: "36 мин."),
            .init("Pop", share: 0.4, detail: "24 мин.")
        ], color: .profileLime)
    }.padding().frame(width: 440).pane().preferredColorScheme(.dark)
}
#endif
