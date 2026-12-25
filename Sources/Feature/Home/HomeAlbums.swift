import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import SwiftUI

struct HomeAlbums: View {
    @Environment(Store.self) private var store
    let first: Track
    let width: CGFloat
    let now: Date

    private struct Request: Equatable {
        let catalog: UUID
        let online: Set<String>
        let period: AlbumPicks.Period
        let listens: Int
        let latest: String?
        let audioRevision: Int
        let established: Bool
    }

    @State private var picks: AlbumPicks?

    var body: some View {
        let request = store.recommendations && !store.resetting ? Request(
            catalog: store.catalog.revision, online: Set(store.sources.filter(\.online).map(\.id)),
            period: .init(now, calendar: .current), listens: store.listens.count,
            latest: store.listens.first?.id, audioRevision: store.audioRevision,
            established: (store.listens.first?.seconds ?? 0) >= 30
        ) : nil
        let featured = first.albumKey
        let suggested = request == nil ? [] : (picks?.keys ?? []).filter {
            $0 != featured && store.catalog.albums[$0] != nil
        }
        let recent = store.catalog.albumKeys.lazy.filter { $0 != featured && !suggested.contains($0) }.prefix(10)
        let recentFirst = AlbumPicks.recentFirst(added: first.added, now: now)
        VStack(alignment: .leading, spacing: 0) {
            if recentFirst { spotlight }
            if !suggested.isEmpty {
                HomeHeading(L("music.for.you"))
                CatalogGrid(pages: suggested.map(Page.album), width: width, layout: .carousel, carouselID: "suggested")
            }
            if !recentFirst { spotlight }
            if !recent.isEmpty {
                HomeHeading(L("home.recentAlbums.title"), page: .albums)
                CatalogGrid(pages: recent.map(Page.album), width: width, layout: .carousel, carouselID: "recent")
            }
        }
        .task(id: request) {
            guard let request, !request.online.isEmpty else { picks = nil; return }
            do {
                let vectors = try await store.albumVectors()
                try Task.checkCancellation()
                let result = try await AlbumPicks.rank(catalog: store.catalog, history: store.listens,
                                                      vectors: vectors, online: request.online, now: now, excluding: featured)
                try Task.checkCancellation()
                picks = result
            } catch {
                if !Task.isCancelled { picks = nil }
            }
        }
    }

    private var spotlight: some View {
        FeaturedAlbum(track: first, width: width).padding(.top, 32)
    }
}
