import Observation
import SwiftUI

@MainActor @Observable
public final class RiffvelioModalState {
    private var dialogs: Set<UUID> = []
    public var isPresented: Bool { !dialogs.isEmpty }
    public init() {}

    fileprivate func present(_ id: UUID) { dialogs.insert(id) }
    fileprivate func dismiss(_ id: UUID) { dialogs.remove(id) }
}

private struct RiffvelioModalStateKey: EnvironmentKey {
    static let defaultValue: RiffvelioModalState? = nil
}

private struct RiffvelioDialogContentKey: EnvironmentKey {
    static let defaultValue = false
}

private struct RiffvelioInteractionEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

public extension EnvironmentValues {
    var riffvelioInteractionEnabled: Bool {
        get { self[RiffvelioInteractionEnabledKey.self] }
        set { self[RiffvelioInteractionEnabledKey.self] = newValue }
    }

    var riffvelioModalState: RiffvelioModalState? {
        get { self[RiffvelioModalStateKey.self] }
        set { self[RiffvelioModalStateKey.self] = newValue }
    }

    fileprivate var riffvelioDialogContent: Bool {
        get { self[RiffvelioDialogContentKey.self] }
        set { self[RiffvelioDialogContentKey.self] = newValue }
    }
}

struct RiffvelioPointerPermission: DynamicProperty {
    @Environment(\.riffvelioModalState) private var modal
    @Environment(\.riffvelioDialogContent) private var dialogContent
    @Environment(\.riffvelioInteractionEnabled) private var interactionEnabled
    @MainActor var allowed: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["RIFFVELIO_WINDOW_GOLDENS"] != nil { return false }
        #endif
        guard interactionEnabled else { return false }
        if dialogContent { return true }
        return modal?.isPresented != true
    }
}

private struct RiffvelioHover: ViewModifier {
    var action: (Bool) -> Void
    private var permission = RiffvelioPointerPermission()
    @State private var inside = false

    func body(content: Content) -> some View {
        let allowed = permission.allowed
        content
            .onHover { hovering in
                let value = hovering && allowed
                guard value != inside else { return }
                inside = value
                action(value)
            }
            .onChange(of: allowed) { _, value in
                if !value && inside {
                    inside = false
                    action(false)
                }
            }
    }
}

private struct RiffvelioSheetLifecycle: ViewModifier {
    @Environment(\.riffvelioModalState) private var modal
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .environment(\.riffvelioDialogContent, true)
            .onAppear { modal?.present(id) }
            .onDisappear { modal?.dismiss(id) }
    }
}

public extension View {
    func riffvelioHover(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(RiffvelioHover(action: action))
    }

    func riffvelioSheet<Content: View>(isPresented: Binding<Bool>,
                                  @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented) {
            content().modifier(RiffvelioSheetLifecycle())
        }
    }

    func riffvelioSheet<Item: Identifiable, Content: View>(item: Binding<Item?>,
                                                     @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        sheet(item: item) { item in
            content(item).modifier(RiffvelioSheetLifecycle())
        }
    }
}
