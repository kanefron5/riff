import AppKit
import SwiftUI

private struct SwipeActions: ViewModifier {
    let id: String
    let liked: Bool
    let playNext: () -> Void
    let favorite: () -> Void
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
            SwipeRegion(id: id) { distance, ended, cancelled in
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
    func trackSwipe(id: String, liked: Bool, playNext: @escaping () -> Void, favorite: @escaping () -> Void) -> some View {
        modifier(SwipeActions(id: id, liked: liked, playNext: playNext, favorite: favorite))
    }
}

private struct SwipeRegion: NSViewRepresentable {
    let id: String
    let update: (CGFloat, Bool, Bool) -> Void

    func makeNSView(context: Context) -> SwipeView { SwipeView() }
    func updateNSView(_ view: SwipeView, context: Context) {
        view.id = id
        view.update = update
    }

    static func dismantleNSView(_ view: SwipeView, coordinator: ()) {
        SwipeMonitor.shared.remove(view)
    }
}

@MainActor
private final class SwipeView: NSView {
    var id = ""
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
private final class SwipeMonitor {
    static let shared = SwipeMonitor()
    private let views = NSHashTable<SwipeView>.weakObjects()
    private weak var candidate: SwipeView?
    private var current: SwipeView?
    private weak var sessionWindow: NSWindow?
    private weak var momentumWindow: NSWindow?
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
            momentumWindow = nil
        }
    }

    private func target(for event: NSEvent) -> SwipeView? {
        views.allObjects.first { view in
            guard let window = view.window, window === event.window,
                  !view.isHiddenOrHasHiddenAncestor else { return false }
            return view.visibleRect.contains(view.convert(event.locationInWindow, from: nil))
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
            let consumed = momentumWindow != nil && momentumWindow === event.window
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                momentumWindow = nil
            }
            return consumed
        }
        guard !event.phase.isEmpty else { return false }
        if event.phase.contains(.began) {
            let next = target(for: event)
            if current != nil { finish(cancelled: true) }
            candidate = next
            direction = SwipeDirection()
            momentumWindow = nil
        }
        let ended = event.phase.contains(.ended)
        let cancelled = event.phase.contains(.cancelled)
        if ended || cancelled {
            let consumed = current != nil
            if consumed {
                momentumWindow = event.window
                finish(cancelled: cancelled)
            } else {
                candidate = nil
                direction = SwipeDirection()
            }
            return consumed
        }
        if let current, sessionWindow === event.window {
            distance = max(-240, min(240, distance + event.scrollingDeltaX))
            current.update?(distance, false, false)
            return true
        }
        guard let candidate, candidate.window === event.window else { return false }
        let (decision, delta) = direction.move(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
        guard decision == .horizontal else { return false }
        current = candidate
        sessionWindow = event.window
        distance = max(-240, min(240, delta))
        current?.update?(distance, false, false)
        return true
    }
}
