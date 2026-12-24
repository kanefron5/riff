import Observation
import SwiftUI

@MainActor @Observable
public final class RiffModalState {
    private var dialogs: Set<UUID> = []
    public var isPresented: Bool { !dialogs.isEmpty }
    public init() {}

    fileprivate func present(_ id: UUID) { dialogs.insert(id) }
    fileprivate func dismiss(_ id: UUID) { dialogs.remove(id) }
}

private struct RiffModalStateKey: EnvironmentKey {
    static let defaultValue: RiffModalState? = nil
}

private struct RiffDialogContentKey: EnvironmentKey {
    static let defaultValue = false
}

private struct RiffInteractionEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

public extension EnvironmentValues {
    var riffInteractionEnabled: Bool {
        get { self[RiffInteractionEnabledKey.self] }
        set { self[RiffInteractionEnabledKey.self] = newValue }
    }

    var riffModalState: RiffModalState? {
        get { self[RiffModalStateKey.self] }
        set { self[RiffModalStateKey.self] = newValue }
    }

    fileprivate var riffDialogContent: Bool {
        get { self[RiffDialogContentKey.self] }
        set { self[RiffDialogContentKey.self] = newValue }
    }
}

struct RiffPointerPermission: DynamicProperty {
    @Environment(\.riffModalState) private var modal
    @Environment(\.riffDialogContent) private var dialogContent
    @Environment(\.riffInteractionEnabled) private var interactionEnabled
    @MainActor var allowed: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["RIFF_WINDOW_GOLDENS"] != nil { return false }
        #endif
        guard interactionEnabled else { return false }
        if dialogContent { return true }
        return modal?.isPresented != true
    }
}

private struct RiffHover: ViewModifier {
    var action: (Bool) -> Void
    private var permission = RiffPointerPermission()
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

private struct RiffSheetLifecycle: ViewModifier {
    @Environment(\.riffModalState) private var modal
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .environment(\.riffDialogContent, true)
            .onAppear { modal?.present(id) }
            .onDisappear { modal?.dismiss(id) }
    }
}

public extension View {
    func riffHover(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(RiffHover(action: action))
    }

    func riffSheet<Content: View>(isPresented: Binding<Bool>,
                                  @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented) {
            content().modifier(RiffSheetLifecycle())
        }
    }

    func riffSheet<Item: Identifiable, Content: View>(item: Binding<Item?>,
                                                     @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        sheet(item: item) { item in
            content(item).modifier(RiffSheetLifecycle())
        }
    }
}
