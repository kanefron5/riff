import SwiftUI

public extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let greenRI = Color(hex: 0x1ed760)
    static let paneRI = Color(hex: 0x121212)
    static let raised = Color(hex: 0x1f1f1f)
    static let muted = Color(hex: 0xb3b3b3)
}

public extension View {
    func pane() -> some View {
        self.background(Color.paneRI).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    func icon(_ size: CGFloat = 16, weight: Font.Weight = .medium) -> some View {
        self.font(.system(size: size, weight: weight)).frame(width: size+4, height: size+4)
    }
}

public extension Font {
    static let riffBold = Font.system(size: 14, weight: .bold)
    static let riffMedium = Font.system(size: 14, weight: .medium)
    static let riffCaption = Font.system(size: 12)
}
