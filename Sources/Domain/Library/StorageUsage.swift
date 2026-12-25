import RiffvelioLocalization
import Foundation

package struct StorageUsage: Sendable {
    package init() {}

    package var database: Int64 = 0
    package var artwork: Int64 = 0
    package var releaseArtwork: Int64 = 0
    package static func releaseArtworkDirectory(in directory: URL) -> URL {
        directory.appendingPathComponent("ReleaseArtwork", isDirectory: true)
    }
    package var total: Int64 { database + artwork + releaseArtwork }

    package static func formatted(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file, spellsOutZero: false).locale(RiffvelioLanguage.selected.locale))
    }
}
