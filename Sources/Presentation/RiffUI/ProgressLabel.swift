import SwiftUI

public struct RiffProgressLabel: View {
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
                .background(Color.riffSurface, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.riffBody)
                .foregroundStyle(Color.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
