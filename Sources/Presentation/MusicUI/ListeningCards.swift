import RiffvelioLocalization
import SwiftUI
import RiffvelioDomain
import RiffvelioUI

package struct ListeningBanner: View {
    let duration: String
    let artist: String?
    let artwork: String?

    package init(duration: String, artist: String?, artwork: String?) {
        self.duration = duration
        self.artist = artist
        self.artwork = artwork
    }

    package var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("time.with.music")).tracking(2).bold()
                Text(duration).font(.system(size: 54, weight: .black))
                    .lineLimit(1).minimumScaleFactor(0.45)
                if let artist {
                    Text(L("1.artist") + artist).font(.title2.bold()).lineLimit(2)
                }
            }.foregroundStyle(.black)
            Spacer()
            ZStack {
                ForEach(0..<9) { i in
                    let diameter = CGFloat(148 + 22 * i)
                    Circle().stroke(.black, lineWidth: 7).frame(width: diameter, height: diameter)
                }
                Art(key: artwork, size: 130)
                    .rotationEffect(.degrees(10)).shadow(radius: 9)
            }.frame(width: 160, height: 150).padding(.trailing, 32)
                .allowsHitTesting(false)
        }.padding(24).background(Color.profileLilac).clipShape(RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius))
    }
}

package struct SoundCard: View {
    let title: String
    let artists: String
    let tracks: [Track]
    let share: Double
    let seconds: Double
    let color: Color
    let play: () -> Void

    package init(title: String, artists: String, tracks: [Track], share: Double,
                 seconds: Double, color: Color, play: @escaping () -> Void) {
        self.title = title
        self.artists = artists
        self.tracks = tracks
        self.share = share
        self.seconds = seconds
        self.color = color
        self.play = play
    }

    package var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(share, format: .percent.precision(.fractionLength(1)))
                        .font(.system(size: 32, weight: .black))
                    Spacer()
                    ForEach(tracks.prefix(3)) { track in
                        Art(key: track.artwork, size: 38)
                    }
                }
                Text(title)
                    .font(.title3.bold()).lineLimit(1)
                Text(artists).font(.headline).lineLimit(2, reservesSpace: true)
                Label(trackCount(tracks.count) + " · " + durationText(seconds), systemImage: "play.fill")
                    .font(.callout.bold())
            }.foregroundStyle(.black).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(color, in: RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius))
        }.buttonStyle(.plain).handCursor()
            .help(L("play.selection"))
    }
}

package struct RankedTrackRow: View {
    let track: Track
    let rank: Int
    let play: () -> Void

    package init(track: Track, rank: Int, play: @escaping () -> Void) {
        self.track = track
        self.rank = rank
        self.play = play
    }

    package var body: some View {
        Button(action: play) {
            HStack(spacing: 14) {
                Text(String(format: "%02d", rank)).font(.title2.bold()).foregroundStyle(Color.profileVioletInk)
                Art(key: track.artwork, size: 46)
                TrackSummary(track.title, detail: MetadataPlaceholder.display(track.artist), style: .history)
                Spacer()
                Image(systemName: "play.fill")
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).handCursor()
    }
}
