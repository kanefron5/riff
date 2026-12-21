import AudioSupport
import Foundation
import RiffDomain

extension Library {
    package func analysisPlan(loudness: Bool, recommendations: Bool) throws -> AudioAnalysisPlan {
        let levels = loudness ? try loudnessEntries() : []
        let items = recommendations ? try indexItems() : []
        let gains = Dictionary(uniqueKeysWithValues: levels.compactMap { row in row.gain.map { (row.id, $0) } })
        let pending = Dictionary(uniqueKeysWithValues: levels.filter { $0.gain == nil }.map { ($0.id, $0) })
        let vectors = Dictionary(uniqueKeysWithValues: items.filter { !$0.ready }.map { ($0.id, $0) })
        // Reuse a bounded number of Core ML models, independent of the FFmpeg limit.
        let workers = (0..<min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))).map { _ in AudioIndexer() }
        return AudioAnalysisPlan(gains: gains, loudnessIDs: Set(pending.keys), recommendationIDs: Set(vectors.keys)) {
            [self] track, source, slot in
            try await workers[slot % workers.count].process(track, source: source, library: self,
                                                           level: pending[track.id], item: vectors[track.id])
        }
    }
}

private actor AudioIndexer {
    private var model: Discogs?

    private func predictor() throws -> Discogs {
        if let model { return model }
        let created = try Discogs()
        model = created
        return created
    }

    func process(_ track: Track, source: Source, library: Library, level: LoudnessEntry?,
                 item: IndexItem?) async throws -> AudioAnalysisResult {
        try Task.checkCancellation()
        var result = AudioAnalysisResult()
        guard let root = LibraryVolumes.resolve(source) else {
            result.offline = true
            return result
        }
        let url = root.appendingPathComponent(track.path)
        let stamp = item?.stamp ?? level?.stamp.components(separatedBy: "|").first
        guard let stamp else { return result }
        let file = IndexItem(id: track.id, stamp: stamp, ready: false)
        do {
            guard file.matches(url) else { throw LibraryScanner.interrupted }
            var windows: [Data]?
            if let level {
                do {
                    let output = try await LoudnessScan().run(url, sampling: item == nil ? nil : track.duration)
                    guard file.matches(url), LibraryVolumes.resolve(source) == root else { throw LibraryScanner.interrupted }
                    if item != nil { windows = output.windows }
                    result.gain = try await library.saveGain(output.gain, for: level)
                } catch {
                    try Task.checkCancellation()
                    // A broken full decode can still have readable excerpts.
                    guard item != nil, file.matches(url) else { throw error }
                }
            }
            if let item {
                try Task.checkCancellation()
                let worker = try predictor()
                let vector: [Float]?
                if let windows {
                    vector = try await worker.analyze(windows: windows)
                } else {
                    vector = try await worker.analyze(url, duration: track.duration)
                }
                guard file.matches(url), LibraryVolumes.resolve(source) == root else { throw LibraryScanner.interrupted }
                try await library.save(vector, for: item)
                result.indexed = true
            }
        } catch {
            try Task.checkCancellation()
            result.error = "\(track.title) · \(error.localizedDescription)"
        }
        return result
    }
}
