import AppKit
import SwiftUI

private struct SwipeActions: ViewModifier {
    let id: String
    let liked: Bool
    let playNext: () -> Void
    let favorite: () -> Void
    @Environment(\.riffvelioInteractionEnabled) private var interactionEnabled
    @State private var offset: CGFloat = 0
    @State private var right = true

    private let threshold: CGFloat = 85

    func body(content: Content) -> some View {
        let active = abs(offset) >= threshold
        ZStack {
            GeometryReader { geometry in
                let width = min(geometry.size.width, abs(offset))
                ZStack {
                    (active ? (!right && liked ? Color.red : Color.greenRI) : Color(white: 0.32))
                    if right {
                        QueueSwipeIcon()
                            .fill(.white)
                            .frame(width: 22, height: 22)
                    } else if liked {
                        Image(systemName: "trash")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: width)
                .clipped()
                .frame(maxWidth: .infinity, alignment: right ? .leading : .trailing)
            }
            .allowsHitTesting(false)
            content
                .background(Color.paneRI)
                .offset(x: offset)
        }
        .clipped()
        .background {
            SwipeRegion(id: id, enabled: interactionEnabled) { distance, ended, cancelled in
                if cancelled {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { offset = 0 }
                } else if ended {
                    if abs(distance) >= threshold {
                        if distance < 0 { favorite() } else { playNext() }
                    }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { offset = 0 }
                } else {
                    offset = distance
                    if offset != 0 { right = offset > 0 }
                }
            }
        }
    }
}

private struct QueueSwipeIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(CGRect(x: 14, y: 41, width: 47, height: 14))
        path.addRect(CGRect(x: 31, y: 24, width: 14, height: 47))

        path.move(to: CGPoint(x: 78, y: 42))
        path.addLine(to: CGPoint(x: 120, y: 42))
        path.addCurve(to: CGPoint(x: 143, y: 62),
                      control1: CGPoint(x: 135, y: 42), control2: CGPoint(x: 143, y: 49))
        path.addCurve(to: CGPoint(x: 120, y: 83),
                      control1: CGPoint(x: 143, y: 75), control2: CGPoint(x: 134, y: 83))
        path.addLine(to: CGPoint(x: 59, y: 83))
        path.addLine(to: CGPoint(x: 71, y: 70))
        path.addLine(to: CGPoint(x: 119, y: 70))
        path.addCurve(to: CGPoint(x: 129, y: 62),
                      control1: CGPoint(x: 125, y: 70), control2: CGPoint(x: 129, y: 67))
        path.addCurve(to: CGPoint(x: 119, y: 54),
                      control1: CGPoint(x: 129, y: 57), control2: CGPoint(x: 125, y: 54))
        path.addLine(to: CGPoint(x: 78, y: 54))
        path.closeSubpath()
        path.addRect(CGRect(x: 32, y: 106, width: 104, height: 12))
        path.addRect(CGRect(x: 32, y: 140, width: 104, height: 12))

        let scale = min(rect.width / 129, rect.height / 128)
        return path.applying(CGAffineTransform(translationX: -14, y: -24))
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .applying(CGAffineTransform(translationX: rect.midX - 129 * scale / 2,
                                       y: rect.midY - 128 * scale / 2))
    }
}

public extension View {
    func navigationSwipe(enabled: Bool, update: @escaping (CGFloat, Bool, Bool) -> Void) -> some View {
        background { SwipeRegion(id: "navigation", navigation: true, enabled: enabled, update: update) }
    }

    func trackSwipe(id: String, liked: Bool, playNext: @escaping () -> Void, favorite: @escaping () -> Void) -> some View {
        modifier(SwipeActions(id: id, liked: liked, playNext: playNext, favorite: favorite))
    }
}

private struct SwipeRegion: NSViewRepresentable {
    let id: String
    var navigation = false
    var enabled = true
    let update: (CGFloat, Bool, Bool) -> Void

    func makeNSView(context: Context) -> SwipeView { SwipeView() }
    func updateNSView(_ view: SwipeView, context: Context) {
        view.id = id
        view.navigation = navigation
        view.enabled = enabled
        view.update = update
    }

    static func dismantleNSView(_ view: SwipeView, coordinator: ()) {
        SwipeMonitor.shared.remove(view)
    }
}

