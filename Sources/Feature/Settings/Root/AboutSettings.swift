import RiffLocalization
import AppKit
import AudioSupport
import RiffUI
import SettingsUI
import SwiftUI

struct AboutSettings: View {
    let version: String
    @State private var ffmpegVersion = L("checking")
    @State private var ffprobeVersion = L("checking")

    private static let releases = URL(string: "https://github.com/kanefron5/riff/releases")!
    private static let logo: NSImage? = {
        guard let url = Bundle.module.url(forResource: "Zabolotskikh Dev", withExtension: "svg", subdirectory: "Assets") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        SettingRow(title: L("version"), detail: version) {
            Button(L("check.for.updates")) {
                NSWorkspace.shared.open(Self.releases)
            }
            .buttonStyle(SettingsButton())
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
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L("about.developer.label")).foregroundStyle(Color.muted)
                Text("Zabolotskikh Dev")
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .task {
            let versions = await Task.detached {
                (AudioTools.version(of: "ffmpeg"), AudioTools.version(of: "ffprobe"))
            }.value
            ffmpegVersion = versions.0 ?? L("common.unavailable")
            ffprobeVersion = versions.1 ?? L("common.unavailable")
        }
    }
}
