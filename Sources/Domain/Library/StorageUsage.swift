import RiffLocalization
import Foundation

package struct StorageUsage: Sendable {
    package init() {}

    package var database: Int64 = 0
    package var artwork: Int64 = 0
    package var total: Int64 { database + artwork }

    package static func formatted(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file, spellsOutZero: false).locale(RiffLanguage.selected.locale))
    }
}
