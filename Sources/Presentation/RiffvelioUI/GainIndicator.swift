import SwiftUI

package struct GainIndicator: View {
    private let symbol: String
    private let text: String
    private let detail: String
    private let active: Bool

    package init(symbol: String, text: String, detail: String, active: Bool = false) {
        self.symbol = symbol
        self.text = text
        self.detail = detail
        self.active = active
    }

    package var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).fontWeight(.semibold)
            Text(text).monospacedDigit()
        }
        .font(.riffvelioCaption).lineLimit(1).minimumScaleFactor(0.85)
        .foregroundStyle(active ? Color.riffvelioAccent : Color.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail)
        .help(detail)
    }
}
