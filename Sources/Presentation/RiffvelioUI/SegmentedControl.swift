import SwiftUI

public struct SegmentedControl<Value: Hashable>: View {
    private let options: [(Value, String)]
    @Binding private var selection: Value
    @Namespace private var indicator
    @State private var hovered = false

    public init(_ options: [(Value, String)], selection: Binding<Value>) {
        self.options = options
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let (value, title) = options[index]
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { selection = value }
                } label: {
                    Text(title)
                        .font(.riffvelioMedium)
                        .foregroundStyle(selection == value ? Color.riffvelioOnAccent : Color.muted)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background {
                            if selection == value {
                                Capsule().fill(Color.greenRI)
                                    .matchedGeometryEffect(id: "selection", in: indicator)
                                    .padding(3)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .handCursor()
            }
        }
        .background(hovered ? Color.riffvelioSelection : Color.raised, in: Capsule())
        .clipShape(Capsule())
        .riffvelioHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovered = inside }
        }
    }
}
