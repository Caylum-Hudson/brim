import Cocoa

/// An invisible window round a closed notch. It hears the pointer arrive, so Brim isn't sent every
/// move made anywhere on the Mac. Clicks, drags and scrolling pass through it.
final class NotchSensorPanel: NSPanel {
    private final class Ear: NSView {
        var heard: () -> Void = {}
        override func mouseEntered(with _: NSEvent) { heard() }
        override func mouseMoved(with _: NSEvent) { heard() }
        override func mouseExited(with _: NSEvent) { heard() }
        override func isAccessibilityElement() -> Bool { false }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func isAccessibilityElement() -> Bool { false }
    /// It reaches past the top of the screen, as the hot zone does.
    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect { frameRect }

    init(frame: NSRect, heard: @escaping () -> Void) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        animationBehavior = .none
        sharingType = .none
        isExcludedFromWindowsMenu = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let ear = Ear(frame: NSRect(origin: .zero, size: frame.size))
        ear.heard = heard
        ear.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                           owner: ear, userInfo: nil))
        contentView = ear
    }
}
