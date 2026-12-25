import SwiftUI

public struct TrackLabel<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = 3, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
    }
}

public struct TrackSummary: View {
    public enum Style { case history, queue }

    private let title: String
    private let detail: String
    private let style: Style
    private let current: Bool

    public init(_ title: String, detail: String, style: Style, current: Bool = false) {
        self.title = title
        self.detail = detail
        self.style = style
        self.current = current
    }

    public var body: some View {
        TrackLabel {
            switch style {
            case .history:
                Text(title).font(.system(size: 15, weight: .medium))
            case .queue:
                Text(title).foregroundStyle(current ? Color.riffvelioAccent : .riffvelioText)
            }
            Text(detail).font(style == .history ? .system(size: 13) : .riffvelioCaption)
                .foregroundStyle(Color.muted)
        }.lineLimit(1)
    }
}
