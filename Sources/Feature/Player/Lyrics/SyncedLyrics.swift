import RiffvelioLocalization
import Combine
import RiffvelioDomain
import RiffvelioPlayback
import RiffvelioUI
import SwiftUI

struct SyncedLyrics: View {
    let lyrics: SongLyrics
    let player: Player
    @State private var active: Int?
    let size: CGFloat
    let viewport: CGSize
    @State private var following = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(lyrics: SongLyrics, player: Player, size: CGFloat, viewport: CGSize) {
        self.lyrics = lyrics
        self.player = player
        self.size = size
        self.viewport = viewport
        _active = State(initialValue: lyrics.index(at: player.elapsed))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lyrics.lines.indices, id: \.self) { index in
                        let line = lyrics.lines[index]
                        if line.text.isEmpty {
                            Color.clear.frame(height: size * 0.4).id(index)
                        } else {
                            LyricRow(line: line, current: index == active, past: index < (active ?? 0),
                                     player: player, following: $following)
                            .equatable()
                            .padding(.vertical, size * 0.32)
                            .id(index)
                        }
                    }
                    LyricsCredit(lyrics: lyrics)
                }
                .font(.system(size: size, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, viewport.width * 0.07)
                .padding(.top, viewport.height * 0.38)
                .padding(.bottom, viewport.height * 0.5)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .tracking { following = false }
            }
            .onReceive(player.$elapsed.map(lyrics.index(at:)).removeDuplicates()) { index in
                if active != index { active = index }
            }
            .onChange(of: following ? (active ?? 0) : nil, initial: true) { previous, next in
                if let next { center(next, in: proxy, animated: previous != next) }
            }
            .onChange(of: size) {
                if following { center(active ?? 0, in: proxy, animated: false) }
            }
            .overlay(alignment: .bottom) {
                if !following {
                    Button {
                        following = true
                    } label: {
                        Label(L("synchronization"), systemImage: "waveform")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.riffvelioOnText)
                            .padding(.horizontal, 28).padding(.vertical, 14)
                            .background(Color.riffvelioText, in: Capsule())
                    }
                    .buttonStyle(RiffvelioButtonStyle())
                    .padding(.bottom, 28)
                }
            }
        }
    }

    private func center(_ index: Int, in proxy: ScrollViewProxy, animated: Bool = true) {
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.34) : nil) {
            proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.43))
        }
    }
}

private struct LyricRow: View, Equatable {
    let line: SongLyrics.Line
    let current: Bool
    let past: Bool
    let player: Player
    @Binding var following: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.line == rhs.line && lhs.current == rhs.current && lhs.past == rhs.past && lhs.player === rhs.player
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    var body: some View {
        Button {
            player.seek(line.start)
            following = true
        } label: {
            Text(verbatim: line.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .underline(hovered)
                .foregroundStyle(current || hovered ? Color.riffvelioText : Color.lyricUpcoming.opacity(past ? (colorScheme == .dark ? 0.5 : 0.8) : 1))
        }
        .buttonStyle(RiffvelioButtonStyle())
        .riffvelioHover { hovered = $0 }
        .accessibilityHint(L("go.to.line"))
    }
}
