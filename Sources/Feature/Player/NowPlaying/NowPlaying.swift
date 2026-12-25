import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct NowPlaying: View {
    package init(track: Track, width: CGFloat, waiting: Bool) {
        self.track = track
        self.width = width
        self.waiting = waiting
    }

    @Environment(Store.self) private var store
    let track: Track
    let width: CGFloat
    let waiting: Bool

    package var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Art(key: track.artwork, size: max(80, width - 32), radius: 8)
            HStack {
                Text(track.title).font(.system(size: 23, weight: .bold)).lineLimit(3)
                Spacer()
                FavoriteButton(track: track, size: 21)
            }
            ArtistLine(track: track).font(.riffvelioLead)
            Divider()
            Button { store.go(.album(track.albumKey)) } label: {
                Text(MetadataPlaceholder.display(track.album)).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.leading)
            }
            Text([track.genre, track.year > 0 ? String(track.year) : "", (track.path as NSString).pathExtension.uppercased()]
                .filter { !$0.isEmpty }.joined(separator: " • ")).foregroundStyle(Color.muted)
            if waiting { Text(L("connect.the.drive.to.continue")).foregroundStyle(.orange) }
            if let source = store.sources.first(where: { $0.id == track.sourceID }) {
                Button { store.go(.settings) } label: {
                    Label(source.name, systemImage: "externaldrive").foregroundStyle(Color.muted).lineLimit(2)
                }
            }
            TrackListeningSummary(id: track.id)
        }.padding(.horizontal, 16).padding(.bottom, 24)
            .contextMenu { TrackActions(track: track) }
    }
}

private struct TrackListeningSummary: View {
    @Environment(Store.self) var store
    let id: String
    var body: some View {
        let count = HistoryStats.count(for: id, in: store.listens)
        if count.times > 0 {
            Divider()
            Text(L("history.listened.title")).bold()
            Text(L("history.listening.summary", [String(describing: durationText(count.seconds)), String(describing: count.times)])).foregroundStyle(Color.muted)
        }
    }
}
