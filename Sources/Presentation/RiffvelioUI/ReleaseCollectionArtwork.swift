import SwiftUI

public struct ReleaseCollectionArtwork: View {
    private let size: CGFloat

    public init(size: CGFloat) { self.size = size }

    public var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x254638), Color(hex: 0x14271f), Color(hex: 0x151d19)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0x1ed760).opacity(0.23), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: size * 0.9)
            vinyl
                .frame(width: size * 0.55, height: size * 0.55)
                .offset(x: size * 0.19, y: -size * 0.10)
                .rotationEffect(.degrees(12))
            sleeve
                .frame(width: size * 0.52, height: size * 0.52)
                .rotationEffect(.degrees(-11))
                .offset(x: -size * 0.11, y: size * 0.04)
            Image(systemName: "arrow.right")
                .font(.system(size: size * 0.075, weight: .bold))
                .foregroundStyle(Color(hex: 0x102218))
                .frame(width: size * 0.17, height: size * 0.17)
                .background(Color(hex: 0x1ed760), in: Circle())
                .shadow(color: .black.opacity(0.3), radius: size * 0.025, y: size * 0.015)
                .offset(x: size * 0.34, y: size * 0.34)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: RiffvelioLayout.artworkRadius))
        .accessibilityHidden(true)
    }

    private var vinyl: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0x555f59), Color(hex: 0x171d19), Color(hex: 0x343d36)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
            ForEach(0..<9) { ring in
                Circle().strokeBorder(.white.opacity(0.10), lineWidth: 0.7)
                    .padding(CGFloat(ring + 1) * size * 0.014)
            }
            Circle().fill(Color(hex: 0x78b78d)).frame(width: size * 0.13)
            Circle().fill(Color(hex: 0x19231c)).frame(width: size * 0.025)
        }
        .shadow(color: .black.opacity(0.45), radius: size * 0.035, x: size * 0.01, y: size * 0.02)
    }

    private var sleeve: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.018)
                .fill(LinearGradient(colors: [Color(hex: 0x83e6a1), Color(hex: 0x2a9b5b), Color(hex: 0x18663e)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1)
                .padding(size * 0.045)
            HStack(alignment: .center, spacing: size * 0.012) {
                ForEach(Array([0.06, 0.12, 0.19, 0.26, 0.16, 0.23, 0.11, 0.06].enumerated()), id: \.offset) { _, height in
                    Capsule().fill(.white.opacity(0.78))
                        .frame(width: size * 0.012, height: size * height)
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.018).strokeBorder(.white.opacity(0.22), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.4), radius: size * 0.035, x: size * 0.015, y: size * 0.025)
    }
}
