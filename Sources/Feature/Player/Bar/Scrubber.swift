import RiffvelioDomain
import RiffvelioUI
import SwiftUI

struct Scrubber: View {
    let value: Double
    let maximum: Double
    let label: String
    let set: (Double) -> Void
    @State private var hovered = false
    @State private var dragging: CGFloat?
    var body: some View {
        GeometryReader { geo in
            let fraction = dragging ?? (maximum > 0 ? max(0, min(1, value / maximum)) : 0)
            let x = geo.size.width * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(Color.riffvelioOverlay.opacity(0.30)).frame(height: 4)
                Capsule().fill(hovered || dragging != nil ? Color.riffvelioAccent : .riffvelioText).frame(width: x, height: 4)
                if hovered || dragging != nil { Circle().fill(Color.riffvelioText).frame(width: 12, height: 12).offset(x: x-6) }
            }.frame(maxHeight: .infinity).contentShape(Rectangle()).riffvelioHover { hovered = $0 }
                .handCursor().gesture(DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let progress = min(1, max(0, gesture.location.x / max(1, geo.size.width)))
                        dragging = progress
                        if maximum == 1 { set(progress) }
                    }
                    .onEnded { _ in
                        if let dragging { set(dragging * maximum) }
                        dragging = nil
                    })
        }.frame(height: 16).accessibilityElement().accessibilityLabel(label)
            .accessibilityValue(maximum == 1 ? "\(Int(value*100))%" : clockText(value))
            .accessibilityAdjustableAction { direction in set(value + (direction == .increment ? 1 : -1) * (maximum == 1 ? 0.05 : 5)) }
    }
}
