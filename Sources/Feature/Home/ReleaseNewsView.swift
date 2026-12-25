import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct ReleaseNewsView: View {
    package init() {}
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    private var feed: ReleaseFeed { store.isDemo ? .demo : .shared }
    @State private var grouping = Grouping.date
    @State private var period = ReleaseTimeWindow.all
    @State private var kinds = Set(ReleaseKind.allCases)
    @State private var sections: [SectionData] = []

    private enum Grouping: String, CaseIterable, Sendable {
    var title: String {
        switch self {
        case .date: return L("by.date")
        case .artist: return L("by.artist")
        }
    }

        case date
        case artist
    }

    private struct SectionData: Identifiable, Sendable {
        let id: String
        let title: String
        let releases: [NewRelease]
    }

    private struct Request: Equatable, Sendable {
        let releases: [NewRelease]
        let grouping: Grouping
        let period: ReleaseTimeWindow
        let kinds: Set<ReleaseKind>
    }

    private nonisolated static func build(_ request: Request) -> [SectionData] {
        let now = Date()
        let start = request.period.start(now: now)
        var groups = [String: [NewRelease]]()
        for (index, release) in request.releases.enumerated() {
            if index.isMultiple(of: 128), Task.isCancelled { return [] }
            guard let kind = release.kind, request.kinds.contains(kind) else { continue }
            if let start, !ReleaseDate.includes(release.date, since: start, through: now) { continue }
            let key = request.grouping == .date ? String(release.date.prefix(10)) : release.artist
            groups[key, default: []].append(release)
        }
        let keys = groups.keys.sorted {
            request.grouping == .date ? $0 > $1 : $0.localizedStandardCompare($1) == .orderedAscending
        }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        let display = DateFormatter()
        display.dateStyle = .long
        display.timeStyle = .none
        var result = [SectionData]()
        for key in keys {
            if Task.isCancelled { return [] }
            let title: String
            if request.grouping == .date, let date = parser.date(from: key) {
                title = display.string(from: date)
            } else {
                title = key
            }
            // The feed is already sorted by descending date.
            result.append(SectionData(id: key, title: title, releases: groups[key] ?? []))
        }
        return result
    }

    package var body: some View {
        let request = Request(releases: feed.visible, grouping: grouping, period: period, kinds: kinds)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            HStack(spacing: 8) {
                                CloudIndicator()
                                Text(L("releases.title")).font(.riffvelioHeading)
                            }
                            Spacer()
                            FilterMenu(ReleaseTimeWindow.allCases.map { ($0,  $0.title) },
                                       selection: $period, symbol: "calendar")
                        }
                        HStack(spacing: 12) {
                            SegmentedControl(Grouping.allCases.map { ($0,  $0.title) }, selection: $grouping)
                            Spacer()
                            ForEach(ReleaseKind.allCases, id: \.self) { kind in
                                Chip(title: kind.title, active: kinds.contains(kind)) {
                                    if kinds.contains(kind) { kinds.remove(kind) }
                                    else { kinds.insert(kind) }
                                }
                            }
                        }
                    }.id("release-news-top")
                    if feed.loading || feed.remaining > 0 {
                        HStack {
                            if feed.loading {
                                RiffvelioLinearProgress(value: Double(feed.progressValue), total: Double(max(1, feed.progressTotal)))
                                    .frame(width: 100)
                            }
                            Text(feed.loading ? feed.progressTitle : feed.failureTitle)
                                .foregroundStyle(Color.muted)
                            if !feed.loading, feed.remaining > 0 {
                                Button(L("retry")) { feed.start(catalog: store.catalog, years: store.releaseSearchYears, retry: true) }
                            }
                        }
                    }
                    if sections.isEmpty && !feed.loading && feed.remaining == 0 {
                        if kinds.count < ReleaseKind.allCases.count || period != .all {
                            HStack {
                                Text(L("no.releases.match.the.selected")).foregroundStyle(Color.muted)
                                Button(L("reset.filters")) {
                                    kinds = Set(ReleaseKind.allCases)
                                    period = .all
                                }.buttonStyle(HoverButton()).handCursor()
                            }
                        } else {
                            Text(L("no.new.releases.yet")).foregroundStyle(Color.muted)
                        }
                    }
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.releases) { release in detail(release) }
                        } header: {
                            Text(section.title).font(.riffvelioHeading)
                                .padding(.top, 8)
                        }
                    }
                }
                .padding(40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: grouping) { _, _ in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) { proxy.scrollTo("release-news-top", anchor: .top) }
            }
        }
        .task(id: request) {
            let work = Task.detached(priority: .userInitiated) { Self.build(request) }
            let result = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            sections = result
        }
    }

    private func detail(_ release: NewRelease) -> some View {
        Button {
            if let url = release.url { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                RemoteArtwork(url: store.releaseDiscoveryEnabled || store.isDemo ? release.artworkURL : nil, size: 64, directory: store.directory)
                VStack(alignment: .leading, spacing: 4) {
                    Text(release.title).font(.riffvelioLead).fontWeight(.semibold)
                    Text("\(release.artist) · \(release.type == "Single" ? L("single") : L("catalog.album.title")) · \(release.date)")
                        .font(.riffvelioCaption).foregroundStyle(Color.muted)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(Color.muted)
                    .help(L("open.in.musicbrainz"))
            }
            .padding(.leading, 8)
            .padding(.trailing, 16)
            .padding(.vertical, 8)
        }
        .buttonStyle(HoverButton(base: .raised))
        .handCursor()
    }
}
