import Foundation
import Observation
import RiffDomain
import RiffNetwork

@Observable @MainActor
final class ReleaseFeed {
    static let shared = ReleaseFeed()
    private(set) var releases: [NewRelease] = []
    private(set) var loading = false
    private(set) var checked = 0
    private(set) var total = 0
    private(set) var failure: String?
    private(set) var refreshing = false
    private(set) var updated = 0
    private(set) var updateTotal = 0
    private var artists: [String] = []
    private var completed: [String: [NewRelease]] = [:]
    private var dates: [String: Date] = [:]
    private var libraryRevision: UUID?
    private var albumKeys = Set<String>()
    private var singleKeys = Set<String>()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var nextScan = Date.distantFuture

    var progressValue: Int { refreshing ? updated : checked }
    var progressTotal: Int { refreshing ? updateTotal : total }
    var progressTitle: String {
        "\(refreshing ? "Обновлено" : "Проверено"): \(progressValue) из \(progressTotal)"
    }

    func start(catalog: Catalog, retry: Bool = false) {
        if libraryRevision != catalog.revision {
            var albums = Set<String>()
            var singles = Set<String>()
            for track in catalog.tracks {
                albums.insert(Self.key(track.creditedArtist, track.album))
                albums.insert(Self.key(track.artist, track.album))
                singles.insert(Self.key(track.artist, track.title))
            }
            albumKeys = albums
            singleKeys = singles
            libraryRevision = catalog.revision
        }
        let names = Array(Set(catalog.tracks.map(\.creditedArtist)))
            .filter { !$0.isEmpty && $0 != "Неизвестный исполнитель" }.sorted()
        if timer == nil {
            timer = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    if !Task.isCancelled, !loading, Date() >= nextScan { scan() }
                }
            }
        }
        guard retry || names != artists else { return }
        if names != artists {
            task?.cancel()
            generation = UUID()
            artists = names
            let valid = Set(names)
            completed = completed.filter { valid.contains($0.key) }
            dates = dates.filter { valid.contains($0.key) }
            total = names.count
            checked = completed.count
            publish()
        }
        scan()
    }

    private func scan() {
        guard !artists.isEmpty else { loading = false; nextScan = .distantFuture; return }
        task?.cancel()
        generation = UUID()
        let current = generation
        let names = artists
        loading = true
        failure = nil
        task = Task {
            let cache = await NewReleaseProvider.shared.cached(artists: names)
            guard generation == current else { return }
            for (artist, entry) in cache where entry.date > (dates[artist] ?? .distantPast) {
                completed[artist] = entry.releases
                dates[artist] = entry.date
            }
            checked = completed.count
            publish()
            let now = Date()
            let pending = names.filter {
                guard let date = dates[$0] else { return true }
                return now.timeIntervalSince(date) >= NewReleaseProvider.refreshInterval
            }
            refreshing = checked == total
            updated = 0
            updateTotal = pending.count
            if !pending.isEmpty {
                await NewReleaseProvider.shared.fetch(artists: pending, success: { artist, entry in
                    await MainActor.run {
                        guard self.generation == current else { return }
                        self.completed[artist] = entry.releases
                        self.dates[artist] = entry.date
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
            loading = false
            refreshing = false
            let interval = NewReleaseProvider.refreshInterval
            if failure != nil {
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
    }

    private static func key(_ artist: String, _ title: String) -> String {
        NewRelease.normalized(artist) + "\u{1f}" + NewRelease.normalized(title)
    }

    func isAvailable(_ release: NewRelease) -> Bool {
        let key = Self.key(release.artist, release.title)
        return !albumKeys.contains(key) && !(release.type == "Single" && singleKeys.contains(key))
    }

    var visible: [NewRelease] { releases.filter(isAvailable) }
}
