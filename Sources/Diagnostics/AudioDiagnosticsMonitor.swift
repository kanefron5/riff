import CoreAudio
import Foundation

/// Observes output changes and overload notifications without recording device identifiers.
@MainActor
package final class AudioDiagnosticsMonitor {
    private var device = AudioDeviceID(kAudioObjectUnknown)
    private var routeListener: AudioObjectPropertyListenerBlock?
    private var overloadListener: AudioObjectPropertyListenerBlock?
    private var lastOverload = Date.distantPast
    private var overloadCount = 0

    package init() {}

    private var routeAddress: AudioObjectPropertyAddress {
        .init(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private var overloadAddress: AudioObjectPropertyAddress {
        .init(mSelector: kAudioDeviceProcessorOverload,
              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    package func start() {
        guard routeListener == nil else { return }
        let trace = Diagnostics.shared.begin(.playback)
        var address = routeAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                Diagnostics.shared.log(.info, .outputChanged)
                self?.observeDevice()
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        if status == noErr {
            routeListener = listener
        } else {
            trace.failed(.render, failure: .audio, metrics: [.code: Int(status)])
        }
        observeDevice()
    }

    private func observeDevice() {
        removeDeviceListener()
        var address = routeAddress
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var current = AudioDeviceID(kAudioObjectUnknown)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &current)
        guard status == noErr, current != kAudioObjectUnknown else {
            Diagnostics.shared.begin(.playback).failed(.open, failure: .audio, metrics: [.code: Int(status)])
            return
        }
        device = current
        var overload = overloadAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.overloadCount += 1
                let now = Date()
                if now.timeIntervalSince(self.lastOverload) >= 5 {
                    Diagnostics.shared.log(.warning, .outputOverload, metrics: [.count: self.overloadCount])
                    self.overloadCount = 0
                    self.lastOverload = now
                }
            }
        }
        if AudioObjectHasProperty(device, &overload) {
            let status = AudioObjectAddPropertyListenerBlock(device, &overload, .main, listener)
            if status == noErr { overloadListener = listener }
            else { Diagnostics.shared.begin(.playback).failed(.render, failure: .audio, metrics: [.code: Int(status)]) }
        } else {
            Diagnostics.shared.begin(.playback).note(.render, outcome: .skipped)
        }
    }

    private func removeDeviceListener() {
        if let overloadListener {
            var address = overloadAddress
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, overloadListener)
        }
        overloadListener = nil
        device = AudioDeviceID(kAudioObjectUnknown)
    }

    package func stop() {
        removeDeviceListener()
        if let routeListener {
            var address = routeAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, routeListener)
        }
        routeListener = nil
    }
}
