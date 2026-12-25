import AppKit
import SwiftUI

public extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static func riffAdaptive(dark: Int, light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255,
                           green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let riffText = riffAdaptive(dark: 0xffffff, light: 0x171b19)
    static let riffOnText = riffAdaptive(dark: 0x000000, light: 0xffffff)
    static let riffOverlay = riffAdaptive(dark: 0xffffff, light: 0x17231b)
    static let riffCanvas = riffAdaptive(dark: 0x000000, light: 0xe7ebe8)
    static let riffSurface = riffAdaptive(dark: 0x242424, light: 0xf1f4f2)
    static let riffAccent = riffAdaptive(dark: 0x1ed760, light: 0x007a63)
    static let riffSelection = riffAdaptive(dark: 0x292929, light: 0xe0e7e2)
    static let riffHoveredSelection = riffAdaptive(dark: 0x333333, light: 0xd4ded7)

    static let greenRI = riffAdaptive(dark: 0x1ed760, light: 0x007a63)
    static let riffOnAccent = riffAdaptive(dark: 0x000000, light: 0xffffff)
    static let paneRI = riffAdaptive(dark: 0x121212, light: 0xffffff)
    static let raised = riffAdaptive(dark: 0x1f1f1f, light: 0xf0f3f1)
    static let muted = riffAdaptive(dark: 0xb3b3b3, light: 0x535e57)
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

public enum RiffAppearance {
    public static let themeKey = "appearance.theme"

    public enum Theme: String, CaseIterable {
        case system, dark, light

        public func resolved(systemIsDark: Bool) -> Theme {
            self == .system ? (systemIsDark ? .dark : .light) : self
        }

        public var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .dark: return .dark
            case .light: return .light
            }
        }
    }

    public static func selectedTheme(theme: String) -> Theme {
        return Theme(rawValue: theme) ?? .system
    }
}
