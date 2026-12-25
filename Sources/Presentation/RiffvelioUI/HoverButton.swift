import SwiftUI

public struct HoverButton: ButtonStyle {
    private let base: Color
    private let radius: CGFloat
    private let light: Double

    public init(base: Color = .clear, radius: CGFloat = 6, light: Double = 0.075) {
        self.base = base
        self.radius = radius
        self.light = light
    }

    public func makeBody(configuration: Configuration) -> some View {
        HoverSurface(content: configuration.label, pressed: configuration.isPressed, base: base, radius: radius, light: light)
    }
    struct HoverSurface<Content: View>: View {
        let content: Content
        let pressed: Bool
        let base: Color
        let radius: CGFloat
        let light: Double
        @State var hovered = false
        var body: some View {
            content.contentShape(Rectangle()).background(hovered ? Color.riffvelioOverlay.opacity(light) : Color.clear)
                .background(base).clipShape(RoundedRectangle(cornerRadius: radius))
                .handCursor().opacity(pressed ? 0.75 : 1).riffvelioHover { hovered = $0 }
        }
    }
}
