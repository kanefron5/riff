import SwiftUI

private struct NavigationPreviewKey: EnvironmentKey {
    static let defaultValue: NavigationEntry? = nil
}

extension EnvironmentValues {
    package var navigationPreview: NavigationEntry? {
        get { self[NavigationPreviewKey.self] }
        set { self[NavigationPreviewKey.self] = newValue }
    }
}
