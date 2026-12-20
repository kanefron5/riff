import SwiftUI

public extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let riffSurface = Color(hex: 0x242424)
    static let riffSelection = Color(hex: 0x292929)
    static let riffHoveredSelection = Color(hex: 0x333333)

    static let greenRI = Color(hex: 0x1ed760)
    static let paneRI = Color(hex: 0x121212)
    static let raised = Color(hex: 0x1f1f1f)
    static let muted = Color(hex: 0xb3b3b3)
}

public extension View {
    func pane() -> some View {
        self.background(Color.paneRI).clipShape(RoundedRectangle(cornerRadius: RiffLayout.panelRadius, style: .continuous))
    }
    func icon(_ size: CGFloat = 16, weight: Font.Weight = .medium) -> some View {
        self.font(.system(size: size, weight: weight)).frame(width: size+4, height: size+4)
    }
}

public extension Font {
    static let riffBody = Font.system(size: 14)
    static let riffLead = Font.system(size: 16)
    static let riffHeading = Font.system(size: 24, weight: .bold)

    static let riffBold = Font.system(size: 14, weight: .bold)
    static let riffMedium = Font.system(size: 14, weight: .medium)
    static let riffCaption = Font.system(size: 12)
}

public enum RiffLayout {
    public static let panelInset: CGFloat = 16
    public static let panelRadius: CGFloat = 8
    public static let rowRadius: CGFloat = 6
    public static let artworkRadius: CGFloat = 4
    public static let trackInset: CGFloat = 7
}
