import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

struct SoundProfileView: View {
    @Environment(Store.self) private var store
    let data: MusicProfile
    @State private var profile: SoundProfile?
    @State private var failed = false

    private struct Key: Equatable {
        let time: [String: Double]
        let indexed: Int
        let catalog: UUID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Твоё звучание").font(.title2.bold())
            if let profile, profile.count > 0 {
                Text("Discogs-EffNet · проанализировано треков: \(profile.count) из \(data.listeningTime.count)")
                    .foregroundStyle(Color.muted)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 12)], spacing: 12) {
                    ForEach(Array(profile.groups.enumerated()), id: \.offset) { index, group in
                        card(group, index: index)
                    }
                }
                Text("Группы собраны по звучанию. Жанры взяты из тегов треков. Проценты показывают долю общего времени прослушивания. Нажми на карточку, чтобы включить подборку.")
                    .font(.callout).foregroundStyle(Color.muted)
            } else if failed {
                Text("Не удалось прочитать аудиоиндекс.")
            } else if profile != nil {
                Text("Для этих треков пока нет данных локального аудиоанализа.")
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: Key(time: data.listeningTime, indexed: store.progress.running ? -1 : store.progress.indexed, catalog: store.catalog.revision)) {
            failed = false
            profile = nil
            do {
                let vectors = try await store.profileVectors(ids: Set(data.listeningTime.keys))
                let result = try await SoundProfile.analyze(time: data.listeningTime, vectors: vectors)
                try Task.checkCancellation()
                profile = result
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func card(_ group: SoundProfile.Group, index: Int) -> some View {
        let tracks = group.ids.compactMap { store.catalog.byID[$0] }
        let colors = [0xd4ff66, 0xffaa83, 0xc3a6ff, 0x7de0cf]
        let tags = tracks.flatMap { MusicProfile.tags($0.genre) }
        let counts = Dictionary(grouping: tags, by: { $0 }).mapValues(\.count)
        let labels = counts.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(2).map(\.key)
        var seen = Set<String>()
        let artists = tracks.map(\.artist).filter { !$0.isEmpty && seen.insert($0).inserted }
        return Button { store.player.play(tracks, at: 0) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(group.seconds / data.total, format: .percent.precision(.fractionLength(1)))
                        .font(.system(size: 32, weight: .black))
                    Spacer()
                    ForEach(tracks.prefix(3)) { track in
                        Art(key: track.artwork, size: 38)
                    }
                }
                Text(labels.isEmpty ? "Без жанровых тегов" : labels.joined(separator: " / "))
                    .font(.title3.bold()).lineLimit(1)
                Text(artists.prefix(3).joined(separator: " · ")).font(.headline).lineLimit(2, reservesSpace: true)
                Label(trackCount(tracks.count) + " · " + durationText(group.seconds), systemImage: "play.fill")
                    .font(.callout.bold())
            }.foregroundStyle(.black).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: colors[index]), in: RoundedRectangle(cornerRadius: RiffLayout.panelRadius))
        }.buttonStyle(.plain).handCursor()
            .help(tracks.prefix(5).map { $0.artist + " • " + $0.title }.joined(separator: "\n"))
    }
}
