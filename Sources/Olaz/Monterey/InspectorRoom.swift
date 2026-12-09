import AppKit
import QuartzCore

@MainActor
enum InspectorRoom {
    static let windowMinWidth: CGFloat = 960
    /// Room the inspector needs on top of `windowMinWidth` (its ideal width).
    static let inspectorWidth: CGFloat = 300
    static var windowMinWidthWithInspector: CGFloat { windowMinWidth + inspectorWidth }

    /// The window frame that gives the inspector its room: wider by what is missing, growing to the right and moving left only as far as
    /// the screen needs. A frame already wide enough is returned unchanged.
    static func frame(for window: CGRect, in screen: CGRect) -> CGRect {
        let width = min(max(window.width, windowMinWidthWithInspector), screen.width)
        guard width > window.width else { return window }
        var x = window.minX
        if x + width > screen.maxX { x = screen.maxX - width }
        return CGRect(x: max(screen.minX, x), y: window.minY, width: width, height: window.height)
    }

    /// How long the split view takes to slide the inspector in or out. It ignores the SwiftUI transaction (measured on macOS 27: about
    /// a quarter second whatever `withAnimation` asks for); the window widening uses the same duration and curve.
    static let revealDuration: TimeInterval = 0.25

    /// Widens the shell window for the inspector; `completion` runs when the widening animation has ended, or at once when there is
    /// nothing to widen (a window already wide enough, or a full-screen one, which is as wide as it gets).
    static func make(in window: NSWindow?, completion: @escaping @MainActor () -> Void) {
        guard let window, !window.styleMask.contains(.fullScreen), let screen = window.screen ?? NSScreen.main else { completion(); return }
        let target = frame(for: window.frame, in: screen.visibleFrame)
        guard target != window.frame else { completion(); return }
        // `setFrame(_:display:animate:)` is of no use here: on macOS 27 it moves a 300 pt change in one step.
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = revealDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(target, display: true)
        }, completionHandler: { MainActor.onMainThread { completion() } })
    }
}
