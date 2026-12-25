import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

struct HomeNewReleases: View {
    @Environment(Store.self) private var store
    @Environment(HomeScroll.self) private var home: HomeScroll?
    private var feed: ReleaseFeed { store.isDemo ? .demo : .shared }
    @State private var displayed: [NewRelease] = []
    @State private var hovering = false
    let width: CGFloat

    var body: some View {
        let releases = displayed.filter(feed.isAvailable)
        let inset: CGFloat = 12
        let visible = max(1, Int((width + 2 * inset) / 190))
        let step = max(110, (width + 2 * inset) / (CGFloat(visible) + 0.4))
        VStack(alignment: .leading, spacing: 0) {
            HomeHeading(L("releases.title"), page: .releaseNews, online: true)
            if feed.loading || feed.remaining > 0 {
                HStack(spacing: 8) {
                    if feed.loading {
                        RiffvelioLinearProgress(value: Double(feed.progressValue), total: Double(max(1, feed.progressTotal)))
                            .frame(width: 100)
                    }
                    Text(feed.loading ? feed.progressTitle : feed.failureTitle)
                        .font(.riffvelioCaption).foregroundStyle(Color.muted)
                    if !feed.loading, feed.remaining > 0 {
                        Button(L("retry")) { feed.start(catalog: store.catalog, years: store.releaseSearchYears, retry: true) }
                    }
                }.padding(.bottom, 8)
            }
            if !releases.isEmpty {
                CatalogCarousel(step: step, restorationID: "releases", initialOffset: home?.offset("releases") ?? 0) {
                    ForEach(Array(releases.prefix(10))) { release in
                        ReleaseCard(release: release, size: step - 2 * inset, directory: store.directory)
                            .padding(inset - 8)
                    }
                    Button { store.go(.releaseNews) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ReleaseCollectionArtwork(size: step - 2 * inset)
                                .shadow(color: .black.opacity(0.35), radius: 8)
                                .padding(.bottom, 6)
                            Text(L("all.releases")).font(.riffvelioBold)
                        }
                        .frame(width: step - 2 * inset, alignment: .leading)
                        .padding(inset)
                    }.buttonStyle(HoverButton()).handCursor()
                }
                .padding(.horizontal, -inset)
                .riffvelioHover { inside in
                    hovering = inside
                    if !inside { displayed = Array(feed.visible.prefix(10)) }
                }
            } else if !feed.loading && feed.remaining == 0 {
                Text(L("no.new.releases.yet")).font(.riffvelioCaption).foregroundStyle(Color.muted)
            }
        }
        .onChange(of: feed.visible, initial: true) { _, items in
            if !hovering { displayed = Array(items.prefix(10)) }
        }
    }
}

