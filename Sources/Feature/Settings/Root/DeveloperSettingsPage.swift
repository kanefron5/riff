import RiffvelioLocalization
import AppState
import DeveloperSettingsFeature
import RiffvelioUI
import SwiftUI

package struct DeveloperSettingsPage: View {
    package init() {}

    @Environment(Store.self) private var store
    @Environment(\.navigationPreview) private var preview

    package var body: some View {
        GeometryReader { geo in
            NavigationScrollView(saved: { [entry = preview ?? store.navigation] in entry.scroll.offset },
                                 save: { [entry = preview ?? store.navigation] in entry.scroll.offset = $0 }) {
                VStack(alignment: .leading, spacing: 18) {
                    Text(L("settings.developer.title"))
                        .font(.system(size: 32, weight: .bold))
                        .padding(.bottom, 18)
                    DeveloperSettings()
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, geo.size.width < 500 ? 18 : 32)
                .padding(.vertical, 30)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.paneRI)
        .toggleStyle(.switch)
        .tint(Color.greenRI)
    }
}
