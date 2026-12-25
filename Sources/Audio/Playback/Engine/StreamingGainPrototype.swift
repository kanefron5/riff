import RiffvelioDiagnostics
import AVFAudio
import Foundation

/// Experimental file playback using Core Audio's scheduled file reader.
final class StreamingGainPrototype: @unchecked Sendable {
    var onFinish: (() -> Void)?
    var onRecoveryFailed: (() -> Void)?
    var isPlaying: Bool { node.isPlaying }
    var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = min(1, max(0, volume)) } }
    let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let gain = AVAudioUnitEQ(numberOfBands: 0)
    private let file: AVAudioFile
    private let renderProbe: AudioRenderProbe
    private var renderTapInstalled = false
    private var diagnosticTrace: DiagnosticTrace?
    private var startFrame: AVAudioFramePosition = 0
    private var generation: UUID?
    private var correction: Float
    private var enabled = false
    private var connected = false
    private var wantsPlayback = false
    private var lastPosition = 0.0
    private var configurationObserver: NSObjectProtocol?
    private var recoveryID: UUID?

    init(url: URL, correction: Double, renderProbe: AudioRenderProbe = AudioRenderProbe()) throws {
        self.renderProbe = renderProbe
        file = try AVAudioFile(forReading: url)
        self.correction = correction.isFinite ? Float(max(0, min(correction, 16))) : 1
        engine.attach(node)
        engine.attach(gain)
        try engine.connectNode(node, to: gain, format: file.processingFormat)
        try engine.connectNode(gain, to: engine.mainMixerNode, format: file.processingFormat)
        let probe = renderProbe
        do {
            try engine.mainMixerNode.installAudioTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, time in
                var silent = !buffer.format.isInterleaved && buffer.frameLength > 0
                if silent {
                    for channel in 0..<Int(buffer.format.channelCount) {
                        switch buffer.channelData(channel) {
                        case .float(let samples):
                            for index in 0..<samples.count where abs(samples[index]) > 0.00001 {
                                silent = false
                                break
                            }
                        default: silent = false
                        }
                        if !silent { break }
                    }
                }
                probe.record(frameCount: UInt32(clamping: buffer.frameLength), sampleRate: buffer.format.sampleRate,
                             sampleTime: time.isSampleTimeValid ? time.sampleTime : nil, silent: silent)
            }
            renderTapInstalled = true
        } catch {
            Diagnostics.shared.log(.warning, .playbackRenderUnavailable, failure: .classify(error), stage: .render)
        }
        connected = true
        updateGain()
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.recoverConfiguration()
        }
    }

    deinit {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        renderProbe.stop()
        if renderTapInstalled { engine.mainMixerNode.removeTap(onBus: 0) }
    }

    func observeRender(trace: DiagnosticTrace?) {
        diagnosticTrace = trace
        if wantsPlayback && renderTapInstalled { renderProbe.start(trace: trace) }
    }

    var duration: Double { Double(file.length) / file.processingFormat.sampleRate }

    var position: Double {
        guard wantsPlayback else { return Double(startFrame) / file.processingFormat.sampleRate }
        guard let time = node.lastRenderTime, let playerTime = node.playerTime(forNodeTime: time) else {
            return lastPosition
        }
        let current = min(duration, Double(startFrame + playerTime.sampleTime) / file.processingFormat.sampleRate)
        lastPosition = current
        return current
    }

    var correctionDecibels: Float { gain.globalGain }

    func setNormalizationEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        updateGain()
    }

    private func updateGain() {
        let factor = enabled ? correction : 1
        gain.globalGain = factor > 0 ? 20 * log10(max(0.001, factor)) : -60
    }

    func play() throws {
        guard connected else { return }
        if !engine.isRunning { try engine.start() }
        if !node.isPlaying {
            if generation == nil { schedule() }
            try node.playAudio()
        }
        wantsPlayback = true
        if renderTapInstalled { renderProbe.start(trace: diagnosticTrace) }
    }

    // Core Audio stops the engine when the output device configuration changes.
    // The old schedule is no longer reliable after that stop.
    private func recoverConfiguration() {
        Diagnostics.shared.log(.info, .outputChanged)
        guard connected, wantsPlayback, !engine.isRunning else { return }
        let position = lastPosition
        let token = UUID()
        recoveryID = token
        generation = nil
        node.stop()
        startFrame = min(file.length, max(0, AVAudioFramePosition(position * file.processingFormat.sampleRate)))
        schedule()
        attemptRecovery(token, remaining: 3)
    }

    private func attemptRecovery(_ token: UUID, remaining: Int) {
        guard connected, wantsPlayback, recoveryID == token else { return }
        do {
            try play()
            Diagnostics.shared.log(.info, .playbackRecovered)
            recoveryID = nil
        } catch {
            guard remaining > 0 else {
                recoveryID = nil
                wantsPlayback = false
                onRecoveryFailed?()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.attemptRecovery(token, remaining: remaining - 1)
            }
        }
    }


    private func schedule() {
        let token = UUID()
        generation = token
        let remaining = max(0, file.length - startFrame)
        guard remaining > 0 else { return }
        node.scheduleSegment(file, startingFrame: startFrame,
                             frameCount: AVAudioFrameCount(min(remaining, Int64(UInt32.max))),
                             at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                self.node.stop()
                self.startFrame = 0
                self.generation = nil
                self.onFinish?()
            }
        }
    }

    func pause() {
        renderProbe.stop()
        guard wantsPlayback else { return }
        let pausedPosition = position
        wantsPlayback = false
        recoveryID = nil
        generation = nil
        node.stop()
        engine.stop()
        startFrame = min(file.length, max(0, AVAudioFramePosition(pausedPosition * file.processingFormat.sampleRate)))
        lastPosition = Double(startFrame) / file.processingFormat.sampleRate
    }

    func setVolume(_ value: Float, fadeDuration: TimeInterval) {
        volume = value
    }

    func seek(_ seconds: Double) throws {
        guard seconds.isFinite, connected else { return }
        let playing = node.isPlaying
        generation = nil
        node.stop()
        startFrame = min(file.length, max(0, AVAudioFramePosition(seconds * file.processingFormat.sampleRate)))
        lastPosition = Double(startFrame) / file.processingFormat.sampleRate
        schedule()
        if playing { try play() }
    }

    func stop() {
        renderProbe.stop()
        wantsPlayback = false
        recoveryID = nil
        generation = nil
        node.stop()
        engine.stop()
        startFrame = 0
    }

    func close() {
        stop()
        connected = false
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(gain)
    }
}
