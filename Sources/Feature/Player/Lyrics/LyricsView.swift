import RiffLocalization
import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct LyricsView: View {
    package init(lyrics: SongLyrics, title: String) {
        self.lyrics = lyrics
        self.title = title
    }

    @Environment(Store.self) private var store
    @AppStorage("lyrics.zoom") private var zoom = 0
    let lyrics: SongLyrics
    let title: String

    package var body: some View {
        GeometryReader { geo in
            let size = min(48, geo.size.width * 0.048) * (1 + CGFloat(zoom) * 0.1)
            Group {
                if lyrics.lines.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: lyrics.text)
                                .font(.system(size: size, weight: .bold))
                                .lineSpacing(size * 0.55)
                                .foregroundStyle(Color.lyricUpcoming)
                                .textSelection(.enabled)
                            LyricsCredit(lyrics: lyrics)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, geo.size.width * 0.07)
                        .padding(.vertical, geo.size.height * 0.35)
                    }
                } else {
                    SyncedLyrics(lyrics: lyrics, player: store.player, size: size, viewport: geo.size)
                }
            }
            .background(Color(red: 0.12, green: 0.16, blue: 0.22))
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 100)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                HStack {
                    Text(title).font(.headline).lineLimit(1)
                    Spacer()
                    Glyph("minus.magnifyingglass", L("decrease.font.size")) {
                        zoom -= 1
                    }.disabled(zoom <= -6)
                    Glyph("plus.magnifyingglass", L("increase.font.size")) {
                        zoom += 1
                    }.disabled(zoom >= 6)
                    Glyph("xmark", L("close.lyrics")) {
                        store.showingLyrics = false
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .frame(height: 64)
            }
        }
    }
}

extension Color {
    static let lyricUpcoming = Color(red: 0.76, green: 0.81, blue: 0.89)
}

struct LyricsCredit: View {
    let lyrics: SongLyrics

    package var body: some View {
        if let source = lyrics.source {
            HStack(spacing: 4) {
                Text(L("source"))
                if let url = lyrics.url {
                    Link(source, destination: url).handCursor()
                } else {
                    Text(source)
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(Color.lyricUpcoming)
            .tint(Color.lyricUpcoming)
            .padding(.top, 76)
        }
    }
}
