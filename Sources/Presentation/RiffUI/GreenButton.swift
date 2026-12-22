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
            .font(.riffBold).lineLimit(1)
            .foregroundStyle(.black).padding(.horizontal, 19).frame(height: 40)
        }.buttonStyle(HoverButton(base: .greenRI, radius: 24, light: 0.18))
    }
}

public struct WaveButton: View {
    private let start: (Bool) -> Void

    public init(start: @escaping (Bool) -> Void) {
        self.start = start
    }

    public var body: some View {
        HStack(spacing: 2) {
            GreenButton(title: "Моя волна", icon: "waveform") { start(false) }
            Menu {
                Button("Моя волна") { start(false) }
                Button("Открывать новое") { start(true) }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 40)
                    .background(Color.greenRI, in: Capsule())
            }
            .riffMenu()
            .help("Выбрать характер волны")
            .accessibilityLabel("Выбрать характер волны")
        }
    }
}
