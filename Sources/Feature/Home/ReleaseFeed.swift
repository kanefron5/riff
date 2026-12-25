import RiffvelioLocalization
import Foundation
import Observation
import RiffvelioDomain
import RiffvelioNetwork

@Observable @MainActor
final class ReleaseFeed {
    static let shared = ReleaseFeed()
    static let demo = ReleaseFeed()
    private let provider: NewReleaseProvider

    init(provider: NewReleaseProvider = .shared) {
        self.provider = provider
    }

    func configure(catalog: Catalog, years: Int, loaded: Bool, enabled: Bool, demo: Bool) {
        guard loaded, enabled, !demo else {
            stop()
            return
        }
        start(catalog: catalog, years: years)
    }

    func seedDemo(directory: URL, now: Date = Date()) {
        let entries = [("Adele", "New Horizons"), ("Daft Punk", "Neon Signals"),
                       ("The Weeknd", "Midnight Drive"), ("Queen", "Golden Hour"),
                       ("Taylor Swift", "Daylight Stories"), ("Radiohead", "Open Skies")]
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        releases = entries.enumerated().map { index, entry in
            NewRelease(id: "demo-release-\(index)", artist: entry.0, title: entry.1,
                       date: date.string(from: now.addingTimeInterval(Double(-index * 86400))), type: "Album",
                       localArtwork: directory.appendingPathComponent("Artwork/demo-\(index + 5).png"))
        }
        visible = releases
    }
    private(set) var releases: [NewRelease] = []
    private(set) var visible: [NewRelease] = []
    private(set) var loading = false
    private(set) var checked = 0
    private(set) var total = 0
    private(set) var failure: String?
    private(set) var remaining = 0
    private(set) var refreshing = false
    private(set) var updated = 0
    private(set) var updateTotal = 0
    private var artists: [String] = []
    private var searchYears = ReleaseSearchDepth.standard
    private var depths: [String: Int] = [:]
    private var completed: [String: [NewRelease]] = [:]
    private var dates: [String: Date] = [:]
    private var libraryRevision: UUID?
    private var albumKeys = Set<String>()
    private var singleKeys = Set<String>()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var nextScan = Date.distantFuture
    @ObservationIgnored private var active = false

    func stop() {
        active = false
        generation = UUID()
        task?.cancel()
        task = nil
        timer?.cancel()
        timer = nil
        nextScan = .distantFuture
        artists = []
        completed = [:]
        dates = [:]
        depths = [:]
        libraryRevision = nil
        releases = []
        visible = []
        loading = false
        refreshing = false
        checked = 0
        total = 0
        remaining = 0
        failure = nil
        updated = 0
        updateTotal = 0
    }

    var failureTitle: String {
        checked == total ? L("could.not.update", [String(describing: remaining)]) : L("could.not.check", [String(describing: remaining)])
    }

    var progressValue: Int { refreshing ? updated : checked }
    var progressTotal: Int { refreshing ? updateTotal : total }
    var progressTitle: String {
        L("of", [String(describing: refreshing ? L("releases.updated") : L("checked")), String(describing: progressValue), String(describing: progressTotal)])
    }

