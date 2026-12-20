import RiffUI
import SwiftUI

struct SettingRow<Control: View>: View {
    let title: String
    let detail: String
    var help: String? = nil
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                    if let help {
                        Image(systemName: "questionmark.circle").foregroundStyle(Color.muted)
                            .accessibilityLabel(help).help(help)
                    }
                }
                Text(detail).foregroundStyle(Color.muted).lineSpacing(2)
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            control().fixedSize().labelsHidden()
        }.font(.riffBody)
    }
}

struct SettingsButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.riffBold)
            .padding(.horizontal, 16).frame(height: 34)
            .background(.white.opacity(configuration.isPressed ? 0.18 : 0.1), in: Capsule())
            .pointerStyle(enabled ? .link : nil)
            .opacity(enabled ? 1 : 0.45)
    }
}
