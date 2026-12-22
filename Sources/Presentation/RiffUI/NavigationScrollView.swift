import SwiftUI

// Keeps a scroll view's position in the navigation entry supplied by its caller.
package struct NavigationScrollView<Content: View>: View {
    private let saved: () -> CGFloat
    private let save: (CGFloat) -> Void
    private let content: Content
    @State private var position = ScrollPosition()
    @State private var restored = false

    package init(saved: @escaping () -> CGFloat, save: @escaping (CGFloat) -> Void,
                 @ViewBuilder content: () -> Content) {
        self.saved = saved
        self.save = save
        self.content = content()
    }

    package var body: some View {
        ScrollView { content }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentOffset.y + $0.contentInsets.top) } action: { _, y in
                if restored { save(y) }
            }
            .task {
                let y = saved()
                if y > 0 { position.scrollTo(y: y) }
                await Task.yield()
                restored = true
            }
    }
}
