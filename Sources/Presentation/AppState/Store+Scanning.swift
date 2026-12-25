import RiffvelioDiagnostics
import RiffvelioLocalization
import AppKit

extension Store {
    final class ScanState {
        fileprivate var observations: [NSObjectProtocol] = []
        fileprivate var monitoring: Task<Void, Never>?
        fileprivate var tasks: [String: Task<Void, Never>] = [:]
    }

    package var canScanSources: Bool {
        sources.contains { $0.online && scans[$0.id] == nil }
    }

    package func startMonitoring() {
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                      NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification] {
            scanning.observations.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.checkVolumes() }
            })
        }
        scanAutomatic()
        scanning.monitoring = Task { [weak self] in
            var next = Date().addingTimeInterval(600)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(12)) } catch { break }
                await self?.checkVolumes()
                if Date() >= next {
                    self?.scanAutomatic()
                    next = Date().addingTimeInterval(600)
                }
            }
        }
    }

    package func stopMonitoring() {
        scanning.monitoring?.cancel()
        for token in scanning.observations { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        for task in scanning.tasks.values { task.cancel() }
    }

    private func checkVolumes() async {
        do {
            let found = try await library.refreshSources()
            if found != sources {
                for s in found where !s.online && sources.contains(where: { $0.id == s.id && $0.online }) {
                    scanning.tasks[s.id]?.cancel()
                    message(L("disconnected.library.preserved", [String(describing: s.name)]))
                }
                // lastScan and automatic do not affect playback or analysis.
                let availabilityChanged = !sources.elementsEqual(found) {
                    $0.id == $1.id && $0.online == $1.online && $0.path == $1.path
                }
                sources = found
                if availabilityChanged { refreshAudio() }
                if availabilityChanged || player.waiting { player.refreshAvailability() }
                syncPlayerLyrics(player.current)
            } else if player.waiting {
                player.refreshAvailability()
            }
        } catch { message(error.localizedDescription) }
    }

    package func pickFolder() {
        guard !isDemo else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = true
        picker.canCreateDirectories = false
        picker.title = L("add.music.folders")
        picker.prompt = L("add")
        picker.message = L("library.folderPicker.description")
        let checkbox = NSButton(checkboxWithTitle: L("update.at.launch.and.every"), target: nil, action: nil)
        checkbox.state = .on
        checkbox.sizeToFit()
        let box = NSView(frame: NSRect(x: 0, y: 0, width: checkbox.frame.width + 16, height: 36))
        checkbox.setFrameOrigin(.init(x: 8, y: 8))
        box.addSubview(checkbox)
        picker.accessoryView = box
        picker.isAccessoryViewDisclosed = true
        picker.begin { [weak self] result in
            guard result == .OK else { return }
            self?.addFolders(picker.urls, automatic: checkbox.state == .on)
        }
    }

    package func addFolders(_ urls: [URL], automatic: Bool) {
        guard !isDemo else { return }
        go(.settings)
        Task {
            for url in urls {
                do {
                    let source = try await library.add(url, automatic: automatic)
                    try await reload()
                    scan(source.id)
                } catch { alert = error.localizedDescription }
            }
        }
    }

    package func scanAll() { for s in sources where s.online { scan(s.id) } }
    private func scanAutomatic() {
        for s in sources where s.automatic && s.online { scan(s.id) }
    }
    package func scan(_ id: String) {
        guard !isDemo else { return }
        guard scans[id] == nil else { return }
        Diagnostics.shared.log(.info, .scanStarted)
        scans[id] = 0
        report[id] = nil
        scanning.tasks[id] = Task { [self] in
            defer { scans[id] = nil; scanning.tasks[id] = nil }
            do {
                let result = try await library.scan(id) { n in
                    Task { @MainActor [weak self] in if self?.scans[id] != nil { self?.scans[id] = n } }
                }
                try await applyScan(result, sourceID: id)
                Diagnostics.shared.log(result.errors > 0 ? .warning : .info, .scanFinished, metrics: [.count: result.errors])
                if result.errors > 0 { report[id] = L("could.not.read.files", [String(describing: result.errors)]) }
                else if page == .settings { message(L("library.updated")) }
            } catch {
                Diagnostics.shared.log(Task.isCancelled ? .debug : .warning, .scanFailed, failure: .classify(error))
                if !Task.isCancelled { report[id] = error.localizedDescription }
                await checkVolumes()
            }
        }
    }
    package func cancelScan(_ id: String) { scanning.tasks[id]?.cancel() }
}
