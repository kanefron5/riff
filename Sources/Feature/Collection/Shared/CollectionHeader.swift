import RiffvelioLocalization
import AppState
import MusicUI
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

struct CollectionHeader: View {
    @Environment(Store.self) private var store
    let page: Page
    let content: CollectionContent
    let stats: HistoryStats
    let size: CGFloat
    let scheme: (Color, Color)

    var body: some View {
        let items = content.items
        let c = store.catalog
        let count = trackCount(items.count)
        let time = durationText(content.duration)
        return HStack(alignment: .bottom, spacing: 16) {
            Cover(page: page, size: size).shadow(color: .black.opacity(0.34), radius: 25, y: 7)
            VStack(alignment: .leading, spacing: 9) {
                if !page.isArtist { Text(page.kind).font(.riffvelioMedium) }
                Text(c.title(page))
                    .font(.system(size: page.isArtist ? min(76, size * 0.47) : min(66, size * 0.36), weight: .heavy))
                    .tracking(-0.9).lineLimit(1).minimumScaleFactor(0.35)
                    .help(c.title(page))
                if page.isArtist {
                    Label(L("in.your.library"), systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.white, Color(hex: 0xbcefc9)).font(.riffvelioBold)
                    let heard = content.listeningTime(stats)
                    Text(heard > 0 ? L("history.listened.summary", [String(describing: count), String(describing: durationText(heard))]) : "\(count) • \(time)")
                        .font(.riffvelioLead).lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    HStack(spacing: 5) {
                        if page.isAlbum, let first = items.first {
                            let name = first.creditedArtist
                            if !c.items(.artist(name)).isEmpty { ArtistLink(name: name, color: .white, hoverColor: .white).fontWeight(.bold) }
                            else { Text(name).bold() }
                            if first.year > 0 { Text("• \(first.year.formatted(.number.grouping(.never)))") }
                        } else {
                            Text(store.account.prefix(1).uppercased()).font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                                .frame(width: 24, height: 24).background(Color(hex: 0xb7d8c6), in: Circle())
                            Text(store.account).bold()
                        }
                        Text("• \(count), \(time)").foregroundStyle(.white.opacity(0.68))
                    }.font(.riffvelioBody).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 2)
                }
            }.padding(.bottom, page.isArtist ? 6 : 0)
        }.padding(RiffvelioLayout.panelInset).padding(.top, 27).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(LinearGradient(colors: [scheme.0, scheme.1], startPoint: .top, endPoint: .bottom))
    }
}
