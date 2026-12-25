import SwiftUI

package struct ListeningBars: View {
    let values: [Double]
    let spacing: CGFloat
    let label: (Int) -> String

    package init(_ values: [Double], spacing: CGFloat = 4, label: @escaping (Int) -> String) {
        self.values = values
        self.spacing = spacing
        self.label = label
    }

    package var body: some View {
        let peak = values.max() ?? 0
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(values.indices, id: \.self) { i in
                let value = values[i]
                Capsule()
                    .fill(value > 0 && value == peak ? Color.profileHighlight : Color.riffvelioOverlay.opacity(0.55))
                    .frame(maxWidth: 32)
                    .frame(height: peak > 0 ? max(3, 84 * value / peak) : 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(Rectangle())
                    .help(label(i))
                    .accessibilityLabel(label(i))
            }
        }.frame(height: 84)
    }
}
