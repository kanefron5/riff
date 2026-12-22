import SwiftUI

public struct RiffProgressLabel: View {
    private let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(title).font(.riffBody).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
