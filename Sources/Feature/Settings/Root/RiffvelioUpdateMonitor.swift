import Foundation
import SwiftUI

enum UpdatePreferences {
    static let automatic = "online.automaticUpdates"
    static let skipped = "updates.skippedVersion"
    static let deferred = "updates.deferredVersion"
    static let reminder = "updates.reminderDate"
}

enum AutomaticUpdateDecision {
    case skip, tomorrow
}

enum AutomaticUpdatePolicy {
    static func shouldCheck(lastAttempt: Date?, failed: Bool, now: Date) -> Bool {
        guard let lastAttempt else { return true }
        let interval: TimeInterval = failed ? 15 * 60 : 6 * 60 * 60
        return now.timeIntervalSince(lastAttempt) >= interval
    }

    static func shouldPresent(version: String, skipped: String, deferred: String,
                              reminder: Double, now: Date) -> Bool {
        guard version != skipped else { return false }
        return version != deferred || now.timeIntervalSince1970 >= reminder
    }

    static func tomorrow(from now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(24 * 60 * 60)
    }
}

package struct RiffvelioUpdateMonitor: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(UpdatePreferences.automatic) private var enabled = false
    @AppStorage(UpdatePreferences.skipped) private var skipped = ""
    @AppStorage(UpdatePreferences.deferred) private var deferred = ""
    @AppStorage(UpdatePreferences.reminder) private var reminder = 0.0
    @StateObject private var updater = AppUpdater()
    @State private var lastAttempt: Date?
    @State private var failed = false
    @State private var announcedVersion: String?
    @State private var presentedVersion: String?
    @State private var showsUpdate = false

    package init() {}

    package func body(content: Content) -> some View {
        content
            .riffvelioSheet(isPresented: $showsUpdate) {
                UpdateSheet(updater: updater, current: version ?? "", automaticDecision: decide) {}
            }
            .task(id: "\(scenePhase == .active)-\(enabled)") {
                guard enabled, scenePhase == .active, let version, !showsUpdate else { return }
                presentIfNeeded()
                guard !showsUpdate,
                      AutomaticUpdatePolicy.shouldCheck(lastAttempt: lastAttempt, failed: failed, now: Date())
                else { return }
                await updater.check(current: version)
                guard !Task.isCancelled, enabled else { return }
                lastAttempt = Date()
                failed = updater.phase == .failed || updater.refreshFailed
                presentIfNeeded()
            }
            .task(id: "\(scenePhase == .active)-\(enabled)-\(reminder)") {
                guard enabled, scenePhase == .active, !deferred.isEmpty else { return }
                let delay = reminder - Date().timeIntervalSince1970
                if delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay)) }
                    catch { return }
                }
                presentIfNeeded()
            }
    }

    private func presentIfNeeded() {
        guard enabled, scenePhase == .active, !showsUpdate,
              case .available(let release) = updater.phase, let candidate = release.version,
              candidate != announcedVersion,
              AutomaticUpdatePolicy.shouldPresent(version: candidate, skipped: skipped, deferred: deferred,
                                                  reminder: reminder, now: Date())
        else { return }
        announcedVersion = candidate
        presentedVersion = candidate
        showsUpdate = true
    }

    private func decide(_ decision: AutomaticUpdateDecision) {
        guard let presentedVersion else { return }
        switch decision {
        case .skip:
            skipped = presentedVersion
            deferred = ""
            reminder = 0
        case .tomorrow:
            deferred = presentedVersion
            reminder = AutomaticUpdatePolicy.tomorrow(from: Date()).timeIntervalSince1970
            announcedVersion = nil
        }
        self.presentedVersion = nil
        showsUpdate = false
    }

    private var version: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}
