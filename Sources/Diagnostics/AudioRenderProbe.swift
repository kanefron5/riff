import Foundation
import Synchronization

/// Collects counters in the render callback. No audio samples leave the callback.
package final class AudioRenderProbe: @unchecked Sendable {
    private let active = Atomic<Bool>(false)
    private let arrival = Atomic<UInt64>(0)
    private let expected = Atomic<UInt64>(0)
    private let sampleEnd = Atomic<Int64>(Int64.min)
    private let buffers = Atomic<UInt64>(0)
    private let frames = Atomic<UInt64>(0)
    private let silent = Atomic<UInt64>(0)
    private let maxGap = Atomic<UInt64>(0)
    private let maxDiscontinuity = Atomic<UInt64>(0)
    private let silenceRun = Atomic<UInt64>(0)
    private let longestSilence = Atomic<UInt64>(0)
    private let silenceEnded = Atomic<UInt64>(0)
    private let queue = DispatchQueue(label: "dev.riffvelio.audio-render-probe", qos: .utility)
    private let journal: Diagnostics
    private var timer: DispatchSourceTimer?
    private var trace: DiagnosticTrace?
    private var started: UInt64 = 0
    private var lastReport: UInt64 = 0
    private var lastMissingReport: UInt64 = 0

    package init(journal: Diagnostics = .shared) { self.journal = journal }

    package func start(trace: DiagnosticTrace?) {
        queue.sync { [self] in
            if let trace { self.trace = trace }
            guard timer == nil else { return }
            arrival.store(0, ordering: .relaxed)
            expected.store(0, ordering: .relaxed)
            sampleEnd.store(Int64.min, ordering: .relaxed)
            buffers.store(0, ordering: .relaxed)
            frames.store(0, ordering: .relaxed)
            silent.store(0, ordering: .relaxed)
            maxGap.store(0, ordering: .relaxed)
            maxDiscontinuity.store(0, ordering: .relaxed)
            silenceRun.store(0, ordering: .relaxed)
            longestSilence.store(0, ordering: .relaxed)
            silenceEnded.store(0, ordering: .relaxed)
            started = DispatchTime.now().uptimeNanoseconds
            lastReport = started
            lastMissingReport = 0
            active.store(true, ordering: .releasing)
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(50))
            source.setEventHandler { [weak self] in self?.report() }
            timer = source
            source.resume()
        }
    }

    package func stop() {
        let stopped = DispatchTime.now().uptimeNanoseconds
        queue.async { [self] in
            guard timer != nil else { return }
            active.store(false, ordering: .releasing)
            timer?.cancel()
            timer = nil
            report(final: true, stopped: stopped)
            trace = nil
        }
    }

    /// Called by the mixer tap. A single tap is the producer for each probe.
    package func record(frameCount: UInt32, sampleRate: Double, sampleTime: Int64?, silent: Bool) {
        guard active.load(ordering: .acquiring), frameCount > 0, sampleRate.isFinite,
              sampleRate >= 1, sampleRate <= 1_000_000 else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        let previous = arrival.exchange(now, ordering: .relaxed)
        let frameDuration = UInt64(Double(frameCount) / sampleRate * 1_000_000_000)
        let duration = expected.exchange(frameDuration, ordering: .relaxed)
        if previous > 0, now >= previous, now - previous > duration {
            let gap = now - previous - duration
            if gap > maxGap.load(ordering: .relaxed) { maxGap.store(gap, ordering: .relaxed) }
        }
        if let sampleTime, sampleTime <= Int64.max - Int64(frameCount) {
            let end = sampleEnd.exchange(sampleTime + Int64(frameCount), ordering: .relaxed)
            if end != Int64.min, sampleTime > end {
                let gap = UInt64(bitPattern: sampleTime) &- UInt64(bitPattern: end)
                if gap > maxDiscontinuity.load(ordering: .relaxed) { maxDiscontinuity.store(gap, ordering: .relaxed) }
            }
        }
        _ = buffers.wrappingAdd(1, ordering: .relaxed)
        _ = frames.wrappingAdd(UInt64(frameCount), ordering: .relaxed)
        if silent {
            _ = self.silent.wrappingAdd(UInt64(frameCount), ordering: .relaxed)
            _ = silenceRun.wrappingAdd(frameDuration, ordering: .relaxed)
        } else {
            let run = silenceRun.exchange(0, ordering: .relaxed)
            if run >= 50_000_000 {
                if run > longestSilence.load(ordering: .relaxed) { longestSilence.store(run, ordering: .relaxed) }
                silenceEnded.store(now, ordering: .relaxed)
            }
        }
    }

    private func report(final: Bool = false, stopped: UInt64? = nil) {
        let now = stopped ?? DispatchTime.now().uptimeNanoseconds
        let gap = maxGap.exchange(0, ordering: .relaxed)
        let discontinuity = maxDiscontinuity.exchange(0, ordering: .relaxed)
        let silence = longestSilence.exchange(0, ordering: .relaxed)
        let last = arrival.load(ordering: .relaxed)
        let reference = last == 0 ? started : last
        let missing = now >= reference ? now - reference : 0
        let missingBuffer = missing >= 250_000_000 &&
            (lastMissingReport == 0 || (now >= lastMissingReport && now - lastMissingReport >= 5_000_000_000))
        let count = buffers.load(ordering: .relaxed)
        let metrics: [DiagnosticMetric: Int] = [
            .bufferCount: Int(clamping: count),
            .frameCount: Int(clamping: frames.load(ordering: .relaxed)),
            .silentFrames: Int(clamping: silent.load(ordering: .relaxed)),
            .renderGapMS: Int(clamping: max(gap, missingBuffer ? missing : 0) / 1_000_000),
            .discontinuityFrames: Int(clamping: discontinuity)
        ]
        if gap >= 50_000_000 || missingBuffer {
            journal.log(.warning, .playbackRenderGap, metrics: metrics, trace: trace, stage: .render)
            if missingBuffer { lastMissingReport = now }
            lastReport = now
        }
        if discontinuity > 0 {
            journal.log(.warning, .playbackRenderDiscontinuity, metrics: metrics, trace: trace, stage: .render)
        }
        let run = max(silence, final ? silenceRun.load(ordering: .relaxed) : 0)
        if run >= 50_000_000 {
            let ended = final && silenceRun.load(ordering: .relaxed) >= 50_000_000 ? now : silenceEnded.load(ordering: .relaxed)
            var context = metrics
            context[.durationMS] = Int(clamping: run / 1_000_000)
            context[.sampleAgeMS] = Int(clamping: (now >= ended ? now - ended : 0) / 1_000_000)
            journal.log(.info, .playbackRenderSilence, metrics: context, trace: trace, stage: .render)
        }
        if final || (now >= lastReport && now - lastReport >= 10_000_000_000) {
            journal.log(.info, .playbackRenderSample, metrics: metrics, trace: trace, stage: .render)
            lastReport = now
        }
    }
}
