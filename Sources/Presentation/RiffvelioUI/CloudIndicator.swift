import RiffvelioLocalization
import SwiftUI

public struct CloudIndicator: View {
    public init() {}

    public var body: some View {
        Image(systemName: "cloud")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.muted)
            .accessibilityLabel(L("cloud.network"))
            .help(L("cloud.network"))
    }
}

public struct CloudBadge: View {
    private let color: Color

    public init(color: Color = .greenRI) { self.color = color }

    public var body: some View {
        Image(systemName: "cloud")
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(color)
            .accessibilityLabel(L("cloud.network"))
            .help(L("cloud.network"))
    }
}
