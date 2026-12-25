import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

struct SoundProfileView: View {
    @Environment(Store.self) private var store
    let data: MusicProfile
    @State private var cards: [SoundProfile.Card]?
    @State private var failed = false

    var body: some View {
        let key = SoundProfile.Input(ids: data.trackIDs,
                                     indexed: store.progress.running ? -1 : store.progress.indexed,
                                     catalog: store.catalog.revision)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("your.sound")).font(.title2.bold())
            if let cards, !cards.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 12)], spacing: 12) {
                    ForEach(Array(cards.enumerated()), id: \.offset) { index, group in
                        card(group, index: index)
                    }
                }
            } else if failed {
                Text(L("could.not.build.selections"))
            } else if cards != nil {
                Text(L("selections.are.not.ready.yet"))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: key) {
            do {
                let vectors = try await store.profileVectors(ids: key.ids)
                let result = try await SoundProfile.analyze(time: data.listeningTime, vectors: vectors)
                let prepared = await Task.detached(priority: .userInitiated) { [catalog = store.catalog] in
                    result.groups.map { SoundProfile.Card(group: $0, catalog: catalog) }
                }.value
                try Task.checkCancellation()
                data.setSoundGroups(result.groups)
                cards = prepared
                failed = false
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func card(_ group: SoundProfile.Card, index: Int) -> some View {
        let seconds = data.soundSeconds[index]
        return SoundCard(title: group.title, artists: group.artists, tracks: group.tracks,
                         share: seconds / data.total, seconds: seconds, color: Color.profilePalette[index]) {
            store.player.play(group.tracks, at: 0)
        }.disabled(group.tracks.isEmpty)
    }
}
