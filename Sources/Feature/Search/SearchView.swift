import RiffvelioLocalization
import AppState
import CollectionFeature
import MusicUI
import RiffvelioUI
import RiffvelioDomain
import SwiftUI

package struct SearchView: View {
    package init() {}

    @Environment(Store.self) private var store
    @Environment(\.navigationPreview) private var preview
    @State private var model = SearchViewModel()

    package var body: some View {
        let catalog = store.catalog
        let query = preview?.searchQuery ?? store.query
        CollectionView(results: model.results, revision: model.revision, loading: model.loading || model.completedQuery != query, lyricIDs: model.lyricIDs) {
            HStack(spacing: 8) {
                if !model.remoteIDs.isEmpty { CloudIndicator() }
                Text(query.isEmpty ? L("search.library") : L("search.results"))
                    .font(.system(size: 28, weight: .bold))
            }.padding(.horizontal, 20).padding(.top, 24)
            searchMatches
        }
        .task(id: query + catalog.revision.uuidString + String(store.onlineLyricSearch)) {
            await model.search(query, catalog: catalog, store: store)
        }
    }

    @ViewBuilder private var searchMatches: some View {
        let links = store.catalog.searchLinks(preview?.searchQuery ?? store.query)
        if !links.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(links) { p in
                        QuickLink(page: p).frame(width: 175).help(p.kind)
                    }
                }
            }.scrollIndicators(.hidden).padding(.horizontal, 20).padding(.top, 16)
        }
    }
}
