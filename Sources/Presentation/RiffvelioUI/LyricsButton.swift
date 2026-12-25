import RiffvelioLocalization
import SwiftUI

public struct LyricsButton: View {
    @Environment(\.isEnabled) private var enabled
    private let active: Bool
    private let online: Bool
    private let action: () -> Void

    public init(active: Bool, online: Bool = false, action: @escaping () -> Void) {
        self.active = active
        self.online = online
        self.action = action
    }

    public var body: some View {
        ScalingButton(enabled: enabled, action: action) { hovered in
            let color: Color = active ? .riffvelioAccent : hovered && enabled ? .riffvelioText : .muted
            Path { path in
                path.addArc(center: CGPoint(x: 4, y: 4), radius: 3.2,
                            startAngle: .degrees(140), endAngle: .degrees(400), clockwise: false)
                path.addLine(to: CGPoint(x: 5.7, y: 17))
                path.addQuadCurve(to: CGPoint(x: 2.3, y: 17), control: CGPoint(x: 4, y: 20.4))
                path.addLine(to: CGPoint(x: 1.55, y: 6.06))
                path.move(to: CGPoint(x: 1.55, y: 6.06))
                path.addLine(to: CGPoint(x: 6.45, y: 6.06))
            }
            .stroke(style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
            .frame(width: 8, height: 20)
            .rotationEffect(.degrees(45))
            .foregroundStyle(color)
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
            .overlay(alignment: .bottomTrailing) {
                if online { CloudBadge(color: color).offset(x: -3, y: -5).allowsHitTesting(false) }
            }
        }
        .opacity(enabled ? 1 : 0.32)
        .accessibilityLabel(L("lyrics"))
        .help(L("lyrics"))
    }
}
