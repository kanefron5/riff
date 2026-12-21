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

    var body: some View {
        let key = SoundProfile.Input(time: data.listeningTime,
                                     indexed: store.progress.running ? -1 : store.progress.indexed,
                                     catalog: store.catalog.revision)
        VStack(alignment: .leading, spacing: 12) {
            Text("Твоё звучание").font(.title2.bold())
            if let profile, profile.count > 0 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 12)], spacing: 12) {
                    ForEach(Array(profile.groups.enumerated()), id: \.offset) { index, group in
                        card(group, index: index)
                    }
                }
            } else if failed {
                Text("Не удалось собрать подборки.")
            } else if profile != nil {
                Text("Подборки пока не готовы.")
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: key) {
            do {
                let vectors = try await store.profileVectors(ids: key.ids)
                let result = try await SoundProfile.analyze(time: data.listeningTime, vectors: vectors)
                try Task.checkCancellation()
                profile = result
                failed = false
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func card(_ group: SoundProfile.Group, index: Int) -> some View {
        let tracks = group.ids.compactMap { store.catalog.byID[$0] }
        let seconds = group.duration(in: data.listeningTime)
        let tags = tracks.flatMap { MusicProfile.tags($0.genre) }
        let counts = Dictionary(grouping: tags, by: { $0 }).mapValues(\.count)
        let labels = counts.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(2).map(\.key)
        var seen = Set<String>()
        let artists = tracks.map(\.artist).filter { !$0.isEmpty && seen.insert($0).inserted }
        return SoundCard(title: labels.isEmpty ? "Без жанра" : labels.joined(separator: " / "),
                         artists: artists.prefix(3).joined(separator: " · "), tracks: tracks,
                         share: seconds / data.total, seconds: seconds, color: Color.profilePalette[index]) {
            store.player.play(tracks, at: 0)
        }.disabled(tracks.isEmpty)
    }
}