    func start(catalog: Catalog, years: Int, retry: Bool = false) {
        guard !retry || active else { return }
        active = true
        let catalogChanged = libraryRevision != catalog.revision
        if catalogChanged {
            var albums = Set<String>()
            var singles = Set<String>()
            for track in catalog.tracks {
                for artist in NewRelease.libraryArtists(for: track) {
                    albums.insert(Self.key(artist, track.album))
                    singles.insert(Self.key(artist, track.title))
                }
            }
            albumKeys = albums
            singleKeys = singles
            libraryRevision = catalog.revision
        }
        let names = Array(Set(catalog.tracks.map(\.creditedArtist)))
            .filter { !$0.isEmpty && $0 != MetadataPlaceholder.artist }.sorted()
        if timer == nil {
            timer = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    if !Task.isCancelled, !loading, Date() >= nextScan { scan() }
                }
            }
        }
        let depth = ReleaseSearchDepth.validated(years)
        let depthChanged = depth != searchYears
        searchYears = depth
        if catalogChanged || depthChanged { updateVisible() }
        guard retry || names != artists || depthChanged else { return }
        if names != artists {
            task?.cancel()
            generation = UUID()
            artists = names
            let valid = Set(names)
            completed = completed.filter { valid.contains($0.key) }
            dates = dates.filter { valid.contains($0.key) }
            depths = depths.filter { valid.contains($0.key) }
            total = names.count
            checked = completed.count
            publish()
        }
        scan()
    }

    private func scan() {
        guard !artists.isEmpty else {
            loading = false
            refreshing = false
            remaining = 0
            failure = nil
            nextScan = .distantFuture
            return
        }
        task?.cancel()
        generation = UUID()
        let current = generation
        let names = artists
        loading = true
        failure = nil
        remaining = 0
        task = Task {
            let cache = await provider.cached(artists: names)
            guard generation == current else { return }
            for (artist, entry) in cache where entry.date > (dates[artist] ?? .distantPast) {
                completed[artist] = entry.releases
                dates[artist] = entry.date
                depths[artist] = entry.years
            }
            checked = completed.count
            publish()
            let now = Date()
            let depth = searchYears
            let pending = names.filter {
                guard let date = dates[$0], (depths[$0] ?? 0) >= depth else { return true }
                return now.timeIntervalSince(date) >= NewReleaseProvider.refreshInterval
            }
            refreshing = checked == total
            updated = 0
            updateTotal = pending.count
            if !pending.isEmpty {
                await provider.fetch(artists: pending, years: depth, success: { artist, entry in
                    await MainActor.run {
                        guard self.generation == current else { return }
                        self.completed[artist] = entry.releases
                        self.dates[artist] = entry.date
                        self.depths[artist] = entry.years
                        self.checked = self.completed.count
                        self.updated += 1
                    }
                }, failure: { _, message in
                    await MainActor.run {
                        guard self.generation == current else { return }
                        self.failure = message
                    }
                })
            }
            guard generation == current else { return }
            publish()
            let finished = Date()
            remaining = names.filter {
                guard let date = dates[$0], (depths[$0] ?? 0) >= depth else { return true }
                return finished.timeIntervalSince(date) >= NewReleaseProvider.refreshInterval
            }.count
            if remaining == 0 { failure = nil }
            loading = false
            refreshing = false
            let interval = NewReleaseProvider.refreshInterval
            if remaining > 0 {
                nextScan = Date().addingTimeInterval(interval)
            } else {
                nextScan = dates.values.min()?.addingTimeInterval(interval) ?? Date().addingTimeInterval(interval)
            }
        }
    }

    private func publish() {
        var seen = Set<String>()
        releases = completed.values.flatMap { $0 }.filter { seen.insert($0.id).inserted }.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            if $0.title != $1.title { return $0.title < $1.title }
            return $0.id < $1.id
        }
        updateVisible()
    }

    private static func key(_ artist: String, _ title: String) -> String {
        NewRelease.normalized(artist) + "\u{1f}" + NewRelease.normalizedTitle(title)
    }

    func isAvailable(_ release: NewRelease) -> Bool {
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .year, value: -searchYears, to: now) ?? now
        return isAvailable(release, since: cutoff, through: now)
    }

    private func isAvailable(_ release: NewRelease, since cutoff: Date, through now: Date) -> Bool {
        guard ReleaseDate.includes(release.date, since: cutoff, through: now) else { return false }
        let key = Self.key(release.artist, release.title)
        return !albumKeys.contains(key) && !(release.type == "Single" && singleKeys.contains(key))
    }

    private func updateVisible() {
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .year, value: -searchYears, to: now) ?? now
        visible = releases.filter { isAvailable($0, since: cutoff, through: now) }
    }
}
