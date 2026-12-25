import Foundation

/// Compares player time with monotonic time. Resets on seeks and long system sleeps.
struct PlaybackClockProbe {
    private var start: Double
    private var position: Double
    private var previous: Double

    init(position: Double, uptime: Double) {
        self.position = position
        self.previous = position
        self.start = uptime
    }

    mutating func sample(position current: Double, uptime: Double) -> Int? {
        guard current.isFinite, uptime.isFinite else { return nil }
        let elapsed = uptime - start
        let advanced = current - position
        if elapsed < 0 || elapsed > 5 || current < previous || advanced > elapsed + 0.4 {
            self = Self(position: current, uptime: uptime)
            return nil
        }
        previous = current
        guard elapsed >= 1 else { return nil }
        let gap = max(0, elapsed - advanced)
        self = Self(position: current, uptime: uptime)
        guard gap >= 0.18 else { return nil }
        return Int((gap * 1000 / 50).rounded()) * 50
    }
}