@MainActor
private final class SwipeView: NSView {
    var id = ""
    var navigation = false
    var enabled = true
    var update: ((CGFloat, Bool, Bool) -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        SwipeTrace.record("view.window view=\(ObjectIdentifier(self)) attached=\(window != nil)")
        if window == nil { SwipeMonitor.shared.remove(self) }
        else { SwipeMonitor.shared.add(self) }
    }
}

// Decide once per gesture so diagonal scrolling cannot turn into a swipe midway.
package struct SwipeDirection {
    package enum Decision: Equatable { case pending, horizontal, vertical }
    package private(set) var decision: Decision = .pending
    private var x: CGFloat = 0
    private var y: CGFloat = 0

    package init() {}

    package mutating func move(x dx: CGFloat, y dy: CGFloat) -> (Decision, CGFloat) {
        if decision == .horizontal { return (decision, dx) }
        if decision == .vertical { return (decision, 0) }
        x += dx
        y += dy
        let horizontal = abs(x)
        let vertical = abs(y)
        if horizontal >= 12 && horizontal > vertical * 1.8 {
            decision = .horizontal
            return (decision, x)
        }
        if vertical >= 6 && vertical >= horizontal * 0.65 || hypot(x, y) >= 24 {
            decision = .vertical
        }
        return (decision, 0)
    }
}

@MainActor
package func horizontalScrollAt(pointInWindow: NSPoint, in root: NSView) -> CGFloat? {
    let point = root.superview?.convert(pointInWindow, from: nil) ?? pointInWindow
    return horizontalScrollAncestor(of: root.hitTest(point))
}

// Only inspect the scroll view under the pointer. Other carousels may retain offsets.
@MainActor
package func horizontalScrollAncestor(of hit: NSView?) -> CGFloat? {
    var view = hit
    while let current = view {
        if let scroll = current as? NSScrollView, let document = scroll.documentView {
            let clip = scroll.contentView
            if document.bounds.width > clip.bounds.width + 1 {
                return max(0, document.convert(clip.bounds, from: clip).minX - document.bounds.minX)
            }
        }
        view = current.superview
    }
    return nil
}

package enum SwipeOwnership: Equatable {
    case track, horizontalScroll, navigation

    package static func resolve(overTrack: Bool, overHorizontalScroll: Bool, canScrollToLeading: Bool = true) -> Self {
        if overTrack { return .track }
        if overHorizontalScroll && canScrollToLeading { return .horizontalScroll }
        return .navigation
    }
}

// End AppKit's scroll sequence before a custom gesture takes ownership.
package func cancelledScrollEvent(from event: NSEvent) -> NSEvent? {
    guard let copy = event.cgEvent?.copy() else { return nil }
    copy.setIntegerValueField(.scrollWheelEventScrollPhase, value: 8) // CGScrollPhaseCancelled
    copy.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
    for field in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                  .scrollWheelEventDeltaAxis3, .scrollWheelEventPointDeltaAxis1,
                  .scrollWheelEventPointDeltaAxis2, .scrollWheelEventPointDeltaAxis3,
                  .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
                  .scrollWheelEventFixedPtDeltaAxis3] {
        copy.setIntegerValueField(field, value: 0)
    }
    return NSEvent(cgEvent: copy)
}

@MainActor
private final class SwipeMonitor {
    static let shared = SwipeMonitor()
    private let views = NSHashTable<SwipeView>.weakObjects()
    private weak var candidate: SwipeView?
    private var current: SwipeView?
    private weak var sessionWindow: NSWindow?
    private weak var suppressedMomentumWindow: NSWindow?
    private var monitor: Any?
    private var direction = SwipeDirection()
    private var distance: CGFloat = 0

