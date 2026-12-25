import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct HomeHeading: View {
    @Environment(Store.self) private var store
    private let title: String
    private let page: Page?
    private let online: Bool

    package init(_ title: String, page: Page? = nil, online: Bool = false) {
        self.title = title
        self.page = page
        self.online = online
    }

    package var body: some View {
        let label = HStack(spacing: 8) {
            if online { CloudIndicator() }
            Text(title).font(.riffvelioHeading).lineLimit(1)
        }
        Group {
            if let page {
                Button { store.go(page) } label: { label }
            } else {
                label
            }
        }.padding(.top, 30).padding(.bottom, 10)
    }
}
