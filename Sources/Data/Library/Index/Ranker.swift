import Foundation
import RiffvelioDomain

actor Ranker: TrackRanking {
    private let library: Library

    init(library: Library) { self.library = library }

    func ranked(_ mode: Mix, limit: Int, catalog: Catalog, sources: [Source],
                history: [Listen], recent: [Track], discover: Bool) async throws -> [Track] {
        let vectors = try await library.recommendationVectors()
        try Task.checkCancellation()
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
