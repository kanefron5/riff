import RiffvelioLocalization
import AppKit
import AppState
import AudioSupport
import RiffvelioUI
import SettingsUI
import SwiftUI

struct AboutSettings: View {
    let version: String
    @Environment(Store.self) private var store
    @State private var ffmpegVersion = L("checking")
    @State private var ffprobeVersion = L("checking")

    @StateObject private var updater = AppUpdater()
    @State private var showsUpdate = false
    private static let logo: NSImage? = {
        guard let url = Bundle.module.url(forResource: "Zabolotskikh Dev", withExtension: "svg", subdirectory: "Assets") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingRow(title: L("version"), detail: version) {
                Button {
                    showsUpdate = true
                } label: {
                    HStack(spacing: 5) {
                        CloudIndicator()
                        Text(L("check.for.updates"))
                    }
                }
                .buttonStyle(SettingsButton())
                .disabled(showsUpdate)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("FFmpeg")
                Text(ffmpegVersion).foregroundStyle(Color.muted)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("ffprobe")
                Text(ffprobeVersion).foregroundStyle(Color.muted)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Discogs-EffNet")
                Text("bsdynamic-1")
                    .foregroundStyle(Color.muted)
            }
            HStack(spacing: 12) {
                if let logo = Self.logo {
                    Image(nsImage: logo)
                        .resizable().scaledToFit()
                        .frame(width: 72, height: 72)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 3) { store.go(.developerSettings) }
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("about.developer.label")).foregroundStyle(Color.muted)
                    Text("Zabolotskikh Dev")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .riffvelioSheet(isPresented: $showsUpdate) {
            UpdateSheet(updater: updater, current: version) { showsUpdate = false }
                .task { await updater.check(current: version) }
        }
        .task {
            let versions = await Task.detached {
                (AudioTools.version(of: "ffmpeg"), AudioTools.version(of: "ffprobe"))
            }.value
            ffmpegVersion = versions.0 ?? L("common.unavailable")
            ffprobeVersion = versions.1 ?? L("common.unavailable")
        }
    }
}

struct UpdateSheet: View {
    @Environment(Store.self) private var store
    @ObservedObject var updater: AppUpdater
    let current: String
    var automaticDecision: ((AutomaticUpdateDecision) -> Void)? = nil
    let dismiss: () -> Void

    private var isDownloading: Bool {
        switch updater.phase {
        case .downloading, .verifying, .preparing: return true
        default: return false
        }
    }

    var body: some View {
        RiffvelioDialog(title: L("update.title"), closeLabel: L("update.close"),
                   canClose: automaticDecision == nil && !isDownloading,
                   showsClose: automaticDecision == nil, onClose: dismiss) {
            switch updater.phase {
            case .idle, .checking:
                UpdateProgress(title: L("update.checking"))
            case .current:
                Text(L("update.current"))
            case .available(let release):
                Text(String(format: L("update.available"), release.tag_name))
                    .font(.headline)
                ScrollView {
                    ReleaseNotesView(bodyText: ReleaseNotesLanguage.text(from: release.body ?? "", language: .selected))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 300)
            case .downloading:
                DownloadProgress(fraction: updater.downloadProgress)
            case .verifying:
                UpdateProgress(title: L("update.verifying"))
            case .preparing:
                UpdateProgress(title: L("update.preparing"))
            case .failed:
                Text(L("update.failed"))
            }
            if let automaticDecision {
                if !isDownloading {
                    HStack {
                        Button(L("update.skip")) { automaticDecision(.skip) }
                            .buttonStyle(SettingsButton())
                        Button(L("update.tomorrow")) { automaticDecision(.tomorrow) }
                            .buttonStyle(SettingsButton())
                        Spacer()
                        if case .available(let release) = updater.phase {
                            installButton(release)
                        }
                        if case .failed = updater.phase { retryButton }
                    }
                }
            } else {
                HStack {
                    Spacer()
                    Button(L("update.close"), action: dismiss)
                        .buttonStyle(SettingsButton())
                        .disabled(isDownloading)
                    if case .available(let release) = updater.phase { installButton(release) }
                    if case .failed = updater.phase { retryButton }
                }
            }
        }
        .frame(width: automaticDecision == nil ? 520 : 640)
    }

    private func installButton(_ release: UpdateRelease) -> some View {
        Button(L("update.install")) {
            Task { await updater.install(release) { await store.prepareForUpdate() } }
        }
        .buttonStyle(SettingsButton())
    }

    private var retryButton: some View {
        Button(L("update.retry")) { Task { await updater.check(current: current) } }
            .buttonStyle(SettingsButton())
    }
}

enum ReleaseNotesLanguage {
    static func text(from body: String, language: RiffvelioLanguage) -> String {
        let lines = body.components(separatedBy: .newlines)
        let headings = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("## ") }
        func section(_ title: String) -> String? {
            guard let start = headings.first(where: { lines[$0].trimmingCharacters(in: .whitespaces) == "## " + title }) else {
                return nil
            }
            let end = headings.first(where: { $0 > start }) ?? lines.count
            let content = lines[(start + 1)..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return content.isEmpty ? nil : content
        }
        let russian = section("Русский")
        let english = section("English")
        // Older releases contain a single unlabelled set of notes.
        guard russian != nil || english != nil else { return body }
        if language.locale.language.languageCode?.identifier == "ru" {
            return russian ?? english ?? ""
        }
        return english ?? ""
    }
}

private struct ReleaseNotesView: View {
    let bodyText: String

    private struct Line: Identifiable {
        let id: Int
        let text: String
        let heading: Bool
        let bullet: Bool
    }

    private var lines: [Line] {
        bodyText.components(separatedBy: .newlines).enumerated().compactMap { index, raw in
            var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let heading = text.hasPrefix("#")
            let bullet = text.hasPrefix("- ") || text.hasPrefix("* ") || text.hasPrefix("+ ")
            if heading { text = String(text.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces) }
            else if bullet { text = String(text.dropFirst(2)) }
            return Line(id: index, text: text, heading: heading, bullet: bullet)
        }
    }

    private func formatted(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if lines.isEmpty {
                Text(L("update.no.notes")).foregroundStyle(Color.muted)
            }
            ForEach(lines) { line in
                if line.heading {
                    Text(formatted(line.text))
                        .font(.headline)
                        .padding(.top, 6)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if line.bullet { Text("•").foregroundStyle(Color.muted) }
                        Text(formatted(line.text))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.riffvelioBody)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

private struct UpdateProgress: View {
    let title: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(title).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
        .accessibilityElement(children: .combine)
    }
}

private struct DownloadProgress: View {
    let fraction: Double

    var body: some View {
        VStack(spacing: 10) {
            Text(L("update.download.title")).foregroundStyle(Color.muted)
            RiffvelioLinearProgress(value: fraction)
                .accessibilityLabel(L("update.download.title"))
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                .font(.riffvelioCaption.monospacedDigit())
                .foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
    }
}
