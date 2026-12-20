import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct CatalogGrid: View {
    package init(pages: [Page], width: CGFloat, singleRow: Bool = false, discography: Bool = false) {
        self.pages = pages
        self.singleRow = singleRow
        self.discography = discography
        self.width = width
    }

    @Environment(Store.self) private var store
    let pages: [Page]
    let width: CGFloat
    var singleRow = false
    var discography = false

    package var body: some View {
        let catalog = store.catalog
        let n = max(2, Int(width / 168))
        let inset: CGFloat = 12
        let size = max(65, (width + 2 * inset) / CGFloat(n) - 2 * inset)
        Group {
            if singleRow {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(pages.prefix(n)) { page in
                        card(page, catalog: catalog, size: size, inset: inset)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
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
                Text(catalog.title(page)).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                if case .album(let key) = page {
                    Text(subtitle(catalog.albums[key] ?? [])).lineLimit(1).foregroundStyle(Color.muted)
                } else { Text(page.kind).foregroundStyle(Color.muted) }
            }.frame(width: size, alignment: .leading)
            .padding(inset).contentShape(Rectangle())
        }
        .modifier(CollectionHover(page: page, inset: inset, cardSize: size))
    }

    private func subtitle(_ tracks: [Track]) -> String {
        guard discography else { return tracks.first?.creditedArtist ?? "" }
        let count = trackCount(tracks.count)
        guard let year = tracks.first?.year, year > 0 else { return count }
        return "\(year) • \(count)"
    }
}
