import AppState
import RiffvelioLocalization
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

private struct TrackSwipeActions: ViewModifier {
    @Environment(Store.self) private var store
    let track: Track

    func body(content: Content) -> some View {
        content.trackSwipe(id: track.id, liked: store.liked(track), playNext: {
            store.player.enqueue(track, next: true)
            store.message(L("added.to.queue"))
        }, favorite: {
            if store.liked(track) { store.removeFavoriteWithUndo(track) }
            else { store.favorite(track) }
        })
    }
}

package extension View {
    func trackSwipeActions(_ track: Track) -> some View {
        modifier(TrackSwipeActions(track: track))
    }
}
