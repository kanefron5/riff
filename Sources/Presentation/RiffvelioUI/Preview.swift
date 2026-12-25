import RiffvelioLocalization
#if DEBUG
import SwiftUI

#Preview("RiffvelioUI") {
    VStack(alignment: .leading, spacing: 16) {
        HStack {
            PlayButton {}
            PlayButton(playing: true, side: 32, light: true) {}
            Glyph("plus.circle", L("add")) {}
            Glyph("checkmark.circle.fill", L("added"), active: true) {}
            Glyph("backward.fill", L("back")) {}.disabled(true)
        }
        HStack {
            Chip(title: L("all"), active: true) {}
            Chip(title: L("track.plural")) {}
            GreenButton(title: L("wave.title"), icon: "waveform") {}
        }
        SearchField(L("search.settings"), text: .constant(""))
        SearchField(L("find.track"), text: .constant(""), style: .compact)
        TrackSummary(L("track.title"), detail: L("artist"), style: .queue, current: true)
        TrackSummary(L("title.artist"), detail: L("catalog.album.title"), style: .history)
    }
    .padding().pane().preferredColorScheme(.dark)
}

#Preview(L("listening.statistics")) {
    VStack(spacing: 16) {
        HStack {
            MetricCard(L("history.plays.title"), "104")
            MetricCard(L("repeats"), "8")
        }
        ListeningChart(L("last.7.days"), values: [0, 30, 20, 40, 90, 15, 5], label: { L("day", [String(describing: $0 + 1)]) }) {
            EmptyView()
        }
        RankingCard(L("genres"), rows: [
            .init("Rock", share: 0.6, detail: L("36.min")),
            .init("Pop", share: 0.4, detail: L("24.min"))
        ], color: .profileLime)
    }.padding().frame(width: 440).pane().preferredColorScheme(.dark)
}
#endif
