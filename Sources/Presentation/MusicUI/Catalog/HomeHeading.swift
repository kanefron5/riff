import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct HomeHeading: View {
    @Environment(Store.self) private var store
    private let title: String
    private let page: Page?

    package init(_ title: String, page: Page? = nil) {
        self.title = title
        self.page = page
    }

    package var body: some View {
        let label = Text(title).font(.riffHeading).lineLimit(1)
        Group {
            if let page {
                Button { store.go(page) } label: { label }
            } else {
                label
            }
        }.padding(.top, 30).padding(.bottom, 10)
    }
}
