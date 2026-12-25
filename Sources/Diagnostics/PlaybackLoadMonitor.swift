import Darwin
import Foundation

/// Samples on a separate queue so a blocked UI thread does not hide system load.
package final class PlaybackLoadMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.riffvelio.playback-load", qos: .utility)
    private let journal: Diagnostics
    private var timer: DispatchSourceTimer?
    private var previous: Sample?
    private var lastReport: TimeInterval = 0
    private var trace: DiagnosticTrace?
    private var latest: [DiagnosticMetric: Int] = [:]
    private var peaks: [DiagnosticMetric: Int] = [:]
    private var sampledAt: TimeInterval = 0

    private struct Sample {
        let uptime: TimeInterval
        let ticks: [UInt32]?
        let processSeconds: Double?
    }

    package init(journal: Diagnostics = .shared) { self.journal = journal }

    package func start(trace: DiagnosticTrace?) {
        queue.async { [self] in
            guard timer == nil else { return }
            self.trace = trace
            latest = [:]
            peaks = [:]
            sampledAt = 0
            previous = snapshot()
            lastReport = (previous?.uptime ?? 0) - 10
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(50))
            source.setEventHandler { [weak self] in self?.sample() }
            timer = source
            source.resume()
        }
    }

    package func stop() {
        queue.async { [self] in
            if timer != nil { sample(final: true) }
            timer?.cancel()
            timer = nil
            previous = nil
            trace = nil
        }
    }

    /// Attach the most recent independent sample to a player timing anomaly.
    package func mark() {
        queue.async { [self] in
            guard timer != nil, sampledAt > 0 else { return }
            var metrics = latest.merging(peaks) { _, peak in peak }
            metrics[.sampleAgeMS] = Int(min(60_000, max(0, ProcessInfo.processInfo.systemUptime - sampledAt) * 1000))
            journal.log(.info, .playbackLoadContext, metrics: metrics, trace: trace)
        }
    }

    private func sample(final: Bool = false) {
        let current = snapshot()
        defer { previous = current }
        guard let previous else { return }
        let interval = current.uptime - previous.uptime
        guard interval >= 0.1 else { return }
        var metrics: [DiagnosticMetric: Int] = [:]
        if let before = previous.ticks, let after = current.ticks {
            let deltas = zip(after, before).map { Double($0 &- $1) }
            let total = deltas.reduce(0, +)
            if total > 0 { metrics[.systemCPUPercent] = Int(((total - deltas[Int(CPU_STATE_IDLE)]) * 100 / total).rounded()) }
        }
        if let before = previous.processSeconds, let after = current.processSeconds, after >= before {
            metrics[.processCPUPercent] = Int(((after - before) * 100 / interval).rounded())
        }
        var load = [Double](repeating: 0, count: 1)
        if getloadavg(&load, 1) == 1, load[0].isFinite, load[0] >= 0, load[0] < 1_000_000 {
            metrics[.loadMilli] = Int((load[0] * 1000).rounded())
        }
        latest = metrics
        sampledAt = current.uptime
        if let value = metrics[.systemCPUPercent] {
            peaks[.peakSystemCPUPercent] = max(peaks[.peakSystemCPUPercent] ?? 0, value)
        }
        if let value = metrics[.processCPUPercent] {
            peaks[.peakProcessCPUPercent] = max(peaks[.peakProcessCPUPercent] ?? 0, value)
        }
        let delay = final ? 0 : Int(min(max(0, interval - 1) * 1000, 60_000).rounded())
        metrics.merge(peaks) { _, peak in peak }
        if delay >= 250 {
            metrics[.schedulerDelayMS] = delay
            journal.log(.warning, .playbackSchedulerDelay, metrics: metrics, trace: trace)
            lastReport = current.uptime
            peaks = [:]
        } else if final || current.uptime - lastReport >= 10 ||
                    ((metrics[.systemCPUPercent] ?? 0) >= 90 && current.uptime - lastReport >= 5) {
            journal.log(.info, .playbackLoadSample, metrics: metrics, trace: trace)
            lastReport = current.uptime
            peaks = [:]
        }
    }

    private func snapshot() -> Sample {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        mach_port_deallocate(mach_task_self_, host)
        let ticks = status == KERN_SUCCESS ? withUnsafeBytes(of: info.cpu_ticks) { Array($0.bindMemory(to: UInt32.self)) } : nil
        var usage = rusage()
        let result = getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        let process = result == 0 ? seconds(usage.ru_utime) + seconds(usage.ru_stime) : nil
        return Sample(uptime: ProcessInfo.processInfo.systemUptime, ticks: ticks, processSeconds: process)
    }
}
