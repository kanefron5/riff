import Foundation
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct ReleaseCard: View {
    package init(release: NewRelease, size: CGFloat, directory: URL) {
        self.release = release
        self.size = size
        self.directory = directory
    }
    @Environment(\.openURL) private var openURL
    let release: NewRelease
    let size: CGFloat
    let directory: URL

    package var body: some View {
        Button {
            if let url = release.url { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                RemoteArtwork(url: release.artworkURL, size: size, directory: directory)
                    .shadow(color: .black.opacity(0.35), radius: 8)
                    .padding(.bottom, 6)
                Text(release.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(release.artist).foregroundStyle(Color.muted).lineLimit(1)
            }
            .frame(width: size, alignment: .leading)
            .padding(8)
        }.buttonStyle(HoverButton()).handCursor()
    }
}
