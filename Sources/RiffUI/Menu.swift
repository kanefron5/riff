import SwiftUI

public extension View {
    func riffMenu() -> some View {
        menuStyle(.button).handCursor().buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    func riffMenu(width: CGFloat, height: CGFloat) -> some View {
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(width: width, height: height).contentShape(Rectangle()).handCursor()
    }
}
