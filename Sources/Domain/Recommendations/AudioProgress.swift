import RiffvelioLocalization
import Foundation

package struct AudioProgress {
    package init(total: Int = 0,
                 indexed: Int = 0,
                 failed: Int = 0,
                 offline: Int = 0,
                 running: Bool = false,
                 error: String? = nil,
                 secondsPerTrack: Double? = nil) {
        self.total = total
        self.indexed = indexed
        self.failed = failed
        self.offline = offline
        self.running = running
        self.error = error
        self.secondsPerTrack = secondsPerTrack
    }

    package var total: Int = 0
    package var indexed: Int = 0
    package var failed: Int = 0
    package var offline: Int = 0
    package var running: Bool = false
    package var error: String? = nil
    package var secondsPerTrack: Double? = nil
    package var remaining: Int { max(0, total - indexed - offline - failed) }

    package static func estimate(tracks: Int, secondsPerTrack: Double? = nil) -> String {
        // Provisional rate until this run has enough samples.
        return estimate(seconds: Double(tracks) * (secondsPerTrack ?? 0.3))
    }

    package static func estimate(seconds: Double) -> String {
        guard seconds >= 60 else { return L("less.than.a.minute") }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return L("about.min", [String(describing: minutes)]) }
        let remainder = minutes % 60
        return L("about.hr", [String(describing: minutes / 60)]) + (remainder == 0 ? "" : L("duration.minutes.short", [String(describing: remainder)]))
    }
}
