import SwiftUI

public struct FilterMenu<Value: Hashable>: View {
    private let options: [(Value, String)]
    private let symbol: String
    @Binding private var selection: Value
    @State private var hovered = false

    public init(_ options: [(Value, String)], selection: Binding<Value>, symbol: String = "line.3.horizontal.decrease") {
        self.options = options
        self.symbol = symbol
        _selection = selection
    }

    private var title: String { options.first { $0.0 == selection }?.1 ?? "" }

    public var body: some View {
        Menu {
            ForEach(options.indices, id: \.self) { index in
                let (value, label) = options[index]
                Button {
                    selection = value
                } label: {
                    if selection == value { Label(label, systemImage: "checkmark") }
                    else { Text(label) }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                Text(title)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .font(.riffvelioBody)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(hovered ? Color.riffvelioHoveredSelection : Color.riffvelioSelection, in: Capsule())
            .contentShape(Capsule())
        }
        .riffvelioMenu()
        .riffvelioHover { hovered = $0 }
    }
}
