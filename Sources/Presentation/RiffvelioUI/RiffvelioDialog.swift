import SwiftUI

public struct RiffvelioDialog<Content: View>: View {
    private let title: String
    private let closeLabel: String
    private let canClose: Bool
    private let showsClose: Bool
    private let onClose: () -> Void
    private let content: Content

    public init(title: String, closeLabel: String, canClose: Bool = true, showsClose: Bool = true,
                onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.title = title
        self.closeLabel = closeLabel
        self.canClose = canClose
        self.showsClose = showsClose
        self.onClose = onClose
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.title.bold())
                Spacer()
                if showsClose {
                    Glyph("xmark", closeLabel, action: onClose).disabled(!canClose)
                }
            }
            content
        }
        .padding(24)
        .background(Color.paneRI)
        .onExitCommand { if canClose { onClose() } }
        .interactiveDismissDisabled(!canClose)
    }
}
