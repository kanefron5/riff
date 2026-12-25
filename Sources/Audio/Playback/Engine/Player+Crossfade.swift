import AVFAudio
import Foundation
import RiffDomain

extension Player {
    struct Incoming {
        let track: Track
        let url: URL
        let file: PlayerAudio
        let target: Target
    }

    final class Fade {
        fileprivate var preparation: Task<Void, Never>?
        fileprivate var preloader: PlayerDecoder?
        fileprivate var incoming: Incoming?
        fileprivate var overlap = 0.0
    }

    var overlap: Double { fade.overlap }

    func takeIncoming() -> Incoming? {
        guard overlap > 0, let next = fade.incoming, next.file.player.isPlaying,
              resolve(next.track) == next.url else { return nil }
        fade.incoming = nil
        return next
    }

    func pauseIncoming() { fade.incoming?.file.player.pause() }

    func resumeIncoming() {
        if overlap > 0, fade.incoming?.file.player.play() != true { cancelFade() }
    }

    func cancelFade() {
        fade.preparation?.cancel()
        fade.preparation = nil
        fade.preloader?.cancel()
        fade.preloader = nil
        fade.incoming?.file.player.stop()
        fade.incoming = nil
        fade.overlap = 0
        updateVolumes()
    }

    func updateVolumes(ramp: TimeInterval = 0) {
        let fraction = fade.overlap > 0 ? min(1, max(0, 1 - (duration - elapsed) / fade.overlap)) : 0
        let normalized = normalizationEnabled
        let master = volume
        func level(_ file: PlayerAudio) -> Double {
            file.player.setNormalizationEnabled(normalized)
            if file.player.isStreaming { return master }
            return master * file.effectiveGain(volume: master, enabled: normalized) / file.preamp
        }
        if let audio {
            audio.player.setVolume(Float(level(audio) * (1 - fraction)), fadeDuration: ramp)
        }
        if let incoming = fade.incoming {
            incoming.file.player.volume = Float(level(incoming.file) * fraction)
        }
    }

    var tickInterval: UInt64 {
        if fade.overlap > 0 { return 20_000_000 }
        if crossfade > 0 && duration - elapsed <= Double(crossfade) + 1 { return 50_000_000 }
        return 250_000_000
    }

    func tickFade() {
        if fade.overlap > 0 {
            if fade.incoming?.file.player.isPlaying == true { updateVolumes() }
            else { cancelFade() }
            return
        }
        let remaining = duration - elapsed
        guard crossfade > 0, remaining > 0, remaining <= Double(crossfade) + 5 else { return }
        if fade.preparation == nil {
            guard let target = nextTarget(automatic: true), target != .queued(index) else { return }
            let worker = PlayerDecoder()
            fade.preloader = worker
            fade.preparation = Task {
                let candidate: Track?
                switch target {
                case .queued(let position):
                    guard !Task.isCancelled, queue.indices.contains(position) else { return }
                    candidate = queue[position]
                case .recommendation(let mode):
                    candidate = await suggest(mode, recommendations.recent)
                }
                guard !Task.isCancelled, let track = candidate, let url = resolve(track) else { return }
                let boost = gain(track)
                let streaming = streamingGain
                let file = await Task.detached(priority: .userInitiated) {
                    try? worker.open(url, gain: boost, streaming: streaming)
                }.value
                guard !Task.isCancelled, let file else { return }
                fade.incoming = Incoming(track: track, url: url, file: file, target: target)
            }
        }
        guard let incoming = fade.incoming else { return }
        let player = incoming.file.player
        guard remaining <= min(Double(crossfade), duration / 2, player.duration / 2),
              resolve(incoming.track) == incoming.url else { return }
        player.setNormalizationEnabled(normalizationEnabled)
        player.volume = 0
        guard player.play() else { fade.incoming = nil; return }
        fade.overlap = remaining
        updateVolumes()
    }
}
