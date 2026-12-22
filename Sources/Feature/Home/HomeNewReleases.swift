import AppState
import MusicUI
import RiffDomain
import RiffUI
import SwiftUI

struct HomeNewReleases: View {
    @Environment(Store.self) private var store
    private var feed: ReleaseFeed { .shared }
    @State private var displayed: [NewRelease] = []
    @State private var hovering = false
    let width: CGFloat

    var body: some View {
        let releases = displayed.filter(feed.isAvailable)
        let inset: CGFloat = 12
        let visible = max(1, Int((width + 2 * inset) / 190))
        let step = max(110, (width + 2 * inset) / (CGFloat(visible) + 0.4))
        VStack(alignment: .leading, spacing: 0) {
            HomeHeading("Новые релизы", page: .releaseNews)
            if feed.loading || feed.failure != nil {
                HStack(spacing: 8) {
                    if feed.loading {
                        ProgressView(value: Double(feed.progressValue), total: Double(max(1, feed.progressTotal)))
                            .frame(width: 100)
                    }
                    Text(feed.progressTitle)
                        .font(.riffCaption).foregroundStyle(Color.muted)
                    if !feed.loading, feed.failure != nil {
                        Button("Повторить") { feed.start(catalog: store.catalog, retry: true) }
                    }
                }.padding(.bottom, 8)
            }
            if !releases.isEmpty {
                CatalogCarousel(step: step) {
                    ForEach(Array(releases.prefix(10))) { release in
                        ReleaseCard(release: release, size: step - 2 * inset)
                            .padding(inset - 8)
                    }
                    Button { store.go(.releaseNews) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack {
                                Color.raised
                                Image(systemName: "arrow.right.circle")
                                    .font(.system(size: 32)).foregroundStyle(Color.muted)
                            }
                            .frame(width: step - 2 * inset, height: step - 2 * inset)
                            .clipShape(RoundedRectangle(cornerRadius: RiffLayout.artworkRadius))
                            .padding(.bottom, 6)
                            Text("Все релизы").font(.riffBold)
                        }
                        .frame(width: step - 2 * inset, alignment: .leading)
                        .padding(inset)
                    }.buttonStyle(HoverButton()).handCursor()
                }
                .padding(.horizontal, -inset)
                .onHover { inside in
                    hovering = inside
                    if !inside { displayed = Array(feed.visible.prefix(10)) }
                }
            } else if !feed.loading && feed.failure == nil {
                Text("Новых релизов пока нет").font(.riffCaption).foregroundStyle(Color.muted)
            }
        }
        .onChange(of: feed.visible, initial: true) { _, items in
            if !hovering { displayed = Array(items.prefix(10)) }
        }
    }
}

