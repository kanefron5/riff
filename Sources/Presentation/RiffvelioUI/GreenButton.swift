import RiffvelioLocalization
import SwiftUI

public struct GreenButton: View {
    private let title: String
    private let icon: String?
    private let action: () -> Void

    public init(title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.riffvelioBold).lineLimit(1)
            .foregroundStyle(Color.riffvelioOnAccent).padding(.horizontal, 19).frame(height: 40)
        }.buttonStyle(HoverButton(base: .greenRI, radius: 24, light: 0.18))
    }
}

public struct WaveButton: View {
    @State private var menuHovered = false
    private let start: (Bool) -> Void

    public init(start: @escaping (Bool) -> Void) {
        self.start = start
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button { start(false) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "waveform")
                    Text(L("wave.title"))
                }
                .font(.riffvelioBold).lineLimit(1)
                .padding(.leading, 19).padding(.trailing, 15).frame(height: 40)
            }
            .buttonStyle(HoverButton(radius: 0, light: 0.18))
            Menu {
                Button(L("wave.title")) { start(false) }
                Button(L("discover.new.music")) { start(true) }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.trailing, 3)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .riffvelioMenu()
            .background(Color.riffvelioOverlay.opacity(menuHovered ? 0.18 : 0))
            .riffvelioHover { menuHovered = $0 }
            .overlay(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.25))
                    .frame(width: 1, height: 20).allowsHitTesting(false)
            }
            .help(L("choose.wave.mode"))
            .accessibilityLabel(L("choose.wave.mode"))
        }
        .foregroundStyle(Color.riffvelioOnAccent)
        .background(Color.greenRI)
        .clipShape(Capsule())
    }
}
