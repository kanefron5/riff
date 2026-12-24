import AppState
import Foundation
import SwiftUI

package struct ReleaseFeedUpdates: ViewModifier {
    private let store: Store

    package init(store: Store) { self.store = store }

    private struct Options: Equatable {
        let loaded: Bool
        let demo: Bool
        let enabled: Bool
        let years: Int
        let revision: UUID
    }

    package func body(content: Content) -> some View {
        let options = Options(loaded: store.libraryLaunchState == .loaded, demo: store.isDemo,
                              enabled: store.releaseDiscoveryEnabled, years: store.releaseSearchYears,
                              revision: store.catalog.revision)
        content.onChange(of: options, initial: true) { _, value in
            ReleaseFeed.shared.configure(catalog: store.catalog, years: value.years, loaded: value.loaded,
                                         enabled: value.enabled, demo: value.demo)
            if value.loaded && value.demo { ReleaseFeed.demo.seedDemo(directory: store.directory, now: store.displayDate) }
        }
    }
}
