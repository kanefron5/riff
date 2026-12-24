import AVFAudio
import Foundation

/// Experimental file playback using Core Audio's scheduled file reader.
final class StreamingGainPrototype: @unchecked Sendable {
    var onFinish: (() -> Void)?
    var isPlaying: Bool { node.isPlaying }
    var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = min(1, max(0, volume)) } }
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let gain = AVAudioUnitEQ(numberOfBands: 0)
    private let file: AVAudioFile
    private var startFrame: AVAudioFramePosition = 0
    private var generation: UUID?
    private var correction: Float
    private var master: Float = 1
    private var enabled = true
    private var connected = false

    init(url: URL, correction: Double) throws {
        file = try AVAudioFile(forReading: url)
        self.correction = correction.isFinite ? Float(max(0, min(correction, 16))) : 1
        engine.attach(node)
        engine.attach(gain)
        try engine.connectNode(node, to: gain, format: file.processingFormat)
        try engine.connectNode(gain, to: engine.mainMixerNode, format: file.processingFormat)
        connected = true
        updateGain()
    }

    var duration: Double { Double(file.length) / file.processingFormat.sampleRate }

    var position: Double {
        guard let time = node.lastRenderTime, let playerTime = node.playerTime(forNodeTime: time) else {
            return Double(startFrame) / file.processingFormat.sampleRate
        }
        return min(duration, Double(startFrame + playerTime.sampleTime) / file.processingFormat.sampleRate)
    }

    func setGain(enabled: Bool, volume: Float) {
        self.enabled = enabled
        master = min(1, max(0, volume))
        updateGain()
    }

    private func updateGain() {
        let factor = enabled ? correction : 1
        gain.globalGain = factor > 0 ? 20 * log10(max(0.001, factor)) : -60
        engine.mainMixerNode.outputVolume = master
    }

    func play() throws {
        guard connected else { return }
        if !engine.isRunning { try engine.start() }
        if !node.isPlaying {
            if generation == nil { schedule() }
            try node.playAudio()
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

    func pause() { node.pause() }

    func setVolume(_ value: Float, fadeDuration: TimeInterval) {
        volume = value
    }

    func seek(_ seconds: Double) throws {
        guard seconds.isFinite, connected else { return }
        let playing = node.isPlaying
        generation = nil
        node.stop()
        startFrame = min(file.length, max(0, AVAudioFramePosition(seconds * file.processingFormat.sampleRate)))
        schedule()
        if playing { try play() }
    }

    func stop() {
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
