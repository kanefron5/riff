import RiffUI
import SwiftUI

extension Page {
    var collectionColors: (Color, Color) {
        switch self {
        case .favorites: return (Color(hex: 0x503b9c), Color(hex: 0x271c4b))
        case .replays: return (Color(hex: 0x9a395a), Color(hex: 0x41182a))
        case .artist: return (Color(hex: 0x545454), Color(hex: 0x282828))
        case .tracks: return (Color(hex: 0x227666), Color(hex: 0x123830))
        case .album: return (Color(hex: 0x504552), Color(hex: 0x282029))
        default: return (Color(hex: 0x46516f), Color(hex: 0x202534))
        }
    }
}

struct CollectionHeader: View {
    @Environment(Store.self) private var store
    let page: Page
    let content: CollectionContent
    let stats: HistoryStats
    let size: CGFloat

    var body: some View {
        let scheme = page.collectionColors
        let items = content.items
        let c = store.catalog
        let count = trackCount(items.count)
        let time = durationText(content.duration)
        return HStack(alignment: .bottom, spacing: 16) {
            Cover(page: page, size: size).shadow(color: .black.opacity(0.34), radius: 25, y: 7)
            VStack(alignment: .leading, spacing: 9) {
                if !page.isArtist { Text(page.kind).font(.riffMedium) }
                Text(c.title(page))
                    .font(.system(size: page.isArtist ? min(76, size * 0.47) : min(66, size * 0.36), weight: .heavy))
                    .tracking(-0.9).lineLimit(1).minimumScaleFactor(0.35)
                    .help(c.title(page))
                if page.isArtist {
                    Label("В вашей медиатеке", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.white, Color(hex: 0xbcefc9)).font(.riffBold)
                    let heard = content.listeningTime(stats)
                    Text(heard > 0 ? "\(count) • прослушано \(durationText(heard))" : "\(count) • \(time)")
                        .font(.riffLead).lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    HStack(spacing: 5) {
                        if page.isAlbum, let first = items.first {
                            let name = first.creditedArtist
                            if !c.items(.artist(name)).isEmpty { ArtistLink(name: name, color: .white).fontWeight(.bold) }
                            else { Text(name).bold() }
                            if first.year > 0 { Text("• \(first.year.formatted(.number.grouping(.never)))") }
                        } else {
                            Text(store.account.prefix(1).uppercased()).font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                                .frame(width: 24, height: 24).background(Color(hex: 0xb7d8c6), in: Circle())
                            Text(store.account).bold()
                        }
                        Text("• \(count), \(time)").foregroundStyle(.white.opacity(0.68))
                    }.font(.riffBody).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 2)
                }
            }.padding(.bottom, page.isArtist ? 6 : 0)
        }.padding(RiffLayout.panelInset).padding(.top, 27).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [scheme.0, scheme.1], startPoint: .top, endPoint: .bottom))
    }
}
