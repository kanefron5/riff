import AVFAudio
import Foundation
import RiffvelioDiagnostics

/// Common controls for the production player and the experimental file engine.
final class PlaybackFile: @unchecked Sendable {
    let url: URL
    private let native: AVAudioPlayer?
    private let stream: StreamingGainPrototype?
    weak var delegate: AVAudioPlayerDelegate? {
        didSet {
            native?.delegate = delegate
            stream?.onFinish = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    (self.delegate as? Player)?.streamFinished(self)
                }
            }
            stream?.onRecoveryFailed = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    (self.delegate as? Player)?.streamRecoveryFailed(self)
                }
            }
        }
    }

    init(url: URL, streamingGain: Double? = nil) throws {
        self.url = url
        if let streamingGain {
            stream = try StreamingGainPrototype(url: url, correction: streamingGain)
            native = nil
        } else {
            let player = try AVAudioPlayer(contentsOf: url)
            native = player
            stream = nil
        }
    }

    var isStreaming: Bool { stream != nil }
    func observeRender(trace: DiagnosticTrace?) {
        if let stream { stream.observeRender(trace: trace) }
        else { Diagnostics.shared.log(.info, .playbackRenderUnavailable, trace: trace, stage: .render) }
    }
    var correctionDecibels: Float? { stream?.correctionDecibels }

    func setNormalizationEnabled(_ enabled: Bool) {
        stream?.setNormalizationEnabled(enabled)
    }

    func matches(_ player: AVAudioPlayer) -> Bool { native === player }

    var duration: Double { native?.duration ?? stream?.duration ?? 0 }
    var isPlaying: Bool { native?.isPlaying ?? stream?.isPlaying ?? false }
    var currentTime: Double {
        get { native?.currentTime ?? stream?.position ?? 0 }
        set {
            if let native { native.currentTime = newValue }
            else { try? stream?.seek(newValue) }
        }
    }
    var volume: Float {
        get { native?.volume ?? stream?.volume ?? 1 }
        set { if let native { native.volume = newValue } else { stream?.volume = newValue } }
    }
    func play() -> Bool {
        if let native { return native.play() }
        do { try stream?.play(); return stream != nil } catch { return false }
    }
    func pause() { native?.pause(); stream?.pause() }
    func stop() { native?.stop(); stream?.close() }
    func setVolume(_ value: Float, fadeDuration: TimeInterval) {
        native?.setVolume(value, fadeDuration: fadeDuration)
        stream?.setVolume(value, fadeDuration: fadeDuration)
    }
}
