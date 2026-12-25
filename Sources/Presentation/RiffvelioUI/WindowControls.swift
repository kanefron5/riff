import AppKit
import SwiftUI

/// Window buttons live in the toolbar layout so AppKit can manage the native title bar freely.
public struct RiffvelioWindowControls: NSViewRepresentable {
    public init() {}

    public final class ControlsView: NSView {
        private var buttons: [NSButton] = []

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            buttons.forEach { $0.removeFromSuperview() }
            buttons = []
            guard let window else { return }
            for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(type)?.isHidden = true
                guard let button = NSWindow.standardWindowButton(type, for: window.styleMask) else { continue }
                button.target = self
                switch type {
                case .closeButton: button.action = #selector(closeWindow)
                case .miniaturizeButton: button.action = #selector(minimizeWindow)
                default: button.action = #selector(zoomWindow)
                }
                addSubview(button)
                buttons.append(button)
            }
            NotificationCenter.default.addObserver(self, selector: #selector(hideButtons),
                                                   name: NSWindow.willEnterFullScreenNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(updateVisibility),
                                                   name: NSWindow.didExitFullScreenNotification, object: window)
            updateVisibility()
            needsLayout = true
        }

        public override func layout() {
            super.layout()
            for (index, button) in buttons.enumerated() {
                let size = button.frame.size
                button.frame = NSRect(x: 27 + CGFloat(index) * 23 - size.width / 2,
                                      y: bounds.midY - size.height / 2, width: size.width, height: size.height)
            }
        }

        public override func hitTest(_ point: NSPoint) -> NSView? {
            let hit = super.hitTest(point)
            return hit === self ? nil : hit
        }

        @objc private func hideButtons() {
            buttons.forEach { $0.isHidden = true }
        }

        @objc private func updateVisibility() {
            let fullScreen = window?.styleMask.contains(.fullScreen) == true
            buttons.forEach { $0.isHidden = fullScreen }
        }

        @objc private func closeWindow() { window?.performClose(nil) }
        @objc private func minimizeWindow() { window?.performMiniaturize(nil) }
        @objc private func zoomWindow() {
            guard let window else { return }
            if NSEvent.modifierFlags.contains(.option) { window.performZoom(nil) }
            else { window.toggleFullScreen(nil) }
        }

        deinit { NotificationCenter.default.removeObserver(self) }
    }

    public func makeNSView(context: Context) -> ControlsView {
        let view = ControlsView()
        view.identifier = NSUserInterfaceItemIdentifier("riffvelio.windowControls")
        return view
    }

    public func updateNSView(_ nsView: ControlsView, context: Context) {}
}
