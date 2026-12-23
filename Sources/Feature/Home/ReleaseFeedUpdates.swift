import AppState
import SwiftUI

package struct ReleaseFeedUpdates: ViewModifier {
    private let store: Store

    package init(store: Store) { self.store = store }

    package func body(content: Content) -> some View {
        content
            .onChange(of: store.libraryLaunchState == .loaded, initial: true) { _, loaded in
                if loaded {
                    if store.isDemo { ReleaseFeed.demo.seedDemo(directory: store.directory) }
                    else { ReleaseFeed.shared.start(catalog: store.catalog, years: store.releaseSearchYears) }
                }
            }
            .onChange(of: store.releaseSearchYears) { _, _ in
                if !store.isDemo && store.libraryLaunchState == .loaded {
                    ReleaseFeed.shared.start(catalog: store.catalog, years: store.releaseSearchYears)
                }
            }
            .onChange(of: store.catalog.revision) { _, _ in
                if !store.isDemo && store.libraryLaunchState == .loaded { ReleaseFeed.shared.start(catalog: store.catalog, years: store.releaseSearchYears) }
            }
    }
}
