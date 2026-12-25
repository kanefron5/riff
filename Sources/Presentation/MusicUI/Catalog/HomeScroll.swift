import AppState
import RiffvelioUI
import SwiftUI

@MainActor @Observable package final class HomeScroll {
    private let entry: NavigationEntry
    package init(entry: NavigationEntry) { self.entry = entry }
    package var active = false
    package func offset(_ section: String) -> CGFloat { entry.horizontalOffsets[section] ?? 0 }
    package func save(_ offset: CGFloat, section: String) { entry.horizontalOffsets[section] = max(0, offset) }
}

// Store each home row independently in its navigation entry.
struct HomeHorizontalRestoration: ViewModifier {
    @Environment(HomeScroll.self) private var home: HomeScroll?
    let section: String?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentOffset.x + $0.contentInsets.leading) } action: { _, x in
                if let section { home?.save(x, section: section) }
            }
    }
}
