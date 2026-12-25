import SwiftUI

public struct RiffvelioProgressLabel: View {
    private let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)
                .tint(.greenRI)
                .frame(width: 44, height: 44)
                .background(Color.riffvelioSurface, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.riffvelioBody)
                .foregroundStyle(Color.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

public struct RiffvelioLinearProgress: View {
    private let fraction: Double

    public init(value: Double, total: Double = 1) {
        let ratio = total > 0 ? value / total : 0
        fraction = ratio.isFinite ? min(1, max(0, ratio)) : 0
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.riffvelioOverlay.opacity(0.15))
                Capsule().fill(Color.greenRI)
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}
