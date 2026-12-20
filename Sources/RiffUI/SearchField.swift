import SwiftUI

public struct SearchField: View {
    public enum Style { case standard, compact }

    private let title: LocalizedStringKey
    @Binding private var text: String
    private let style: Style
    private let focus: FocusState<Bool>.Binding?

    public init(_ title: LocalizedStringKey, text: Binding<String>, style: Style = .standard,
                focus: FocusState<Bool>.Binding? = nil) {
        self.title = title
        self._text = text
        self.style = style
        self.focus = focus
    }

    public var body: some View {
        let compact = style == .compact
        Group {
            let field = TextField(title, text: $text).textFieldStyle(.plain)
            if let focus { field.focused(focus) } else { field }
        }
        .padding(compact ? 8 : 10)
        .background(Color.white.opacity(compact ? 0.12 : 0.08),
                    in: RoundedRectangle(cornerRadius: compact ? 5 : 6))
    }
}
