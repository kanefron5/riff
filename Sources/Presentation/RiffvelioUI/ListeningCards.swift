import RiffvelioLocalization
import SwiftUI

package extension Color {
    static let profileLime = Color(hex: 0xd4ff66)
    static let profileHighlight = riffvelioAdaptive(dark: 0xd4ff66, light: 0x007a63)
    static let profileVioletInk = riffvelioAdaptive(dark: 0xc3a6ff, light: 0x6941b5)
    static let profileLilac = Color(hex: 0xc3a6ff)
    static let profilePalette: [Color] = [riffvelioAdaptive(dark: 0xd4ff66, light: 0x9bdac9), Color(hex: 0xffaa83), .profileLilac, Color(hex: 0x7de0cf)]
}

package struct MetricCard: View {
    let label: String
    let amount: String

    package init(_ label: String, _ amount: String) {
        self.label = label
        self.amount = amount
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).foregroundStyle(Color.muted).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.7)
            Text(amount).font(.system(size: 23, weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.riffvelioOverlay.opacity(0.08), in: RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius))
    }
}

package struct ListeningChart<Legend: View>: View {
    let title: String
    let detail: String?
    let values: [Double]
    let spacing: CGFloat
    let label: (Int) -> String
    let legend: Legend

    package init(_ title: String, detail: String? = nil, values: [Double], spacing: CGFloat = 4,
                 label: @escaping (Int) -> String, @ViewBuilder legend: () -> Legend) {
        self.title = title
        self.detail = detail
        self.values = values
        self.spacing = spacing
        self.label = label
        self.legend = legend()
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.title2.bold())
                Spacer()
                if let detail { Text(detail).font(.headline).foregroundStyle(Color.muted) }
            }
            ListeningBars(values, spacing: spacing, label: label)
            legend
        }.padding(20).background(Color.raised, in: RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius))
    }
}

package struct RankingCard: View {
    package struct Item: Identifiable {
        package let id: String
        let share: Double
        let detail: String

        package init(_ id: String, share: Double, detail: String) {
            self.id = id
            self.share = share
            self.detail = detail
        }
    }

    let title: String
    let rows: [Item]
    let color: Color

    package init(_ title: String, rows: [Item], color: Color) {
        self.title = title
        self.rows = rows
        self.color = color
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            if rows.isEmpty { Text(L("no.data")).foregroundStyle(Color.muted) }
            ForEach(rows) { row in
                HStack {
                    Text(row.id).lineLimit(1)
                    Spacer()
                    Text(row.share, format: .percent.precision(.fractionLength(1))).bold()
                }.padding(10).background {
                    GeometryReader { geo in
                        Rectangle().fill(color.opacity(0.24)).frame(width: geo.size.width * row.share)
                    }
                }.background(Color.riffvelioOverlay.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 7))
                    .help(row.detail)
            }
            Spacer(minLength: 0)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color.raised, in: RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius))
    }
}
