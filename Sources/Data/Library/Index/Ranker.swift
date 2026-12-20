import Foundation
import RiffDomain

actor Ranker: TrackRanking {
    private var vectors = [String:[Float]]()
    private var revision = -1

    func ranked(_ mode: Mix, limit: Int, directory: URL, revision: Int, catalog: Catalog, sources: [Source],
              history: [Listen], recent: [Track], discover: Bool) throws -> [Track] {
        try Task.checkCancellation()
        if self.revision != revision {
            vectors = try LibrarySQLite(url: directory.appendingPathComponent("Library.sqlite")).audioVectors()
            self.revision = revision
        }
        let roots = Dictionary(uniqueKeysWithValues: sources.filter(\.online).compactMap { source in
            LibraryVolumes.resolve(source).map { (source.id,$0) }
        })
        let ranked = Taste.rank(mode, catalog: catalog, vectors: vectors, online: Set(roots.keys),
                                history: history, recent: recent, discover: discover)
        return Array(ranked.lazy.filter { track in
            guard let url = roots[track.sourceID]?.appendingPathComponent(track.path) else { return false }
            return FileManager.default.isReadableFile(atPath: url.path)
        }.prefix(limit))
    }
}
