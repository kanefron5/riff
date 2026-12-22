import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct ReleaseNewsView: View {
    package init() {}
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    private var feed: ReleaseFeed { .shared }
    @State private var grouping = Grouping.date

    private enum Grouping: String, CaseIterable {
        case date = "По дате"
        case artist = "По исполнителю"
    }

    private struct SectionData: Identifiable {
        let id: String
        let title: String
        let releases: [NewRelease]
    }

    private var sections: [SectionData] {
        let groups = Dictionary(grouping: feed.visible) { release in
            grouping == .date ? String(release.date.prefix(10)) : release.artist
        }
        let keys = groups.keys.sorted {
            grouping == .date ? $0 > $1 : $0.localizedStandardCompare($1) == .orderedAscending
        }
        return keys.map { key in
            SectionData(id: key, title: grouping == .date ? dateTitle(key) : key,
                        releases: (groups[key] ?? []).sorted {
                            $0.date == $1.date ? $0.title < $1.title : $0.date > $1.date
                        })
        }
    }

    private func dateTitle(_ value: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value) else { return value }
        return date.formatted(date: .long, time: .omitted)
    }

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Новые релизы").font(.riffHeading)
                SegmentedControl(Grouping.allCases.map { ($0, $0.rawValue) }, selection: $grouping)
                if feed.loading || feed.failure != nil {
                    HStack {
                        if feed.loading {
                            ProgressView(value: Double(feed.progressValue), total: Double(max(1, feed.progressTotal)))
                                .frame(width: 100)
                        }
                        Text(feed.progressTitle)
                            .foregroundStyle(Color.muted)
                        if !feed.loading, feed.failure != nil {
                            Button("Повторить") { feed.start(catalog: store.catalog, retry: true) }
                        }
                    }
                }
                if sections.isEmpty && !feed.loading && feed.failure == nil {
                    Text("Новых релизов пока нет").foregroundStyle(Color.muted)
                }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(section.title).font(.riffHeading)
                        ForEach(section.releases) { release in
                            detail(release)
                        }
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func detail(_ release: NewRelease) -> some View {
        Button {
            if let url = release.url { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                RemoteArtwork(url: release.artworkURL, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(release.title).font(.riffLead).fontWeight(.semibold)
                    Text("\(release.artist) · \(release.type == "Single" ? "Сингл" : "Альбом") · \(release.date)")
                        .font(.riffCaption).foregroundStyle(Color.muted)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(Color.muted)
                    .help("Открыть в MusicBrainz")
            }
            .padding(.leading, 8)
            .padding(.trailing, 16)
            .padding(.vertical, 8)
        }
        .buttonStyle(HoverButton(base: .raised))
        .handCursor()
    }
}
