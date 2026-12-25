import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct CatalogGrid: View {
    package enum Layout { case grid, carousel }

    package init(pages: [Page], width: CGFloat, layout: Layout = .grid, discography: Bool = false, carouselID: String? = nil) {
        self.pages = pages
        self.layout = layout
        self.discography = discography
        self.width = width
        self.carouselID = carouselID
    }

    @Environment(Store.self) private var store
    @Environment(HomeScroll.self) private var home: HomeScroll?
    let pages: [Page]
    let width: CGFloat
    let layout: Layout
    var discography = false
    let carouselID: String?

    package var body: some View {
        let catalog = store.catalog
        let n = max(2, Int(width / 168))
        let inset: CGFloat = 12
        let size = max(65, (width + 2 * inset) / CGFloat(n) - 2 * inset)
        Group {
            switch layout {
            case .carousel:
                let visible = max(1, Int((width + 2 * inset) / 190))
                let step = max(110, (width + 2 * inset) / (CGFloat(visible) + 0.4))
                CatalogCarousel(step: step, restorationID: carouselID, initialOffset: carouselID.flatMap { home?.offset($0) } ?? 0) {
                    ForEach(pages) { page in
                        card(page, catalog: catalog, size: step - 2 * inset, inset: inset)
                    }
                }
            case .grid:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: n),
                          alignment: .leading, spacing: 0) {
                    ForEach(pages) { page in
                        card(page, catalog: catalog, size: size, inset: inset)
                    }
                }
            }
        }
        .padding(.horizontal, -inset)
    }

    private func card(_ page: Page, catalog: Catalog, size: CGFloat, inset: CGFloat) -> some View {
        Button { store.go(page) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Cover(page: page, size: size).shadow(color: .black.opacity(0.35), radius: 8).padding(.bottom, 6)
                Text(MetadataPlaceholder.display(catalog.title(page))).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                if case .album(let key) = page {
                    Text(subtitle(catalog.albums[key] ?? [])).lineLimit(1).foregroundStyle(Color.muted)
                } else { Text(page.kind).foregroundStyle(Color.muted) }
            }.frame(width: size, alignment: .leading)
            .padding(inset).contentShape(Rectangle())
        }
        .modifier(CollectionHover(page: page, inset: inset, cardSize: size))
    }

    private func subtitle(_ tracks: [Track]) -> String {
        guard discography else { return MetadataPlaceholder.display(tracks.first?.creditedArtist ?? "") }
        let count = trackCount(tracks.count)
        guard let year = tracks.first?.year, year > 0 else { return count }
        return "\(year) • \(count)"
    }
}

package struct CatalogCarousel<Content: View>: View {
    package init(step: CGFloat, restorationID: String? = nil, initialOffset: CGFloat = 0, @ViewBuilder content: @escaping () -> Content) {
        self.step = step
        self.restorationID = restorationID
        self.content = content
        _position = State(initialValue: ScrollPosition(x: initialOffset))
    }
    let step: CGFloat
    let restorationID: String?
    @ViewBuilder let content: () -> Content
    @State private var position: ScrollPosition
    private struct Bounds: Equatable {
        var offset: CGFloat = 0
        var end: CGFloat = 0
    }
    @State private var bounds = Bounds()
    @State private var hovering = false

    package var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0, content: content)
                .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollPosition($position)
        .modifier(HomeHorizontalRestoration(section: restorationID))
        .onScrollGeometryChange(for: Bounds.self) { geometry in
            Bounds(offset: geometry.contentOffset.x, end: max(0, geometry.contentSize.width - geometry.containerSize.width))
        } action: { _, value in
            bounds = value
        }
        .overlay(alignment: .topLeading) {
            if hovering && bounds.offset > 1 { arrow(forward: false) }
        }
        .overlay(alignment: .topTrailing) {
            if hovering && bounds.offset < bounds.end - 1 { arrow(forward: true) }
        }
        .riffvelioHover { hovering = $0 }
    }

    private func arrow(forward: Bool) -> some View {
        Glyph(forward ? "chevron.right" : "chevron.left", forward ? L("next") : L("back"), side: 34) {
            let index = forward ? floor(bounds.offset / step + 0.01) + 1 : ceil(bounds.offset / step - 0.01) - 1
            withAnimation(.easeOut(duration: 0.22)) {
                position.scrollTo(x: min(bounds.end, max(0, index * step)))
            }
        }
        .background(Color.raised, in: Circle())
        .shadow(radius: 5)
        .padding(.horizontal, 12)
        .frame(height: step)
    }
}
