import Foundation
import RiffvelioDomain

extension Player {
    enum Target: Equatable {
        case queued(Int)
        case recommendation(Mix)
    }

    @MainActor
    final class Recommendations {
        var suppressContinuation = false
        var recent = [Track]()
        var mixProgress = 0
        private var selection: Task<Void, Never>?
        var pending: Bool { selection != nil }

        func cancel() {
            selection?.cancel()
            selection = nil
        }

        func request<Result>(_ mode: Mix, current: Track? = nil,
                     suggest: @escaping (Mix, [Track]) async -> Result,
                     completion: @escaping (Result) -> Void) {
            cancel()
            var context = recent
            if let current, context.last?.id != current.id { context.append(current) }
            selection = Task {
                guard !Task.isCancelled else { return }
                let result = await suggest(mode, context)
                guard !Task.isCancelled else { return }
                selection = nil
                completion(result)
            }
        }

        func remember(_ track: Track) {
            recent.append(track)
            if recent.count > 64 { recent.removeFirst() }
        }

        // A cancelled prefetch must not advance the discovery counter.
        func accept(_ mode: Mix) {
            if mode.isWave || mode == .continuation {
                mixProgress = (mixProgress + 1) % 5
            }
        }
    }

    func nextTarget(automatic: Bool) -> Target? {
        if let position = lineup.nextIndex(repeating: repeatMode, automatic: automatic) {
            return .queued(position)
        }
        guard current != nil, repeatMode == .off else { return nil }
        if let mix, mix.isWave { return .recommendation(mix) }
        return autoContinue && !recommendations.suppressContinuation ? .recommendation(.continuation) : nil
    }
}
