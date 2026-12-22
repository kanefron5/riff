import SwiftUI

public struct RemoteArtwork: View {
    private let url: URL?
    private let size: CGFloat

    public init(url: URL?, size: CGFloat) {
        self.url = url
        self.size = size
    }

    public var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Color.riffSurface
                    Image(systemName: "opticaldisc")
                        .font(.system(size: size * 0.32, weight: .light))
                        .foregroundStyle(Color.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: RiffLayout.artworkRadius))
    }
}
