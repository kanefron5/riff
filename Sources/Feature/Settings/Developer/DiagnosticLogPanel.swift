import AppKit
import RiffvelioDiagnostics
import RiffvelioLocalization
import RiffvelioUI
import SettingsUI
import SwiftUI
import UniformTypeIdentifiers

struct DiagnosticLogPanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var summary: DiagnosticSummary?
    @State private var confirmingClear = false
    @State private var exportFailed = false
    @State private var clearFailed = false

    var body: some View {
        RiffvelioDialog(title: L("diagnostics.manage"), closeLabel: L("close"), onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: 14) {
                detail(L("diagnostics.start"), summary?.firstEvent?.formatted(date: .abbreviated, time: .shortened)
                       ?? L("diagnostics.empty"))
                detail(L("diagnostics.size"), ByteCountFormatter.string(fromByteCount: Int64(summary?.bytes ?? 0), countStyle: .file))
                detail(L("diagnostics.events"), (summary?.count ?? 0).formatted())
                detail(L("diagnostics.retention"), L("diagnostics.retention.hour"))
            }
            Divider()
            HStack {
                Button(L("diagnostics.clear"), role: .destructive) { confirmingClear = true }
                    .buttonStyle(SettingsButton())
                Spacer()
                Button(L("diagnostics.export")) { export() }.buttonStyle(SettingsButton())
            }
            .disabled(summary?.count == 0 || summary == nil)
        }
        .frame(width: 480)
        .onAppear { refresh() }
        .confirmationDialog(L("diagnostics.clear.confirm"), isPresented: $confirmingClear) {
            Button(L("diagnostics.clear"), role: .destructive) { clear() }
            Button(L("close"), role: .cancel) {}
        } message: {
            Text(L("diagnostics.clear.detail"))
        }
        .alert(L("diagnostics.export.failed"), isPresented: $exportFailed) {
            Button(L("close"), role: .cancel) {}
        }
        .alert(L("diagnostics.clear.failed"), isPresented: $clearFailed) {
            Button(L("close"), role: .cancel) {}
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.muted)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func refresh() { summary = Diagnostics.shared.summary() }

    private func clear() {
        do { try Diagnostics.shared.clear(); refresh() }
        catch {
            Diagnostics.shared.log(.warning, .logClearFailed, failure: .classify(error))
            clearFailed = true
            refresh()
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Riffvelio-diagnostics.jsonl"
        panel.allowedContentTypes = [UTType(filenameExtension: "jsonl") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Diagnostics.shared.export().write(to: url, options: .atomic)
            Diagnostics.shared.log(.info, .exportCompleted)
            refresh()
        } catch {
            Diagnostics.shared.log(.warning, .exportFailed, failure: .classify(error))
            exportFailed = true
        }
    }
}
