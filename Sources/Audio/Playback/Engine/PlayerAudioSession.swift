import AVFAudio
import Foundation
import RiffvelioDiagnostics

@MainActor
final class PlayerAudioSession {
    private var decoder: PlayerDecoder?
    private(set) var sourceURL: URL?
    private(set) var audio: PlayerAudio?

    func load(_ url: URL, convert: Bool, gain: Double?, streaming: Bool, trace: DiagnosticTrace, completion: @escaping @MainActor @Sendable (Result<PlayerAudio, Error>) -> Void) {
        let worker = PlayerDecoder()
        decoder = worker
        sourceURL = url
        // Process.waitUntilExit and potentially slow reads on USB never block UI.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try worker.open(url, convert: convert, gain: gain, streaming: streaming, trace: trace) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.decoder === worker else { return }
                self.decoder = nil
                completion(result)
            }
        }
    }

    func attach(_ file: PlayerAudio, url: URL, delegate: AVAudioPlayerDelegate) {
        audio = file
        sourceURL = url
        file.player.delegate = delegate
    }

    func releaseFile() {
        decoder?.cancel()
        decoder = nil
        sourceURL = nil
        audio?.player.delegate = nil
        audio?.player.stop()
        audio = nil
    }
}
