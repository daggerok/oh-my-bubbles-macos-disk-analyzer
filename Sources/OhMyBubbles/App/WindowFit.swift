import AppKit

/// The window size that makes the canvas a square: the bubbles live in a circle, so a square wastes nothing.
/// It is a starting size and a menu command, never a lock: the aspect ratio stays free
@MainActor
enum WindowFit {
    /// Height of the status line under the canvas (30 points and its divider)
    static let bottomBar: CGFloat = 31
    /// The canvas side as a share of the screen height that is free of the menu bar and the Dock
    static let share: CGFloat = 0.8

    static func side(on screen: NSScreen?) -> CGFloat {
        let visible = screen?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        return max((min(visible.height, visible.width) * share).rounded(), 520)
    }

    /// Content size (below the toolbar) for a new window on the main screen
    static func defaultContentSize() -> CGSize {
        let side = side(on: NSScreen.main)
        return CGSize(width: side, height: side + bottomBar)
    }

    /// "Fit to Bubble": back to the square around the window's current center, on its own screen
    static func fit(_ canvas: NSView) {
        guard let window = canvas.window, !window.styleMask.contains(.fullScreen) else { return }
        let side = side(on: window.screen)
        // everything of the window that is not canvas: title bar, toolbar, status line, an open panel
        let extraWidth = window.frame.width - canvas.bounds.width
        // the canvas reaches under the status line, so that strip is not part of the square
        let extraHeight = window.frame.height - (canvas.bounds.height - bottomBar)
        var frame = NSRect(x: 0, y: 0, width: side + extraWidth, height: side + extraHeight)
        frame.origin = CGPoint(x: window.frame.midX - frame.width / 2, y: window.frame.midY - frame.height / 2)
        if let visible = window.screen?.visibleFrame {
            frame.size.width = min(frame.width, visible.width)
            frame.size.height = min(frame.height, visible.height)
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        window.setFrame(frame, display: true, animate: true)
    }
}