    func add(_ view: SwipeView) {
        views.add(view)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                let consumed = MainActor.assumeIsolated { self.handle(event) }
                return consumed ? nil : event
            }
        }
    }

    func remove(_ view: SwipeView) {
        SwipeTrace.record("view.remove view=\(ObjectIdentifier(view)) active=\(current === view)")
        if current === view {
            finish(cancelled: true)
        }
        if candidate === view { candidate = nil }
        views.remove(view)
        if views.allObjects.isEmpty, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            suppressedMomentumWindow = nil
        }
    }

    private func target(for event: NSEvent) -> SwipeView? {
        let local = views.allObjects.filter { view in
            guard view.enabled, let window = view.window, window === event.window,
                  !view.isHiddenOrHasHiddenAncestor else { return false }
            return view.visibleRect.contains(view.convert(event.locationInWindow, from: nil))
        }
        let track = local.first(where: { !$0.navigation })
        let scroll = event.window?.contentView.flatMap {
            horizontalScrollAt(pointInWindow: event.locationInWindow, in: $0)
        }
        let owner = SwipeOwnership.resolve(overTrack: track != nil,
                                           overHorizontalScroll: scroll != nil,
                                           canScrollToLeading: scroll.map { $0 > 1 } ?? false)
        SwipeTrace.record("gesture.owner=\(owner) scrollOffset=\(String(describing: scroll))")
        switch owner {
        case .track: return track
        case .horizontalScroll: return nil
        case .navigation: break
        }
        return views.allObjects.first { view in
            guard view.navigation, view.enabled, let window = view.window, window === event.window,
                  window.attachedSheet == nil, let content = window.contentView,
                  !view.isHiddenOrHasHiddenAncestor else { return false }
            return content.bounds.contains(content.convert(event.locationInWindow, from: nil))
        }
    }

    private func finish(cancelled: Bool) {
        SwipeTrace.record("gesture.finish cancelled=\(cancelled) distance=\(distance)")
        current?.update?(distance, true, cancelled)
        current = nil
        candidate = nil
        sessionWindow = nil
        distance = 0
        direction = SwipeDirection()
    }

    private func handle(_ event: NSEvent) -> Bool {
        SwipeTrace.record("wheel phase=\(event.phase.rawValue) momentum=\(event.momentumPhase.rawValue) dx=\(event.scrollingDeltaX) dy=\(event.scrollingDeltaY) active=\(current != nil)")
        guard event.hasPreciseScrollingDeltas else { return false }
        if !event.momentumPhase.isEmpty {
            let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            let consumed = suppressedMomentumWindow != nil && suppressedMomentumWindow === event.window && horizontal
            if !horizontal || event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                suppressedMomentumWindow = nil
            }
            return consumed
        }
        guard !event.phase.isEmpty else { return false }
        if event.phase.contains(.began) {
            suppressedMomentumWindow = nil
            let next = target(for: event)
            if current != nil { finish(cancelled: true) }
            candidate = next
            direction = SwipeDirection()
        }
        let ended = event.phase.contains(.ended)
        let cancelled = event.phase.contains(.cancelled)
        if ended || cancelled {
            let consumed = current != nil
            if consumed {
                suppressedMomentumWindow = event.window
                finish(cancelled: cancelled)
            } else {
                candidate = nil
                direction = SwipeDirection()
            }
            // AppKit already received a cancellation when ownership changed.
            return consumed
        }
        if let current, sessionWindow === event.window {
            let limit = current.navigation ? (event.window?.contentView?.bounds.width ?? 240) : 240
            distance = max(-limit, min(limit, distance + event.scrollingDeltaX))
            current.update?(distance, false, false)
            return true
        }
        guard let candidate, candidate.window === event.window else { return false }
        let (decision, delta) = direction.move(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
        guard decision == .horizontal else { return false }
        if candidate.navigation && !InteractiveBackPolicy.canStart(distance: delta) {
            self.candidate = nil
            return false
        }
        guard let window = event.window, let cancellation = cancelledScrollEvent(from: event) else {
            self.candidate = nil
            return false
        }
        // Dispatch directly to the window so the local monitor does not re-enter.
        window.sendEvent(cancellation)
        current = candidate
        sessionWindow = window
        let limit = candidate.navigation ? (event.window?.contentView?.bounds.width ?? 240) : 240
        distance = max(-limit, min(limit, delta))
        current?.update?(distance, false, false)
        return true
    }
}

public enum InteractiveBackPolicy {
    package static func canStart(distance: CGFloat) -> Bool { distance > 0 }

    public static func shouldCommit(distance: CGFloat, width: CGFloat) -> Bool {
        guard width > 0 else { return false }
        return distance >= min(160, width * 0.35)
    }
}
