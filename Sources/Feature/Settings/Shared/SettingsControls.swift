import RiffvelioUI
import SwiftUI

package struct SettingRow<Control: View>: View {
    package init(title: String,
                 detail: String,
                 help: String? = nil,
                 @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.help = help
        self.control = control
    }

    let title: String
    let detail: String
    var help: String? = nil
    @ViewBuilder let control: () -> Control

    package var body: some View {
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
        }.font(.riffvelioBody)
    }
}

package struct SettingsButton: ButtonStyle {
    package init() {}

    @Environment(\.isEnabled) private var enabled
    package func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.riffvelioBold)
            .padding(.horizontal, 16).frame(height: 34)
            .background(Color.riffvelioOverlay.opacity(configuration.isPressed ? 0.18 : 0.1), in: Capsule())
            .handCursor()
            .opacity(enabled ? 1 : 0.45)
    }
}
