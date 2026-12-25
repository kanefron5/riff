import SwiftUI

public extension View {
    func riffvelioMenu() -> some View {
        menuStyle(.button).handCursor().buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    func riffvelioMenu(width: CGFloat, height: CGFloat) -> some View {
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(width: width, height: height).contentShape(Rectangle()).handCursor()
    }
}
