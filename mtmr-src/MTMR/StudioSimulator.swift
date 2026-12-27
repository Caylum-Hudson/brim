import Carbon
import Cocoa
import QuartzCore

/// Screen-aware notch / Dynamic Island anchor geometry for any Mac display.
struct NotchGeometry {
    let hasNotch: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let screenFrame: NSRect
    let visibleFrame: NSRect

    static func current(for screen: NSScreen) -> NotchGeometry {
        let frame = screen.frame
        let visible = screen.visibleFrame
        let safeTop = screen.safeAreaInsets.top
        if safeTop > 0 {
            let leftWidth = screen.auxiliaryTopLeftArea?.width ?? 0
            let rightWidth = screen.auxiliaryTopRightArea?.width ?? 0
            let gap = frame.width - leftWidth - rightWidth
            let width = (gap >= 120 && gap <= 360) ? gap : 204
            return NotchGeometry(
                hasNotch: true,
                notchWidth: ceil(width),
                notchHeight: ceil(safeTop),
                screenFrame: frame,
                visibleFrame: visible
            )
        }
        let menuBarHeight = max(24, frame.maxY - visible.maxY)
        return NotchGeometry(
            hasNotch: false,
            notchWidth: 152,
            notchHeight: min(menuBarHeight, 32),
            screenFrame: frame,
            visibleFrame: visible
        )
    }

    static func activeScreen(at mouse: NSPoint = NSEvent.mouseLocation) -> NSScreen? {
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}

/// Carbon global hotkey registration (works without Accessibility permission).
final class StudioHotKeyManager {
    enum Preset: String {
        case optionShiftT
        case optionSpace
        case controlSpace
        case commandShiftB
        case off

        var registration: (keyCode: UInt32, modifiers: UInt32)? {
            switch self {
            case .optionShiftT:
                return (UInt32(kVK_ANSI_T), UInt32(optionKey | shiftKey))
            case .optionSpace:
                return (UInt32(kVK_Space), UInt32(optionKey))
            case .controlSpace:
                return (UInt32(kVK_Space), UInt32(controlKey))
            case .commandShiftB:
                return (UInt32(kVK_ANSI_B), UInt32(cmdKey | shiftKey))
            case .off:
                return nil
            }
        }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (() -> Void)?
    private static let signature: OSType = 0x54425348 // 'TBSH'
    private static var nextHotKeyID: UInt32 = 1
    let hotKeyID: UInt32

    init(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
        self.hotKeyID = Self.nextHotKeyID
        Self.nextHotKeyID &+= 1
        if Self.nextHotKeyID == 0 { Self.nextHotKeyID = 1 }
        installHandler()
    }

    deinit {
        unregister()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hkID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                let manager = Unmanaged<StudioHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                guard status == noErr,
                      hkID.signature == StudioHotKeyManager.signature,
                      hkID.id == manager.hotKeyID else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async {
                    manager.onTrigger?()
                }
                return noErr
            },
            1,
            &eventSpec,
            userData,
            &eventHandlerRef
        )
    }

    func register(presetRaw: String) {
        unregister()
        let preset = Preset(rawValue: presetRaw) ?? .optionShiftT
        guard let spec = preset.registration else { return }
        let id = EventHotKeyID(signature: Self.signature, id: hotKeyID)
        RegisterEventHotKey(
            spec.keyCode,
            spec.modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}

/// GPU-composited Dynamic Island / Notch morphing backdrop.
/// Animates `CAShapeLayer.path` at 120fps inside a fixed transparent canvas
/// so macOS never jitters or re-allocates window backing stores.
final class NotchBackdropView: NSView {
    enum VisualStyle {
        case bottomBar
        case attachedNotch
        case floatingPill
    }

    private let backdropGroupLayer = CALayer()
    private let fillLayer = CAShapeLayer()
    private let strokeLayer = CAShapeLayer()
    private let glowLayer = CAGradientLayer()
    private let glowMaskLayer = CAShapeLayer()
    private let dwellAccentLayer = CALayer()

    var visualStyle: VisualStyle = .bottomBar
    var isNotchExpanded: Bool = true
    private(set) var currentShapeRect: CGRect = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        backdropGroupLayer.masksToBounds = false

        fillLayer.fillColor = NSColor.black.cgColor
        fillLayer.shadowColor = NSColor.black.cgColor
        fillLayer.shadowOpacity = 0.36
        fillLayer.shadowRadius = 16
        fillLayer.shadowOffset = CGSize(width: 0, height: -6)

        glowLayer.mask = glowMaskLayer

        strokeLayer.fillColor = NSColor.clear.cgColor
        strokeLayer.strokeColor = NSColor(white: 1.0, alpha: 0.14).cgColor
        strokeLayer.lineWidth = 0.5

        dwellAccentLayer.cornerRadius = 1.5
        dwellAccentLayer.opacity = 0

        backdropGroupLayer.addSublayer(fillLayer)
        backdropGroupLayer.addSublayer(glowLayer)
        backdropGroupLayer.addSublayer(strokeLayer)
        layer?.addSublayer(backdropGroupLayer)
        layer?.addSublayer(dwellAccentLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setDwellAccentVisible(_ visible: Bool, in rect: CGRect) {
        let accentWidth = min(48, max(24, rect.width * 0.26))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dwellAccentLayer.frame = CGRect(
            x: floor(rect.midX - accentWidth / 2),
            y: rect.minY + 3,
            width: accentWidth,
            height: 2.5
        )
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setAnimationDuration(visible ? 0.08 : 0.14)
        dwellAccentLayer.opacity = visible ? 1.0 : 0.0
        CATransaction.commit()
    }

    func setShapeRect(
        _ targetRect: CGRect,
        style: VisualStyle,
        expanded: Bool,
        animated: Bool
    ) {
        let styleChanged = (visualStyle != style)
        visualStyle = style
        isNotchExpanded = expanded
        currentShapeRect = targetRect
        guard targetRect.width > 1, targetRect.height > 1 else { return }
        let shouldAnimateMorph = animated && !styleChanged

        let targetPath = Self.makePath(for: targetRect, style: style, expanded: expanded)
        let targetStrokeAlpha: CGFloat
        let targetShadowOpacity: Float
        let targetShadowRadius: CGFloat
        let targetGlowOpacity: Float
        let targetFillColor: CGColor

        switch style {
        case .bottomBar:
            targetFillColor = NSColor(white: 0.05, alpha: 0.96).cgColor
            targetStrokeAlpha = 0.16
            targetShadowOpacity = 0.36
            targetShadowRadius = 14
            targetGlowOpacity = 0.8
        case .attachedNotch:
            targetFillColor = NSColor.black.cgColor
            targetStrokeAlpha = expanded ? 0.14 : 0.0
            targetShadowOpacity = expanded ? 0.36 : 0.0
            targetShadowRadius = expanded ? 16 : 0
            targetGlowOpacity = expanded ? 0.9 : 0.0
        case .floatingPill:
            targetFillColor = NSColor(white: 0.04, alpha: expanded ? 0.97 : 0.86).cgColor
            targetStrokeAlpha = expanded ? 0.14 : 0.24
            targetShadowOpacity = expanded ? 0.36 : 0.24
            targetShadowRadius = expanded ? 16 : 6
            targetGlowOpacity = expanded ? 0.92 : 0.0
        }

        let currentBounds = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let palette = NotchPalette.current
        let stroke = style == .bottomBar ? NSColor.white : palette.rim
        dwellAccentLayer.backgroundColor = palette.rim.cgColor
        strokeLayer.lineWidth = 0.5
        if style == .bottomBar {
            glowLayer.colors = [0.07, 0.01, 0].map { NSColor(white: 1, alpha: $0).cgColor }
            glowLayer.locations = [0, 0.35, 1]
            glowLayer.startPoint = CGPoint(x: 0.5, y: 1)
            glowLayer.endPoint = CGPoint(x: 0.5, y: 0)
        } else {
            // Dark center blends into the camera. Keep the color on the shoulders.
            glowLayer.colors = [palette.wing, palette.wing, .black, .black, palette.end, palette.end].map(\.cgColor)
            glowLayer.locations = [0, 0.20, 0.41, 0.59, 0.80, 1]
            glowLayer.startPoint = CGPoint(x: 0, y: 0.5)
            glowLayer.endPoint = CGPoint(x: 1, y: 0.5)
        }
        backdropGroupLayer.frame = currentBounds
        fillLayer.frame = currentBounds
        strokeLayer.frame = currentBounds
        glowLayer.frame = currentBounds
        glowMaskLayer.frame = currentBounds
        CATransaction.commit()

        if shouldAnimateMorph, let fromPath = fillLayer.presentation()?.path ?? fillLayer.path {
            fillLayer.removeAnimation(forKey: "morphPath")
            strokeLayer.removeAnimation(forKey: "morphPath")
            glowMaskLayer.removeAnimation(forKey: "morphPath")

            if expanded {
                let stiffness: CGFloat = 320
                let damping: CGFloat = 24
                let mass: CGFloat = 0.85

                func makeSpring(_ keyPath: String, from: Any, to: Any) -> CASpringAnimation {
                    let anim = CASpringAnimation(keyPath: keyPath)
                    anim.fromValue = from
                    anim.toValue = to
                    anim.stiffness = stiffness
                    anim.damping = damping
                    anim.mass = mass
                    anim.initialVelocity = 2.2
                    anim.duration = anim.settlingDuration
                    return anim
                }

                fillLayer.add(makeSpring("path", from: fromPath, to: targetPath), forKey: "morphPath")
                strokeLayer.add(makeSpring("path", from: fromPath, to: targetPath), forKey: "morphPath")
                glowMaskLayer.add(makeSpring("path", from: fromPath, to: targetPath), forKey: "morphPath")

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                fillLayer.path = targetPath
                strokeLayer.path = targetPath
                glowMaskLayer.path = targetPath
                CATransaction.commit()

                CATransaction.begin()
                CATransaction.setAnimationDuration(0.22)
                fillLayer.fillColor = targetFillColor
                strokeLayer.strokeColor = stroke.withAlphaComponent(targetStrokeAlpha).cgColor
                fillLayer.shadowOpacity = targetShadowOpacity
                fillLayer.shadowRadius = targetShadowRadius
                glowLayer.opacity = targetGlowOpacity
                CATransaction.commit()
            } else {
                // Dynamic Island-style retract: a just-over-critically-damped spring. It leaves quickly,
                // then glides into the camera housing with a long silky settle and never overshoots it.
                let retractStiffness: CGFloat = 260
                let retractMass: CGFloat = 1.0
                let retractDamping: CGFloat = 2 * sqrt(retractStiffness * retractMass) + 2
                let makeRetract: () -> CASpringAnimation = {
                    let a = CASpringAnimation(keyPath: "path")
                    a.fromValue = fromPath
                    a.toValue = targetPath
                    a.stiffness = retractStiffness
                    a.damping = retractDamping
                    a.mass = retractMass
                    a.initialVelocity = 0
                    a.duration = a.settlingDuration
                    return a
                }
                fillLayer.add(makeRetract(), forKey: "morphPath")
                strokeLayer.add(makeRetract(), forKey: "morphPath")
                glowMaskLayer.add(makeRetract(), forKey: "morphPath")

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                fillLayer.path = targetPath
                strokeLayer.path = targetPath
                glowMaskLayer.path = targetPath
                CATransaction.commit()

                // Rim light, glow and drop shadow melt away early so the shape reads as pure black glass
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.2)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
                fillLayer.fillColor = targetFillColor
                strokeLayer.strokeColor = stroke.withAlphaComponent(targetStrokeAlpha).cgColor
                fillLayer.shadowOpacity = targetShadowOpacity
                fillLayer.shadowRadius = targetShadowRadius
                glowLayer.opacity = targetGlowOpacity
                CATransaction.commit()
            }
        } else {
            fillLayer.removeAllAnimations()
            strokeLayer.removeAllAnimations()
            glowMaskLayer.removeAllAnimations()

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fillLayer.path = targetPath
            strokeLayer.path = targetPath
            glowMaskLayer.path = targetPath
            fillLayer.fillColor = targetFillColor
            strokeLayer.strokeColor = stroke.withAlphaComponent(targetStrokeAlpha).cgColor
            fillLayer.shadowOpacity = targetShadowOpacity
            fillLayer.shadowRadius = targetShadowRadius
            glowLayer.opacity = targetGlowOpacity
            CATransaction.commit()
        }
    }

    /// Generates an exact 8-point / 4-curve closed path so `CASpringAnimation`
    /// morphs smoothly between collapsed and expanded shapes with zero vertex glitches.
    static func makePath(for rect: CGRect, style: VisualStyle, expanded: Bool) -> CGPath {
        switch style {
        case .bottomBar:
            return CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 14, cornerHeight: 14, transform: nil)
        case .floatingPill:
            let radius = expanded ? min(20, rect.height / 2) : min(rect.height / 2, 10)
            return CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .attachedNotch:
            let ear: CGFloat = expanded ? min(14, rect.width * 0.04) : min(8, rect.width * 0.06)
            let bottomRadius: CGFloat = expanded ? min(20, rect.height * 0.36) : min(11, rect.height * 0.4)
            let minX = rect.minX
            let maxX = rect.maxX
            let minY = rect.minY + 0.5
            let maxY = rect.maxY

            let path = CGMutablePath()
            path.move(to: CGPoint(x: minX, y: maxY))
            path.addQuadCurve(
                to: CGPoint(x: minX + ear, y: maxY - ear),
                control: CGPoint(x: minX + ear, y: maxY)
            )
            path.addLine(to: CGPoint(x: minX + ear, y: minY + bottomRadius))
            path.addQuadCurve(
                to: CGPoint(x: minX + ear + bottomRadius, y: minY),
                control: CGPoint(x: minX + ear, y: minY)
            )
            path.addLine(to: CGPoint(x: maxX - ear - bottomRadius, y: minY))
            path.addQuadCurve(
                to: CGPoint(x: maxX - ear, y: minY + bottomRadius),
                control: CGPoint(x: maxX - ear, y: minY)
            )
            path.addLine(to: CGPoint(x: maxX - ear, y: maxY - ear))
            path.addQuadCurve(
                to: CGPoint(x: maxX, y: maxY),
                control: CGPoint(x: maxX - ear, y: maxY)
            )
            path.closeSubpath()
            return path
        }
    }
}

/// Sleek glass-styled button for the simulator's built-in macOS Control Strip.
private final class SimulatorStripButton: NSButton {
    private var hoverArea: NSTrackingArea?
    private var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isBordered = false
        contentTintColor = .white
        imageScaling = .scaleProportionallyDown
        layer?.cornerRadius = NotchPopoverStyle.controlRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        updateChrome()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        updateChrome()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        resetHoverState()
    }

    override func viewDidHide() {
        super.viewDidHide()
        resetHoverState()
    }

    func resetHoverState() {
        isHovered = false
        updateChrome()
    }

    private func updateChrome() {
        layer?.backgroundColor = NSColor(white: 1.0, alpha: isHovered ? 0.13 : 0.08).cgColor
        layer?.borderColor = NSColor(white: 1.0, alpha: isHovered ? 0.20 : 0.11).cgColor
    }
}

/// Thread-safe reference-counted hold that keeps the notch and any attached
/// approval-sensitive popovers open while a local or macOS approval prompt is visible.
enum NotchApprovalHold {
    static let didChangeNotification = Notification.Name("StudioSimulatorApprovalHoldChanged")
    private static let lock = NSLock()
    private static var activeCount = 0

    static var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeCount > 0
    }

    static func begin() {
        lock.lock()
        activeCount += 1
        let count = activeCount
        lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: didChangeNotification, object: nil, userInfo: ["active": count > 0])
        }
    }

    static func end() {
        lock.lock()
        activeCount = max(0, activeCount - 1)
        let count = activeCount
        lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: didChangeNotification, object: nil, userInfo: ["active": count > 0])
        }
    }

    /// Convenience for keeping an NSPopover alive while a macOS approval dialog is on screen
    /// (clicking Allow on a TCC dialog dismisses .transient popovers unless switched to .applicationDefined).
    static func protectPopover(_ popover: NSPopover?, during active: Bool) {
        guard let popover else { return }
        if Thread.isMainThread {
            popover.behavior = active ? .applicationDefined : .transient
        } else {
            DispatchQueue.main.async {
                popover.behavior = active ? .applicationDefined : .transient
            }
        }
    }
}

/// A pop-up's content that closes itself, or what it is showing, on Escape. Only these are
/// given the key while typing; the notch closes any other pop-up.
protocol NotchEscapeHandling: NSViewController {
    /// Closes a list or an edit that is open inside the pop-up. False means there is none,
    /// so the pop-up itself is next.
    func closeInnerStep() -> Bool
}
extension NotchEscapeHandling {
    func closeInnerStep() -> Bool { false }
}
extension NotchClipboardPopoverViewController: NotchEscapeHandling {}
extension NotchScratchpadPopoverViewController: NotchEscapeHandling {}
extension NotchShelfQuickLookPopoverVC: NotchEscapeHandling {}
extension WeatherCityViewController: NotchEscapeHandling {}
extension QuickConvertPopoverViewController: NotchEscapeHandling {}

/// Host the controller's real item views in a panel that cannot steal keyboard focus.
/// Supports both Bottom Floating Bar mode and 120fps Notch / Dynamic Island Drop-Down mode.
final class StudioSimulator: NSPanel {
    private let surface = NotchBackdropView()
    private let contentContainer = NSView()
    private let leftWingContainer = NSView()
    private let rightWingContainer = NSView()
    private let deck = NotchDeckView()
    let pieces = NotchPiecesView()
    private var isShowingPieces = false
    private var wantsTray = false
    private var readoutPending = false
    private var leftWingItems: [NSTouchBarItem] = []
    private var rightWingItems: [NSTouchBarItem] = []
    private var row: NSView?
    private var host: NSView?
    private var faceWidth: NSLayoutConstraint?
    private var faceHeight: NSLayoutConstraint?
    private var savedTranslatesAutoresizingMask: Bool?
    private var bar: NSTouchBar?
    private var preferredWidth: CGFloat {
        let saved = UserDefaults.standard.integer(forKey: "studio.simulatorWidth")
        return [1085, 1004, 861].contains(saved) ? CGFloat(saved) : StudioLayout.width
    }
    var renderer: String { host == nil ? "Direct AppKit views" : "AppKit NSTouchBarView" }
    private var strip: NSView?
    private var compact = false
    private var expanded = false
    var openSlider: ((Bool) -> Void)?
    var onHide: (() -> Void)?
    var onStudioNotchEvent: (([String: Any]) -> Void)?

    private final class DirectWidgetMenuTarget: NSObject {
        private let handler: () -> Void
        init(_ handler: @escaping () -> Void) { self.handler = handler }
        @objc func invoke(_ sender: Any?) { handler() }
    }
    private var directMenuTargets: [DirectWidgetMenuTarget] = []
    private var isShelfDragHighlighted = false

    // Notch Drop-Down state, monitors & timers
    /// The checks stand in their own pointer, and never move the real one.
    var pointerLocation: () -> NSPoint = { NSEvent.mouseLocation }
    var pressedMouseButtons: () -> Int = { NSEvent.pressedMouseButtons }
    /// What is being dragged, and the screens there are. The checks stand in their own.
    var dragPasteboard: () -> NSPasteboard = { NSPasteboard(name: .drag) }
    var sensorScreens: () -> [NotchGeometry] = { NSScreen.screens.map(NotchGeometry.current(for:)) }
    /// A press outside an open File Shelf, which may be the start of dragging a file to it.
    private var trayPress: (point: NSPoint, dragCount: Int)?
    private var releaseTimer: Timer?
    private var isFileTrayOpen: Bool { isNotchOpen && isShowingPieces && pieces.mode == .tray }
    private(set) var isNotchOpen = false { didSet { syncPointerListeners() } }
    private(set) var isPinned = false
    private(set) var heldOpenForStudio = false { didSet { syncPointerListeners() } }
    private var previewOnlyUntil: Date?
    private var selectedStudioId: String?
    private weak var selectedNotchItem: CustomButtonTouchBarItem?
    private var selectionRing: NSView?
    /// A tile the mouse went down on. It becomes a carry once the mouse moves away.
    private struct DirectNotchDrag {
        let studioId: String
        let startScreenPoint: NSPoint
        let clickCount: Int
        var hasDragged = false
    }
    private var directDrag: DirectNotchDrag?
    /// A setup being tried in Browse is shown, not edited.
    var isLookOnly = false
    var isPreviewOnlyMode: Bool {
        if heldOpenForStudio || TouchBarController.shared.isPreviewingEditorLayout { return true }
        if let until = previewOnlyUntil, Date() < until { return true }
        return false
    }
    private var summonedByHotkey = false
    private var lastHotkeyExpandAt: CFAbsoluteTime = 0
    private var scheduledBasePolicyDelay: TimeInterval?
    private(set) var scheduledCollapseDeadline: CFAbsoluteTime?
    private var minimumCollapseDeadline: CFAbsoluteTime = 0
    private var hoverOpenTimer: Timer?
    private var hoverCloseTimer: Timer?
    private var hideAfterTapTimer: Timer?
    private var typingRecheckTimer: Timer?
    private var typingRecheckDeadline: CFAbsoluteTime?
    private var approvalRecheckTimer: Timer?
    private var approvalRecheckDeadline: CFAbsoluteTime?
    private static let hotkeyGraceDuration: TimeInterval = 3.0
    private var previousPointer: NSPoint?
    private var isMouseInHotzone = false
    private var activeNotchScreen: NSScreen?
    private var hotKeyManager: StudioHotKeyManager?
    /// Between installNotchMouseMonitors and removeAllMonitors.
    private var isListening = false
    /// Round the closed notch, one for each screen.
    private(set) var sensors: [NotchSensorPanel] = []
    private var globalMoveMonitor: Any?
    private var localMoveMonitor: Any?
    private var globalDragMonitor: Any?
    private var localDragMonitor: Any?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var localMouseUpMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    /// The window of the pop-up Escape last closed, which may still be fading out.
    private weak var escapedPopUpWindow: NSWindow?
    private var lastObservedDragChangeCount: Int = NSPasteboard(name: .drag).changeCount
    private var activeFileDragChangeCount: Int?
    private var approvalGraceUntil: CFAbsoluteTime = 0

    private static let systemApprovalBundleIDs: Set<String> = [
        "com.apple.UserNotificationCenter",
        "com.apple.CoreServicesUIAgent",
        "com.apple.SecurityAgent"
    ]

    static func isSystemApprovalDialogActive() -> Bool {
        if NSApp.modalWindow != nil || NotchApprovalHold.isActive {
            return true
        }
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return false
        }
        return systemApprovalBundleIDs.contains(bundleID)
    }

    private var shouldKeepOpenForApproval: Bool {
        NotchApprovalHold.isActive || Self.isSystemApprovalDialogActive() || CFAbsoluteTimeGetCurrent() < approvalGraceUntil
    }

    private var hasUnregisteredVisibleChildWindow: Bool {
        (childWindows ?? []).contains { $0.isVisible }
    }

    private var hasOpenPopover: Bool {
        NotchPopoverRegistry.shared.hasShownPopover
            || NotchPopoverRegistry.shared.hasPendingPopover
            || hasUnregisteredVisibleChildWindow
    }

    // Fixed shadow margins around the expanded notch canvas so shadow never clips
    private static let canvasSideMargin: CGFloat = 24
    private static let canvasBottomMargin: CGFloat = 28

    private var isNotchMode: Bool {
        AppSettings.simulatorMode != "bottom"
    }

    private func resolvedNotchVisualStyle(for geometry: NotchGeometry) -> NotchBackdropView.VisualStyle {
        guard isNotchMode else { return .bottomBar }
        switch AppSettings.simulatorNotchStyle {
        case "notch":
            return .attachedNotch
        case "pill":
            return .floatingPill
        default:
            return geometry.hasNotch ? .attachedNotch : .floatingPill
        }
    }

    /// Prevent macOS from pushing our notch panel down below the menu bar!
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        return frameRect
    }

    /// The panel never becomes key, and Liquid Glass in such a window draws flat unless told otherwise.
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func looksActive() -> Bool { NotchGlass.isOn }

#if STUDIO_SELF_TEST
    /// Pictures are taken of a panel on no screen: everywhere it is put is moved this far left, at 2x.
    static var renderShift: CGFloat = 0
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect.offsetBy(dx: -Self.renderShift, dy: 0), display: flag)
    }
    override var backingScaleFactor: CGFloat { Self.renderShift > 0 ? 2 : super.backingScaleFactor }
#endif

    // Touch Bar gesture recognizers accept direct touches only. Route mouse
    // events to the same button actions, leaving slider tracking to AppKit.
    // While Brim Studio is holding the notch open or previewing edits/palettes,
    // never fire live widget actions: instead support click-to-select,
    // double-click-to-edit, drag-to-reorder, and drag-out-to-remove.
    private weak var trackingButton: CustomHeightButton?
    override func sendEvent(_ event: NSEvent) {
        if isPreviewOnlyMode {
            switch event.type {
            case .leftMouseDown:
                trackingButton = nil
                if isLookOnly { directDrag = nil; return }
                if heldOpenForStudio, let hit = studioHit(atWindowPoint: event.locationInWindow) {
                    directDrag = DirectNotchDrag(studioId: hit.studioId, startScreenPoint: convertPoint(toScreen: event.locationInWindow), clickCount: event.clickCount)
                    highlightStudioSelection(hit.studioId)
                } else {
                    directDrag = nil
                    if heldOpenForStudio {
                        highlightStudioSelection(nil)
                        onStudioNotchEvent?(["type": "select", "studioId": NSNull()])
                    }
                }
                return
            case .leftMouseDragged:
                trackingButton = nil
                guard heldOpenForStudio, var drag = directDrag else { return }
                let mouse = convertPoint(toScreen: event.locationInWindow)
                if !drag.hasDragged && hypot(mouse.x - drag.startScreenPoint.x, mouse.y - drag.startScreenPoint.y) >= 5 {
                    drag.hasDragged = true
                    directDrag = drag
                    pickUp(drag)
                }
                if drag.hasDragged { moveCarry(to: mouse) }
                return
            case .leftMouseUp:
                trackingButton = nil
                guard heldOpenForStudio, let drag = directDrag else {
                    directDrag = nil
                    return
                }
                directDrag = nil
                let mouse = convertPoint(toScreen: event.locationInWindow)
                if !drag.hasDragged {
                    onStudioNotchEvent?(["type": drag.clickCount >= 2 ? "edit" : "select", "studioId": drag.studioId])
                } else if carry != nil {
                    // Nothing is left to put down when Escape already sent it back.
                    let hadPlace = carry?.origin
                    let target = putDown(at: mouse)
                    if let target, target == hadPlace {
                        onStudioNotchEvent?(["type": "select", "studioId": drag.studioId])
                    } else if let target {
                        onStudioNotchEvent?(["type": "move", "studioId": drag.studioId, "target": droppedPayload ?? target.payload])
                    } else {
                        highlightStudioSelection(nil)
                        onStudioNotchEvent?(["type": "remove", "studioId": drag.studioId])
                    }
                }
                NSCursor.arrow.set()
                return
            case .rightMouseDown:
                trackingButton = nil
                if isLookOnly { directDrag = nil; return }
                if heldOpenForStudio, let hit = studioHit(atWindowPoint: event.locationInWindow) {
                    highlightStudioSelection(hit.studioId)
                    onStudioNotchEvent?(["type": "pick", "studioId": hit.studioId])
                    let menu = NSMenu()
                    var targets: [DirectWidgetMenuTarget] = []
                    func addAction(_ title: String, action: String, zone: String? = nil) {
                        let target = DirectWidgetMenuTarget { [weak self] in
                            var payload: [String: Any] = ["type": action, "studioId": hit.studioId]
                            if let zone { payload["zone"] = zone }
                            self?.onStudioNotchEvent?(payload)
                        }
                        targets.append(target)
                        let item = menu.addItem(withTitle: title, action: #selector(DirectWidgetMenuTarget.invoke(_:)), keyEquivalent: "")
                        item.target = target
                    }
                    // Brim's own side widgets have nothing to set until the layout has made them its own.
                    if !TouchBarController.shared.defaultWidgetIds.contains(hit.studioId) {
                        addAction(TouchBarController.shared.groupStudioIds.contains(hit.studioId) ? "Open Group" : "Edit Widget", action: "edit")
                        menu.addItem(.separator())
                    }
                    if hasSides, !TouchBarController.shared.previewsGroup {
                        for (zone, name) in zip(NotchPiecesView.zoneNames, ["Left Side", "Middle", "Right Side"]) where zone != hit.zone {
                            addAction("Move to \(name)", action: "moveZone", zone: zone)
                        }
                    }
                    addAction("Duplicate", action: "duplicate")
                    menu.addItem(.separator())
                    addAction("Remove", action: "remove")
                    directMenuTargets = targets
                    NSMenu.popUpContextMenu(menu, with: event, for: surface)
                    directMenuTargets = []
                }
                return
            case .rightMouseDragged, .rightMouseUp,
                 .otherMouseDown, .otherMouseDragged, .otherMouseUp:
                trackingButton = nil
                return
            default:
                break
            }
        }
        switch event.type {
        case .rightMouseDown:
            var hit = surface.hitTest(event.locationInWindow)
            while let view = hit {
                if view is NotchFileShelfView {
                    super.sendEvent(event)
                    return
                }
                hit = view.superview
            }
            if let menu = surface.menu {
                updateContextMenuState(menu)
                NSMenu.popUpContextMenu(menu, with: event, for: surface)
                return
            }
        case .leftMouseDown:
            lastObservedDragChangeCount = dragPasteboard().changeCount
            if isShowingPieces, isNotchOpen, pieces.mode == .tray, pieces.isCamera(piecesPoint(NSEvent.mouseLocation)) {
                closeShelfTray()
                return
            }
            if isNotchMode && !isNotchOpen {
                if AppSettings.simulatorTrigger != "hotkey" {
                    expandNotch(animated: true, byHotkey: false)
                }
                return
            }
            var hit = surface.hitTest(event.locationInWindow)
            while let view = hit {
                if let button = view as? CustomHeightButton, button.isEnabled {
                    trackingButton = button
                    cancelAutoCollapseTimers()
                    button.mouseDown(with: event)
                    return
                }
                hit = view.superview
            }
        case .leftMouseDragged:
            if let button = trackingButton { button.mouseDragged(with: event); return }
        case .leftMouseUp:
            if let button = trackingButton {
                // Sliders and music controls are used again at once: a tap on one never hides.
                let staysUp = button.superview is NSSlider || (button.cell as? CustomButtonCell)?.parentItem?.keepsNotchOpen == true
                let groupPathBefore = TouchBarController.shared.studioGroupPath
                let rowBefore = self.row
                trackingButton = nil
                if button.window === self { button.mouseUp(with: event) }
                let enteredOrChangedSubmenu = TouchBarController.shared.studioGroupPath != groupPathBefore
                let rowChanged = rowBefore !== self.row
                if isNotchMode && isNotchOpen && !staysUp && !enteredOrChangedSubmenu && !rowChanged && (AppSettings.simulatorHideAfterTap || summonedByHotkey) && canHideAfterTap() {
                    scheduleHideAfterTap()
                } else if isNotchMode && isNotchOpen {
                    reevaluateAutoCollapse(for: pointerLocation())
                }
                return
            }
        default: break
        }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1105, height: 46),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        title = "Brim Notch"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false // Shadow is GPU-rendered by NotchBackdropView.fillLayer
        appearance = NSAppearance(named: .darkAqua)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = surface

        contentContainer.wantsLayer = true
        // Blur filter is attached only for the ~0.25 s open/close transition, then removed (0% idle GPU)
        contentContainer.layerUsesCoreImageFilters = true
        surface.addSubview(contentContainer)

        leftWingContainer.wantsLayer = true
        leftWingContainer.layer?.masksToBounds = true
        rightWingContainer.wantsLayer = true
        rightWingContainer.layer?.masksToBounds = true
        contentContainer.addSubview(deck)
        contentContainer.addSubview(leftWingContainer)
        contentContainer.addSubview(rightWingContainer)
        pieces.isHidden = true
        pieces.onPointerMoved = { [weak self] in self?.pointerMovedOverPieces() }
        // The first layout is shown while the controller is still being made, so only ask it when Studio is there.
        pieces.identify = { [weak self] view in
            self?.heldOpenForStudio == true ? TouchBarController.shared.studioIdentity(for: view)?.studioId : nil
        }
        // The outline around a Dock follows it once it has stopped moving.
        pieces.onSettled = { [weak self] in
            guard let self, self.selectionRing != nil else { return }
            self.highlightStudioSelection(self.selectedStudioId)
        }
        pieces.onTrayFitted = { [weak self] in
            guard let self, self.isNotchOpen else { return }
            let pointer = self.pointerLocation()
            self.updatePassThrough(at: pointer)
            // A shelf that grew under the pointer holds the notch open, as if the pointer had moved onto it.
            if self.isPointerInsideExpandedNotch(pointer) { self.reevaluateAutoCollapse(for: pointer) }
        }
        surface.addSubview(pieces)

        surface.menu = buildContextMenu()

        hotKeyManager = StudioHotKeyManager { [weak self] in
            self?.handleGlobalHotkey()
        }
        syncHotKey()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTogglePinNotification),
            name: Notification.Name("StudioSimulatorTogglePin"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCollapseImmediatelyNotification),
            name: Notification.Name("StudioCollapseNotchImmediately"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleApprovalHoldChanged(_:)),
            name: NotchApprovalHold.didChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePopoverRegistryChanged),
            name: NotchPopoverRegistry.didChangeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceContextChanged),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceContextChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
    }

    @objc private func handlePopoverRegistryChanged() {
        guard isNotchMode, isNotchOpen else { return }
        reevaluateAutoCollapse(for: pointerLocation())
    }

    @objc private func handleApprovalHoldChanged(_ notification: Notification) {
        let active = NotchApprovalHold.isActive
        if active {
            cancelAutoCollapseTimers()
        } else {
            guard isNotchMode, isNotchOpen else { return }
            approvalGraceUntil = CFAbsoluteTimeGetCurrent() + 1.8
            reevaluateAutoCollapse(for: NSEvent.mouseLocation)
        }
    }

    @objc private func workspaceContextChanged() {
        guard isNotchMode, isNotchOpen else { return }
        if AppSettings.simulatorHideInFullScreen,
           !heldOpenForStudio, !isPinned, !hasOpenPopover, !shouldKeepOpenForApproval,
           let screen = validActiveScreen(), Self.isFullScreenActive(on: screen) {
            collapseNotch(animated: true)
            return
        }
        if !Self.isSystemApprovalDialogActive() {
            reevaluateAutoCollapse(for: pointerLocation())
        }
    }

    @objc private func handleCollapseImmediatelyNotification() {
        if isNotchMode && isNotchOpen {
            collapseNotch(animated: false)
        }
    }

    @objc private func handleTogglePinNotification() {
        isPinned.toggle()
        if isPinned {
            cancelAutoCollapseTimers()
            if isNotchMode && !isNotchOpen {
                expandNotch(animated: true, byHotkey: false)
            }
        } else if isNotchMode && isNotchOpen {
            reevaluateAutoCollapse(for: NSEvent.mouseLocation)
        }
        NotificationCenter.default.post(
            name: Notification.Name("StudioSimulatorPinChanged"),
            object: self,
            userInfo: ["pinned": isPinned]
        )
    }

    var notchAccent: NSColor? { isNotchMode ? NotchPalette.current.rim : nil }

    func refreshPalette() {
        guard isNotchMode else { return }
        if isShowingPieces { pieces.refreshColors() }
        surface.setShapeRect(surface.currentShapeRect, style: surface.visualStyle,
                             expanded: surface.isNotchExpanded, animated: false)
        for case let pin as NotchPinBarItem in leftWingItems + rightWingItems { pin.refreshTint() }
        func invalidate(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(invalidate)
        }
        invalidate(contentContainer)
    }

    func setWingItems(left: [NSTouchBarItem], right: [NSTouchBarItem]) {
        let leftSame = left.count == leftWingItems.count && zip(left, leftWingItems).allSatisfy { $0 === $1 }
        let rightSame = right.count == rightWingItems.count && zip(right, rightWingItems).allSatisfy { $0 === $1 }
        guard !leftSame || !rightSame else { return }

        if !leftSame {
            leftWingContainer.subviews.forEach { $0.removeFromSuperview() }
            leftWingItems = left
            for item in left {
                if let shelfItem = item as? NotchFileShelfBarItem {
                    shelfItem.shelfView.onItemsDidChange = { [weak self] _ in
                        self?.reflowWingContainers()
                        self?.readoutDidChange()
                    }
                }
                if let view = item.view {
                    view.removeFromSuperview()
                    view.translatesAutoresizingMaskIntoConstraints = true
                    view.autoresizingMask = []
                    leftWingContainer.addSubview(view)
                }
            }
        }

        if !rightSame {
            rightWingContainer.subviews.forEach { $0.removeFromSuperview() }
            rightWingItems = right
            for item in right {
                if let shelfItem = item as? NotchFileShelfBarItem {
                    shelfItem.shelfView.onItemsDidChange = { [weak self] _ in
                        self?.reflowWingContainers()
                        self?.readoutDidChange()
                    }
                }
                if let view = item.view {
                    view.removeFromSuperview()
                    view.translatesAutoresizingMaskIntoConstraints = true
                    view.autoresizingMask = []
                    rightWingContainer.addSubview(view)
                }
            }
        }

        NotificationCenter.default.post(
            name: Notification.Name("StudioSimulatorPinChanged"),
            object: nil,
            userInfo: ["pinned": isPinned]
        )

        if isShowingPieces {
            if isVisible { positionPanel() }
            return
        }
        if isNotchMode && isNotchOpen, let screen = validActiveScreen() {
            let geometry = NotchGeometry.current(for: screen)
            let style = resolvedNotchVisualStyle(for: geometry)
            let canvas = notchCanvasFrame(for: geometry, style: style)
            let expandedLocal = localRect(fromScreenRect: Self.notchExpandedFrame(for: geometry, preferred: preferredWidth, style: style), in: canvas)
            layoutContents(in: expandedLocal, style: style)
        }
    }

    deinit {
        cancelTimers()
        minimumCollapseDeadline = 0
        removeAllMonitors()
        hotKeyManager?.unregister()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        let openStudioItem = menu.addItem(withTitle: "Open Brim Studio", action: #selector(openStudioFromNotch), keyEquivalent: "")
        openStudioItem.target = self
        menu.addItem(.separator())

        let hideTapItem = menu.addItem(withTitle: "Hide After Clicking a Button", action: #selector(toggleHideAfterTap), keyEquivalent: "")
        hideTapItem.tag = 2003
        hideTapItem.target = self
        menu.addItem(.separator())

        let widths: [(Int, String)] = [
            (1085, "Width · Wide (1085 pt)"),
            (1004, "Width · Medium (1004 pt)"),
            (861, "Width · Compact (861 pt)"),
        ]
        for (width, label) in widths {
            let item = menu.addItem(withTitle: label, action: #selector(resizeBar(_:)), keyEquivalent: "")
            item.tag = width
            item.target = self
        }
        menu.addItem(.separator())
        let hideItem = menu.addItem(withTitle: "Turn Brim Notch Off", action: #selector(hideSimulator), keyEquivalent: "")
        hideItem.tag = 2004
        hideItem.target = self
        return menu
    }

    private func updateContextMenuState(_ menu: NSMenu) {
        for item in menu.items {
            switch item.tag {
            case 2003:
                item.state = AppSettings.simulatorHideAfterTap ? .on : .off
                item.isHidden = !isNotchMode
            case 2004:
                item.title = isNotchMode ? "Turn Brim Notch Off" : "Turn Brim Bar Off"
            case 861, 1004, 1085:
                item.state = CGFloat(item.tag) == preferredWidth ? .on : .off
            default: break
            }
        }
    }

    @objc private func openStudioFromNotch() {
        DesignerWindowController.shared.showWindow()
    }

    @objc private func toggleHideAfterTap() {
        AppSettings.simulatorHideAfterTap.toggle()
    }

    @objc private func resizeBar(_ sender: NSMenuItem) {
        setPreferredWidth(sender.tag)
    }

    func setPreferredWidth(_ width: Int) {
        UserDefaults.standard.set(width, forKey: "studio.simulatorWidth")
        positionPanel()
    }

    func syncHotKey() {
        if AppSettings.simulatorEnabled {
            hotKeyManager?.register(presetRaw: AppSettings.simulatorHotkey)
        } else {
            hotKeyManager?.unregister()
        }
    }

    func applyConfiguration(animateReveal: Bool = false) {
        guard AppSettings.simulatorEnabled, AppSettings.touchBarEnabled, row != nil else {
            clear()
            return
        }
        syncHotKey()
        cancelTimers()
        if !isNotchMode {
            isNotchOpen = true
            summonedByHotkey = false
            removeAllMonitors()
            ignoresMouseEvents = false
            level = .floating
            contentContainer.alphaValue = 1
            contentContainer.isHidden = false
            positionPanel()
            // The bar is always in view, so widgets that stopped with the notch start again.
            BrimActivityGate.shared.resume()
            return
        }
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        installNotchMouseMonitors()
        if animateReveal {
            expandNotch(animated: true, byHotkey: false)
            scheduleAutoCollapse(delay: 2.0)
        } else if isNotchOpen {
            positionPanel()
        } else {
            collapseNotch(animated: false)
        }
    }

    @objc private func hideSimulator() { onHide?() }

    // MARK: - Frame Calculations

    static func panelFrame(in visible: NSRect, preferred: CGFloat = StudioLayout.width) -> NSRect {
        let width = min(preferred + 20, max(1, visible.width - 16))
        return NSRect(x: floor(visible.midX - width / 2), y: visible.minY + 8, width: width, height: 46)
    }

    static func notchCollapsedFrame(for geometry: NotchGeometry, style: NotchBackdropView.VisualStyle) -> NSRect {
        let screen = geometry.screenFrame
        switch style {
        case .attachedNotch:
            let earPadding: CGFloat = 16
            let width = min(geometry.notchWidth + earPadding, screen.width - 16)
            let height = max(28, geometry.notchHeight)
            return NSRect(
                x: floor(screen.midX - width / 2),
                y: screen.maxY - height,
                width: width,
                height: height
            )
        case .floatingPill:
            let width: CGFloat = 148
            let height: CGFloat = 10
            return NSRect(
                x: floor(screen.midX - width / 2),
                y: screen.maxY - height - 5,
                width: width,
                height: height
            )
        case .bottomBar:
            return panelFrame(in: geometry.visibleFrame)
        }
    }

    static func notchExpandedFrame(
        for geometry: NotchGeometry,
        preferred: CGFloat = StudioLayout.width,
        style: NotchBackdropView.VisualStyle
    ) -> NSRect {
        let screen = geometry.screenFrame
        let extraHorizontal: CGFloat = (style == .attachedNotch) ? 52 : 24
        let width = min(preferred + extraHorizontal, max(200, screen.width - 24))
        switch style {
        case .attachedNotch:
            let topCameraClearance = geometry.hasNotch ? max(30, geometry.notchHeight) : max(24, geometry.notchHeight)
            let height = topCameraClearance + 54
            return NSRect(
                x: floor(screen.midX - width / 2),
                y: screen.maxY - height,
                width: width,
                height: height
            )
        case .floatingPill:
            let height: CGFloat = 54
            let topOffset: CGFloat = geometry.hasNotch ? (geometry.notchHeight + 6) : max(28, geometry.notchHeight + 4)
            return NSRect(
                x: floor(screen.midX - width / 2),
                y: screen.maxY - topOffset - height,
                width: width,
                height: height
            )
        case .bottomBar:
            return panelFrame(in: geometry.visibleFrame, preferred: preferred)
        }
    }

    // Intersect the pointer path with the bottom edge. A diagonal move can
    // start below the notch but still enter through a side between events.
    static func enteredFromBelow(_ zone: NSRect, from start: NSPoint, to end: NSPoint) -> Bool {
        guard start.y < zone.minY, zone.contains(end) else { return false }
        let fraction = (zone.minY - start.y) / (end.y - start.y)
        let crossingX = start.x + fraction * (end.x - start.x)
        return crossingX >= zone.minX && crossingX < zone.maxX
    }

    /// Extend above the display so an upward flick can end at the top pixel.
    static func notchHotzoneFrame(for geometry: NotchGeometry) -> NSRect {
        let screen = geometry.screenFrame
        let width = geometry.notchWidth + 36
        let height = max(34, geometry.notchHeight) + 14
        return NSRect(
            x: floor(screen.midX - width / 2),
            y: screen.maxY - max(34, geometry.notchHeight) - 6,
            width: width,
            height: height
        )
    }

    /// Wider and much deeper than the hot zone, so the pointer is seen on its way there. It also
    /// reaches up, for a screen placed above.
    static func notchSensorFrame(for geometry: NotchGeometry) -> NSRect {
        let zone = notchHotzoneFrame(for: geometry)
        return NSRect(x: zone.minX - 60, y: zone.minY - 100, width: zone.width + 120, height: zone.height + 160)
    }

    private func notchCanvasFrame(for geometry: NotchGeometry, style: NotchBackdropView.VisualStyle) -> NSRect {
        if usesPieces { return Self.piecesCanvasFrame(for: geometry, preferred: preferredWidth, attached: style == .attachedNotch) }
        let expanded = Self.notchExpandedFrame(for: geometry, preferred: preferredWidth, style: style)
        let width = expanded.width + Self.canvasSideMargin * 2
        let height = (geometry.screenFrame.maxY - expanded.minY) + Self.canvasBottomMargin
        return NSRect(
            x: floor(geometry.screenFrame.midX - width / 2),
            y: geometry.screenFrame.maxY - height,
            width: width,
            height: height
        )
    }

    private func localRect(fromScreenRect screenRect: NSRect, in canvasFrame: NSRect) -> CGRect {
        CGRect(
            x: screenRect.minX - canvasFrame.minX,
            y: screenRect.minY - canvasFrame.minY,
            width: screenRect.width,
            height: screenRect.height
        )
    }

    // MARK: - Top-Edge Mouse Monitors & Hotkey

    private func installNotchMouseMonitors() {
        isListening = true
        // A drag is only reported while the button is down, so it can be watched for all the time.
        if globalDragMonitor == nil {
            globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
                if let self { self.handlePointerEvent(event.type, at: self.pointerLocation()) }
            }
        }
        if localDragMonitor == nil {
            localDragMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
                if let self { self.handlePointerEvent(event.type, at: self.pointerLocation()) }
                return event
            }
        }
        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                if let self { self.handleOutsideOrNotchClick(at: self.pointerLocation(), button: event.type) }
            }
        }
        if localClickMonitor == nil {
            localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                if let self { self.handleOutsideOrNotchClick(at: self.pointerLocation(), button: event.type) }
                return event
            }
        }
        if globalMouseUpMonitor == nil {
            globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                self?.handleLeftMouseUp()
            }
        }
        if localMouseUpMonitor == nil {
            localMouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                self?.handleLeftMouseUp()
                return event
            }
        }
        // Keys other apps are sent are only watched while the notch is open.
        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event, global: false)
            }
        }
        syncPointerListeners()
    }

    /// Which monitors are watching, for the checks.
    var isWaitingToOpen: Bool { hoverOpenTimer?.isValid == true }
    var watchesEveryMove: Bool { globalMoveMonitor != nil }
    var watchesEveryKey: Bool { globalKeyMonitor != nil }

    /// The one place that follows open and closed. Open: every pointer move and key is watched.
    /// Closed: neither is, and only a sensor round the notch hears the pointer arrive.
    private func syncPointerListeners() {
        let listening = isListening && isNotchMode
        let open = isNotchOpen || heldOpenForStudio
        if listening && open {
            if globalMoveMonitor == nil {
                globalMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                    if let self { self.handlePointerEvent(event.type, at: self.pointerLocation()) }
                }
            }
            if localMoveMonitor == nil {
                localMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                    if let self { self.handlePointerEvent(event.type, at: self.pointerLocation()) }
                    return event
                }
            }
            if globalKeyMonitor == nil {
                globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    self?.handleKeyDown(event, global: true)
                }
            }
        } else {
            for monitor in [globalMoveMonitor, localMoveMonitor, globalKeyMonitor].compactMap({ $0 }) {
                NSEvent.removeMonitor(monitor)
            }
            (globalMoveMonitor, localMoveMonitor, globalKeyMonitor) = (nil, nil, nil)
        }
        let senses = listening && !open && AppSettings.simulatorTrigger == "hover"
            && AppSettings.simulatorEnabled && AppSettings.touchBarEnabled
        let frames = senses ? sensorScreens().map(Self.notchSensorFrame) : []
        guard sensors.map(\.frame) != frames else { return }
        sensors.forEach { $0.close() }
        sensors = frames.map { frame in
            NotchSensorPanel(frame: frame) { [weak self] in
                guard let self, !self.isNotchOpen else { return }
                self.handlePointerEvent(.mouseMoved, at: self.pointerLocation())
            }
        }
        sensors.forEach { $0.orderFrontRegardless() }
    }

    /// Escape closes one thing at a time: a drag, what is open inside a pop-up, the pop-up,
    /// then the notch. Returns nil once the key has been used here.
    @discardableResult
    func handleKeyDown(_ event: NSEvent, global: Bool) -> NSEvent? {
        guard isNotchMode, isNotchOpen, event.keyCode == UInt16(kVK_Escape) else { return event }
        // A key held down is still one press.
        if event.isARepeat { return nil }
        // A menu, the color sampler and an approval each take the key themselves.
        if RunLoop.current.currentMode == .eventTracking || NotchColorPickerBarItem.isSamplingScreen
            || shouldKeepOpenForApproval { return event }
        if isCarrying {
            // The carry's own monitor sees the keys Brim is sent.
            if global { cancelCarryForEscape() }
            return event
        }
        if !global && Self.popUpTakesEscape(event.window) {
            holdAfterEscape()
            return event
        }
        if closeOnePopUpStep() {
            holdAfterEscape()
            return nil
        }
        guard !heldOpenForStudio else { return event }
        collapseNotch(animated: true)
        return nil
    }

    private func closeOnePopUpStep() -> Bool {
        let registry = NotchPopoverRegistry.shared
        if let popover = registry.topShownPopover {
            if (popover.contentViewController as? NotchEscapeHandling)?.closeInnerStep() == true { return true }
            escapedPopUpWindow = popover.contentViewController?.view.window
            registry.close(popover)
            return true
        }
        // A pop-up that never registered still hangs from the notch.
        guard let window = childWindows?.last(where: { $0.isVisible && $0 !== escapedPopUpWindow }) else { return false }
        escapedPopUpWindow = window
        window.close()
        return true
    }

    /// The pointer may be anywhere, so the notch waits long enough for a second press.
    private func holdAfterEscape() {
        minimumCollapseDeadline = max(minimumCollapseDeadline,
                                      CFAbsoluteTimeGetCurrent() + NotchActivityKind.quickPopover.collapseDelay)
        reevaluateAutoCollapse(for: pointerLocation())
    }

    /// Clipboard and Scratchpad watch for Escape themselves, and AppKit doesn't say which monitor
    /// hears it first. When theirs does, the notch never sees the key, so they say so here.
    static func popUpUsedEscape() {
        for notch in NSApp.windows.compactMap({ $0 as? StudioSimulator }) where notch.isNotchMode && notch.isNotchOpen {
            notch.holdAfterEscape()
        }
    }

    private func cancelCarryForEscape() {
        guard let id = carry?.id else { return }
        cancelCarry()
        // Studio has to know which one is outlined now, or Delete would reach another.
        onStudioNotchEvent?(["type": "pick", "studioId": id])
    }

    /// Whether a pop-up is being typed in and knows what to do with Escape. This monitor may see
    /// the key before the pop-up does, so it has to stand aside.
    private static func popUpTakesEscape(_ window: NSWindow?) -> Bool {
        // A field hidden after renaming can still hold the keyboard; it has nothing left to close.
        guard let text = window?.firstResponder as? NSText, text.isEditable, !text.isHiddenOrHasHiddenAncestor else { return false }
        return sequence(first: text as NSResponder, next: \.nextResponder).contains { $0 is NotchEscapeHandling }
    }

    func removeAllMonitors() {
        isListening = false
        syncPointerListeners()
        if let m = globalDragMonitor { NSEvent.removeMonitor(m); globalDragMonitor = nil }
        if let m = localDragMonitor { NSEvent.removeMonitor(m); localDragMonitor = nil }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localClickMonitor { NSEvent.removeMonitor(m); localClickMonitor = nil }
        if let m = globalMouseUpMonitor { NSEvent.removeMonitor(m); globalMouseUpMonitor = nil }
        if let m = localMouseUpMonitor { NSEvent.removeMonitor(m); localMouseUpMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }

    private func validActiveScreen() -> NSScreen? {
        if let active = activeNotchScreen, NSScreen.screens.contains(active) {
            return active
        }
        activeNotchScreen = NotchGeometry.activeScreen()
        return activeNotchScreen
    }

    private func isPointerInsideExpandedNotch(_ mouse: NSPoint, margin: CGFloat = 12) -> Bool {
        guard let screen = validActiveScreen() else { return false }
        if isShowingPieces { return pieces.contains(piecesPoint(mouse), margin: margin) }
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
        let expandedRect = Self.notchExpandedFrame(for: geo, preferred: preferredWidth, style: style).insetBy(dx: -margin, dy: -margin)
        if expandedRect.contains(mouse) { return true }
        // Allow cursor pushed up into the top bezel directly above the expanded bar,
        // capped at screen.frame.maxY + 4 so vertically stacked monitors still collapse.
        return mouse.x >= expandedRect.minX &&
            mouse.x <= expandedRect.maxX &&
            mouse.y >= expandedRect.minY &&
            mouse.y <= screen.frame.maxY + 4
    }

    private func isPointerInsideInteractiveSurface(_ mouse: NSPoint, margin: CGFloat = 12) -> Bool {
        let popoverMargin = min(margin, 8)
        if isPointerInsideExpandedNotch(mouse, margin: margin) { return true }
        if NotchPopoverRegistry.shared.containsScreenPoint(mouse, margin: popoverMargin) { return true }
        return (childWindows ?? []).contains {
            $0.isVisible && $0.frame.insetBy(dx: -popoverMargin, dy: -popoverMargin).contains(mouse)
        }
    }

    func handleOutsideOrNotchClick(at mouse: NSPoint, button: NSEvent.EventType = .leftMouseDown) {
        lastObservedDragChangeCount = dragPasteboard().changeCount
        trayPress = nil
        guard isNotchMode else { return }
        if isNotchOpen {
            guard !isPinned, !heldOpenForStudio, !shouldKeepOpenForApproval else { return }
            if isPointerInsideInteractiveSurface(mouse, margin: 0) {
                return
            }
            if hasOpenPopover {
                // Let .transient NSPopover close cleanly on this click, then re-evaluate collapse.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isNotchOpen else { return }
                    self.reevaluateAutoCollapse(for: NSEvent.mouseLocation)
                }
                return
            }
            // Dragging a file to the File Shelf starts with a press out here, so wait for the release.
            if isFileTrayOpen && button == .leftMouseDown {
                trayPress = (mouse, lastObservedDragChangeCount)
                reevaluateAutoCollapse(for: mouse)
                return
            }
            collapseNotch(animated: true)
            return
        }
        // Collapsed: allow clicking directly on the camera notch / pill to open
        guard AppSettings.simulatorTrigger != "hotkey",
              let screen = NotchGeometry.activeScreen() else { return }
        let geo = NotchGeometry.current(for: screen)
        if Self.notchHotzoneFrame(for: geo).contains(mouse) {
            if AppSettings.simulatorHideInFullScreen && !heldOpenForStudio && !isPinned && Self.isFullScreenActive(on: screen) {
                return
            }
            activeNotchScreen = screen
            expandNotch(animated: true, byHotkey: false)
        }
    }

    // MARK: Carrying a widget

    enum CarryTarget: Equatable {
        /// `tall` says whether a half-height widget takes a whole place to itself, and `pairs`
        /// names the widget it shares a place with: before it when it goes on top. `out` is the
        /// one it takes the top half from, which moves on past `pairs`.
        case place(zone: Int, before: String?, tall: Bool? = nil, pairs: String? = nil, out: String? = nil)
        case group(String)
        /// Classic only knows how far along its bar something is.
        case classic(zone: String, index: Int, count: Int, fraction: Double)

        var payload: [String: Any] {
            switch self {
            case let .place(zone, before, tall, pairs, out):
                var payload: [String: Any] = ["zone": NotchPiecesView.zoneNames[zone], "beforeId": before ?? NSNull()]
                if let tall { payload["tall"] = tall }
                if let pairs { payload["pairId"] = pairs }
                if let out { payload["outId"] = out }
                return payload
            case let .group(id): return ["groupId": id]
            case let .classic(zone, index, count, fraction): return ["zone": zone, "index": index, "count": count, "fraction": fraction]
            }
        }
    }

    /// A widget in the user's hand, from Studio's drawer or off the notch itself.
    private final class Carry {
        let id: String
        let ghost: NotchGhost
        let size: NotchTile.Size
        /// Where a new widget belongs. It snaps there as soon as it is near the notch.
        let home: CarryTarget?
        /// Where a widget already on the notch came from.
        let origin: CarryTarget?
        /// The same on the screen, for Classic, which only knows positions.
        let start: NSRect?
        let groups: Set<String>
        var target: CarryTarget?
        /// Which widgets shared a place when it was picked up. Those pairs stay.
        var pairs: [[String]] = []
        /// A new widget that is over the pieces goes wherever it is held, no longer to its own section.
        var isFree = false
        /// Where a half-height widget's middle was, and the pointer, when `target` was chosen.
        var band: Int?
        var pointer: NSPoint?
        var isLanding = false
        var escape: Any?
        var edgeTimer: Timer?

        init(id: String, ghost: NotchGhost, size: NotchTile.Size, home: CarryTarget?, origin: CarryTarget?, start: NSRect? = nil, groups: Set<String>) {
            self.id = id
            self.ghost = ghost
            self.size = size
            self.home = home
            self.origin = origin
            self.start = start
            self.groups = groups
        }

        func stopListening() {
            if let escape { NSEvent.removeMonitor(escape) }
            escape = nil
            edgeTimer?.invalidate()
            edgeTimer = nil
        }
        deinit { stopListening() }
    }
    private var carry: Carry?
    private var isCarrying: Bool { carry.map { !$0.isLanding } ?? false }
    private var dropGlow: NSView?
    private let dropCaret = NSView()

    /// A new layout replaces every tile. Nothing moves until all of them are in.
    var isRebuildingLayout: Bool {
        get { pieces.isRebuilding }
        set { pieces.isRebuilding = newValue }
    }

    /// Takes over from the web page as soon as a widget leaves Studio's drawer.
    func pickUp(id: String, item json: [String: Any], name: String, symbol: String, home: [String: Any]?, groups: Set<String>, at mouse: NSPoint = NSEvent.mouseLocation) -> Bool {
        guard isNotchMode, isVisible, heldOpenForStudio, !expanded else { return false }
        finishLanding()
        let made = TouchBarController.shared.carriedItem(json)
        let scale = screen?.backingScaleFactor ?? 2
        var size = NotchTile.Size(ideal: 0, minimum: 0)
        var picture: (image: CGImage?, size: NSSize, module: NotchGlassModule?)?
        if let view = made?.item?.view {
            size = NotchPiecesView.size(of: view, look: NotchLook.current.isPieces ? .current : .dials)
            picture = NotchGhost.picture(of: view, scale: scale)
        }
        if picture?.image == nil, picture?.module == nil {
            let readout = NotchReadout(symbol: made?.identity.symbol.isEmpty == false ? made!.identity.symbol : symbol, image: nil, name: name, tint: made?.identity.tint ?? .accent, kind: .action, detail: nil)
            size = NotchTile.size(of: readout, look: NotchLook.current.isPieces ? .current : .dials)
            picture = NotchGhost.picture(of: readout, size: nil, scale: scale)
        }
        let zone = (home?["zone"] as? String).flatMap(NotchPiecesView.zoneNames.firstIndex) ?? 1
        let place = CarryTarget.place(zone: zone, before: home?["beforeId"] as? String, pairs: size.isMini ? home?["pairId"] as? String : nil)
        let ghost = NotchGhost(image: picture?.image, size: picture!.size, module: picture?.module, from: nil, pointer: mouse, over: self)
        outlineClears(ghost)
        carry = Carry(id: id, ghost: ghost, size: size, home: place, origin: nil, groups: groups)
        carry?.pairs = isShowingPieces ? pieces.pairs : []
        carry?.target = nil
        startEdgeScroll()
        showCarryTarget()
        moveCarry(to: mouse)
        return true
    }

    private func pickUp(_ drag: DirectNotchDrag) {
        finishLanding()
        guard let view = TouchBarController.shared.itemView(forStudioId: drag.studioId), view.window === self,
              let picture = NotchGhost.picture(of: view, scale: backingScaleFactor) else { return }
        let frame = convertToScreen(view.convert(view.bounds, to: nil))
        let ghost = NotchGhost(image: picture.image, size: picture.size, module: picture.module, from: frame, pointer: drag.startScreenPoint, over: self)
        outlineClears(ghost)
        let size = NotchPiecesView.size(of: view, look: NotchLook.current)
        var origin: CarryTarget?
        let pairs = isShowingPieces ? pieces.pairs : []
        if isShowingPieces {
            let full = size.isMini ? pieces.plannedFrame(of: drag.studioId).map { $0.height > NotchTile.miniHeight } : nil
            let partner = pairs.first { $0.contains(drag.studioId) }?.first { $0 != drag.studioId }
            origin = pieces.place(of: drag.studioId).map { .place(zone: $0.zone, before: $0.before, tall: full, pairs: partner) }
        } else { origin = .classic(zone: "", index: 0, count: 0, fraction: 0) }
        var groups = TouchBarController.shared.groupStudioIds
        // A group stays on the notch itself.
        if groups.contains(drag.studioId) { groups = [] }
        hideTileLabel()
        selectionRing?.removeFromSuperview()
        selectionRing = nil
        carry = Carry(id: drag.studioId, ghost: ghost, size: size, home: nil, origin: origin, start: frame, groups: groups)
        carry?.pairs = pairs
        carry?.target = origin
        carry?.escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, self?.isCarrying == true else { return event }
            self?.cancelCarryForEscape()
            return nil
        }
        startEdgeScroll()
        if isShowingPieces { pieces.liftedID = drag.studioId } else { view.alphaValue = 0.25 }
        showCarryTarget()
    }

    /// Keeps a crowded piece moving while a widget is held near one of its ends.
    private func startEdgeScroll() {
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            guard let self, self.isShowingPieces, self.isCarrying, let mouse = self.carry?.pointer else { return }
            if self.pieces.scrollAlong(self.piecesPoint(mouse)) { self.moveCarry(to: mouse) }
        }
        RunLoop.main.add(timer, forMode: .common)
        carry?.edgeTimer = timer
    }

    func moveCarry(to mouse: NSPoint) {
        guard let carry, !carry.isLanding else { return }
        carry.pointer = mouse
        cancelAutoCollapseTimers()
        updatePassThrough(at: mouse)
        let next = isShowingPieces ? piecesTarget(for: carry, at: mouse) : classicTarget(for: carry, at: mouse)
        if next != carry.target {
            carry.target = next
            showCarryTarget()
            // The same small tap the system gives when something lines up.
            if next != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        let rest = carryRest(carry)
        // Held over its spot it lets the outline show through.
        if case .place = carry.target { carry.ghost.isSeeThrough = rest == nil } else { carry.ghost.isSeeThrough = false }
        if let rest { carry.ghost.snap(to: rest) } else { carry.ghost.follow(mouse) }
        if isShowingPieces { pieces.showOutline() }
        if carry.home == nil { (next == nil ? NSCursor.disappearingItem : .closedHand).set() }
    }

    /// Where the notch holds the widget while the mouse is still down.
    private func carryRest(_ carry: Carry) -> NSRect? {
        guard isShowingPieces else { return nil }
        switch carry.target {
        // Only a new widget on its way in jumps to its place. Over the pieces it stays in hand.
        case .place: return carry.home == nil || carry.isFree ? nil : pieces.gapFrame.map(screenRect)
        default: return nil
        }
    }

    private func screenRect(_ rect: NSRect) -> NSRect { convertToScreen(pieces.convert(rect, to: nil)) }

    private func piecesTarget(for carry: Carry, at mouse: NSPoint) -> CarryTarget? {
        guard let screen = validActiveScreen() else { return nil }
        let geometry = NotchGeometry.current(for: screen)
        let area = Self.piecesFrame(for: geometry, preferred: preferredWidth, attached: resolvedNotchVisualStyle(for: geometry) == .attachedNotch)
        // A new widget is drawn in from a little further away than one has to be thrown.
        let pull: CGFloat = carry.home == nil ? 36 : 56
        guard mouse.y >= area.minY - pull, mouse.y <= screen.frame.maxY + 4, mouse.x >= area.minX - 18, mouse.x <= area.maxX + 18 else { return nil }
        let point = piecesPoint(mouse)
        if let group = pieces.group(at: point, among: carry.groups) { return .group(group) }
        if let home = carry.home {
            // Easy to enter and harder to leave, so the edge does not flicker.
            carry.isFree = pieces.isOver(point, margin: carry.isFree ? 18 : 4)
            if !carry.isFree {
                carry.band = nil
                return home
            }
        }
        if carry.size.isMini {
            // The widget's own middle counts, wherever on it the pointer took hold.
            let band = pieces.band(of: piecesPoint(NSPoint(x: mouse.x, y: mouse.y + carry.ghost.grip.height)).y)
            // Making room moves the neighbors, so a choice stands while the widget is over its place.
            if band == carry.band, case .place? = carry.target, pieces.isOverGap(point) { return carry.target }
            carry.band = band
            return pieces.shortInsertion(at: point, band: band, keeping: carry.pairs)
                .map { .place(zone: $0.zone, before: $0.before, tall: band == 0, pairs: $0.partner, out: $0.out) }
        }
        return pieces.insertion(at: point).map { .place(zone: $0.zone, before: $0.before) }
    }

    /// The widgets that keep a whole place if it is dropped where it is now.
    private func marks(for carry: Carry) -> [String] {
        if case let .place(zone, before, tall, pairs, out)? = carry.target {
            return pieces.marks(carrying: carry.id, isShort: carry.size.isMini && tall != true,
                                to: (zone, before, pairs, out), keeping: carry.pairs)
        }
        return pieces.marks(carrying: carry.id, isShort: carry.size.isMini, to: nil, keeping: carry.pairs)
    }

    private func showCarryTarget() {
        guard let carry, isShowingPieces else { return }
        var group: String?
        pieces.outlinesGap = false
        switch carry.target {
        case let .place(zone, before, tall, pairs, out):
            let marks = marks(for: carry)
            var size = carry.size
            if tall == true || marks.contains(carry.id) { size.isMini = false }
            pieces.keeping = Set(marks)
            pieces.gap = .init(zone: zone, index: pieces.index(before: before, in: zone), size: size, partner: pairs, out: out)
            pieces.outlinesGap = true
        // The row holds still over a group, so the group stays under the pointer.
        case let .group(id): group = id
        default:
            pieces.keeping = Set(marks(for: carry))
            pieces.gap = nil
        }
        carry.ghost.isSmall = group != nil
        layoutPieces()
        if carry.home != nil && !carry.isFree { pieces.revealGap() }
        pieces.showOutline()
        pieces.outline(group)
        var welcome: Int?
        if group == nil, case let .place(zone, _, _, _, _) = carry.target ?? carry.home { welcome = zone }
        pieces.welcome(welcome)
    }

    /// What the last drop on the notch asks of Studio.
    private(set) var droppedPayload: [String: Any]?

    /// The release belongs to Studio's window even when it happens over the notch.
    func putDown(release: NSEvent) -> CarryTarget? {
        putDown(at: release.window?.convertPoint(toScreen: release.locationInWindow) ?? NSEvent.mouseLocation)
    }

    /// Nil means it was let go somewhere other than the notch.
    func putDown(at mouse: NSPoint) -> CarryTarget? {
        // Let go without moving, it goes exactly where it is shown.
        if carry?.pointer != mouse { moveCarry(to: mouse) }
        guard let carry, !carry.isLanding else { return nil }
        carry.stopListening()
        carry.isLanding = true
        droppedPayload = carry.target?.payload
        if isShowingPieces, !NotchGlass.isOn, carry.target != nil {
            droppedPayload?["alone"] = marks(for: carry)
        }
        pieces.outlinesGap = false
        pieces.showOutline()
        dropGlow?.removeFromSuperview()
        dropGlow = nil
        pieces.welcome(nil)
        pieces.outline(nil)
        switch carry.target {
        case nil: carry.ghost.leave()
        case let .group(id): carry.ghost.leave(into: isShowingPieces ? pieces.plannedFrame(of: id).map { screenRect($0.insetBy(dx: $0.width * 0.3, dy: $0.height * 0.3)) } : nil)
        case .classic: carry.ghost.leave()
        case .place: break
        }
        if carry.target == nil && carry.home != nil || carry.target != nil && carry.target == carry.origin {
            finishLanding()
        } else {
            // The gap stays open for the layout Studio is about to send. If it never does, all goes back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak carry] in
                if let carry, self?.carry === carry { self?.finishLanding() }
            }
        }
        return carry.target
    }

    func cancelCarry() {
        guard let carry, !carry.isLanding else { return }
        carry.target = carry.origin
        carry.isLanding = true
        carry.stopListening()
        NSCursor.arrow.set()
        if carry.home != nil { carry.ghost.leave() }
        finishLanding()
    }

    /// The layout has its widget now, or is not getting one. Closes the gap either way.
    private func finishLanding() {
        guard let carry else { return }
        self.carry = nil
        carry.stopListening()
        dropGlow?.removeFromSuperview()
        dropGlow = nil
        TouchBarController.shared.itemView(forStudioId: carry.id)?.alphaValue = 1
        pieces.gap = nil
        pieces.keeping = nil
        pieces.liftedID = nil
        pieces.outlinesGap = false
        pieces.showOutline()
        pieces.carried = nil
        pieces.welcome(nil)
        pieces.outline(nil)
        guard isShowingPieces else { return }
        var lands = false
        switch carry.target {
        case .place: lands = true
        default: break
        }
        pieces.arrivingID = lands ? carry.id : nil
        layoutPieces()
        guard lands else { return }
        pieces.revealTile(carry.id)
        guard let frame = pieces.plannedFrame(of: carry.id) else {
            pieces.arrivingID = nil
            carry.ghost.leave()
            return
        }
        landing = carry.ghost
        let arrive = { [weak self, weak ghost = carry.ghost] in
            guard let self, let ghost, self.landing === ghost else { return }
            self.landing = nil
            self.pieces.arrive()
            ghost.fade()
        }
        carry.ghost.land(on: screenRect(frame), then: arrive)
        // The widget must never stay invisible, even if the screen went to sleep on the way.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: arrive)
    }
    /// The outline of the empty spot stays out from under the module in hand.
    private func outlineClears(_ ghost: NotchGhost) {
        ghost.onMoved = { [weak self] rect in
            guard let self else { return }
            self.pieces.carried = rect.map { self.pieces.convert(self.convertFromScreen($0), from: nil) }
        }
    }

    private var landing: NotchGhost? {
        didSet {
            // A second widget can be on its way before the first has settled.
            guard let oldValue, landing != nil, oldValue !== landing else { return }
            oldValue.fade()
        }
    }

#if STUDIO_SELF_TEST
    /// The carried widget is in a window of its own, so pictures of a carry add it.
    func drawCarried(in context: CGContext) { carry?.ghost.draw(in: context, over: self) }
#endif

    /// The middle of a tile, on the screen.
    func tileCenter(_ studioId: String) -> NSPoint? {
        if isShowingPieces { return pieces.plannedFrame(of: studioId).map { screenRect($0) }.map { NSPoint(x: $0.midX, y: $0.midY) } }
        guard let view = TouchBarController.shared.itemView(forStudioId: studioId), view.window === self else { return nil }
        let frame = convertToScreen(view.convert(view.bounds, to: nil))
        return NSPoint(x: frame.midX, y: frame.midY)
    }
    /// Classic as a floating bar has no room beside it.
    var hasSides: Bool {
        usesPieces || validActiveScreen().map { resolvedNotchVisualStyle(for: NotchGeometry.current(for: $0)) == .attachedNotch } ?? false
    }
    /// What Studio needs to know about the columns. Classic has none.
    var columns: [String: Any]? {
        // Liquid Glass has no half heights, so it says nothing about the marks of the other looks.
        isShowingPieces && !NotchGlass.isOn ? ["tiles": pieces.shortTiles, "pairs": pieces.pairs] : nil
    }
    /// How much wider the widgets are than the notch can show at once.
    var excessWidth: CGFloat { isShowingPieces ? pieces.excess : 0 }

    // MARK: Classic

    var overflowingWings: [String] {
        // Pieces scroll, so nothing in them is ever out of reach.
        if isShowingPieces { return [] }
        return [("left", leftWingContainer), ("right", rightWingContainer)].compactMap { side, wing in
            guard !wing.isHidden else { return nil }
            return wing.subviews.contains { $0.frame.maxX > wing.bounds.width + 0.5 } ? side : nil
        }
    }

    static func editorDestination(point: NSPoint, left: NSRect?, right: NSRect?, bar: NSRect) -> String? {
        if let left, left.contains(point) { return "leftWing" }
        if let right, right.contains(point) { return "rightWing" }
        return bar.contains(point) ? "bar" : nil
    }

    static func wingInsertion(at x: CGFloat, frames: [NSRect]) -> (index: Int, caret: CGFloat) {
        let index = frames.prefix { $0.midX <= x }.count
        if index == 0 { return (0, frames.first?.minX ?? x) }
        if index == frames.count { return (index, frames[index - 1].maxX) }
        return (index, (frames[index - 1].maxX + frames[index].minX) / 2)
    }

    private func classicTarget(for carry: Carry, at mouse: NSPoint) -> CarryTarget? {
        guard isVisible, let screen = validActiveScreen() ?? NotchGeometry.activeScreen() else { return nil }
        // Let go over itself, it stays.
        if let start = carry.start, start.contains(mouse) {
            dropGlow?.isHidden = true
            return carry.origin
        }
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
        let bounds = Self.notchExpandedFrame(for: geo, preferred: preferredWidth, style: style)
        guard mouse.y >= bounds.minY - 36, mouse.y <= screen.frame.maxY + 4, mouse.x >= bounds.minX - 18, mouse.x <= bounds.maxX + 18 else {
            dropGlow?.isHidden = true
            return nil
        }
        if !isNotchOpen || activeNotchScreen != screen {
            activeNotchScreen = screen
            expandNotch(animated: false)
        }
        let point = contentContainer.convert(convertPoint(fromScreen: mouse), from: nil)
        for id in carry.groups {
            guard let view = TouchBarController.shared.itemView(forStudioId: id), view.window === self else { continue }
            let frame = contentContainer.convert(view.bounds, from: view)
            guard frame.insetBy(dx: frame.width * 0.15, dy: -6).contains(point) else { continue }
            showDropGlow(over: frame, caret: nil)
            return .group(id)
        }
        guard let face = (host ?? row)?.frame, face.width > 0 else { return nil }
        let barRect = NSRect(x: face.minX, y: 0, width: face.width, height: 48)
        let left = leftWingContainer.frame.insetBy(dx: -5, dy: -6)
        let right = rightWingContainer.frame.insetBy(dx: -5, dy: -6)
        var hovered = Self.editorDestination(point: point,
            left: leftWingContainer.isHidden ? nil : left,
            right: rightWingContainer.isHidden ? nil : right, bar: barRect)
        if case let .place(home, _, _, _, _)? = carry.home {
            hovered = NotchPiecesView.zoneNames[home]
            if home == 0 && leftWingContainer.isHidden || home == 2 && rightWingContainer.isHidden { hovered = "bar" }
        }
        guard let zone = hovered else { dropGlow?.isHidden = true; return nil }
        let wing = zone == "leftWing" ? leftWingContainer : rightWingContainer
        let target = zone == "bar" ? face : wing.frame
        let localX = min(target.width, max(0, point.x - target.minX))
        if carry.home != nil {
            showDropGlow(over: target, caret: nil)
            return zone == "bar" ? .place(zone: 1, before: nil) : carry.home
        }
        if zone == "bar" {
            // Classic's bar has three parts, and a widget joins one of them.
            let part = min(2, floor(localX / max(1, target.width) * 3))
            showDropGlow(over: NSRect(x: target.minX + part * target.width / 3, y: target.minY, width: target.width / 3, height: target.height), caret: nil)
            return .classic(zone: zone, index: 0, count: -1, fraction: Double(localX / max(1, target.width)))
        }
        let frames = wing.subviews.map(\.frame).sorted { $0.minX < $1.minX }
        let placement = Self.wingInsertion(at: localX, frames: frames)
        showDropGlow(over: target, caret: placement.caret)
        return .classic(zone: zone, index: placement.index, count: frames.count, fraction: Double(localX / max(1, target.width)))
    }

    private func showDropGlow(over target: NSRect, caret: CGFloat?) {
        let glow = dropGlow ?? NSView()
        if dropGlow == nil {
            glow.wantsLayer = true
            glow.layer?.borderWidth = 1.5
            glow.layer?.cornerCurve = .continuous
            contentContainer.addSubview(glow, positioned: .above, relativeTo: nil)
            dropCaret.wantsLayer = true
            dropCaret.layer?.cornerRadius = 1.5
            glow.addSubview(dropCaret)
            dropGlow = glow
        }
        let color = NotchPalette.current.rim
        glow.isHidden = false
        glow.frame = target.insetBy(dx: -3, dy: -3)
        glow.layer?.cornerRadius = min(min(NotchPopoverStyle.controlRadius, target.height / 2) + 3, glow.frame.height / 2)
        glow.layer?.borderColor = color.cgColor
        glow.layer?.backgroundColor = color.withAlphaComponent(0.15).cgColor
        dropCaret.isHidden = caret == nil
        dropCaret.layer?.backgroundColor = color.cgColor
        if let caret { dropCaret.frame = NSRect(x: min(target.width, max(0, caret)) + 1.5, y: 3, width: 3, height: target.height) }
    }

    func setStudioKeepOpen(_ active: Bool, screen: NSScreen? = nil) {
        if active {
            guard isNotchMode, AppSettings.simulatorEnabled, AppSettings.touchBarEnabled else { return }
            heldOpenForStudio = true
            trackingButton = nil
            // The File Shelf tray would cover the widgets.
            if wantsTray { closeShelfTray() }
            cancelAutoCollapseTimers()
            let targetScreen = screen ?? activeNotchScreen ?? NotchGeometry.activeScreen()
            if !isNotchOpen || (targetScreen != nil && activeNotchScreen != targetScreen) {
                activeNotchScreen = targetScreen
                expandNotch(animated: true, byHotkey: false)
            }
        } else {
            let wasHeld = heldOpenForStudio
            heldOpenForStudio = false
            isLookOnly = false
            previewOnlyUntil = nil
            directDrag = nil
            cancelCarry()
            highlightStudioSelection(nil)
            NSCursor.arrow.set()
            if wasHeld && isNotchMode && isNotchOpen && !isPinned {
                if !hasOpenPopover {
                    collapseNotch(animated: true)
                } else {
                    reevaluateAutoCollapse(for: NSEvent.mouseLocation)
                }
            }
        }
    }

    func refreshStudioOpenLayout() {
        guard isNotchMode else { return }
        if !isNotchOpen {
            activeNotchScreen = activeNotchScreen ?? NotchGeometry.activeScreen()
            expandNotch(animated: false, byHotkey: false)
        }
        if carry?.isLanding == true { finishLanding() } else if carry != nil { showCarryTarget() } else { layoutPieces() }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.highlightStudioSelection(self.selectedStudioId)
        }
    }

    private func firstCustomButtonItem(in view: NSView) -> CustomButtonTouchBarItem? {
        if let button = view as? CustomHeightButton,
           let item = (button.cell as? CustomButtonCell)?.parentItem {
            return item
        }
        for child in view.subviews {
            if let item = firstCustomButtonItem(in: child) {
                return item
            }
        }
        return nil
    }

    func highlightStudioSelection(_ studioId: String?) {
        selectedStudioId = studioId
        selectedNotchItem?.isNotchSelected = false
        selectedNotchItem = nil
        selectionRing?.removeFromSuperview()
        selectionRing = nil
        guard heldOpenForStudio, let studioId,
              let targetView = TouchBarController.shared.itemView(forStudioId: studioId),
              targetView.window === self else { return }
        if let item = firstCustomButtonItem(in: targetView) {
            item.isNotchSelected = true
            selectedNotchItem = item
        }
        if isShowingPieces {
            pieces.reveal(targetView)
            // Tiles draw their own outline. Docks and sliders get one here.
            guard !NotchPiecesView.fillsTile(targetView) || !(targetView is CustomHeightButton),
                  let parent = targetView.superview else { return }
            let ring = NotchSelectionRing(frame: targetView.frame.insetBy(dx: 0, dy: 0))
            parent.superview?.addSubview(ring, positioned: .above, relativeTo: parent)
            ring.frame = parent.superview?.convert(targetView.bounds, from: targetView) ?? targetView.frame
            // On glass the ring stands clear outside the module.
            if NotchGlass.isOn { ring.frame = ring.frame.insetBy(dx: -4, dy: -4) }
            selectionRing = ring
            return
        }
        let rectInContent = contentContainer.convert(targetView.bounds, from: targetView)
        guard rectInContent.width > 2, rectInContent.height > 2 else { return }
        let ringFrame = rectInContent.insetBy(dx: -2, dy: -2)
        let innerRadius = min(NotchPopoverStyle.controlRadius, rectInContent.height / 2)
        let ring = NSView(frame: ringFrame)
        ring.wantsLayer = true
        ring.layer?.cornerRadius = min(innerRadius + 2, ringFrame.height / 2)
        ring.layer?.cornerCurve = .continuous
        ring.layer?.borderWidth = 1.5
        ring.layer?.borderColor = NotchPalette.current.rim.cgColor
        ring.layer?.backgroundColor = NotchPalette.current.rim.withAlphaComponent(0.14).cgColor
        contentContainer.addSubview(ring, positioned: .above, relativeTo: nil)
        selectionRing = ring
    }

    private func studioHit(atWindowPoint point: NSPoint) -> (studioId: String, zone: String, rootView: NSView)? {
        if let hitView = surface.hitTest(point),
           let info = TouchBarController.shared.studioIdentity(for: hitView) {
            return info
        }
        // Fallback: geometric check across item views (covers borderless/container views)
        for item in leftWingItems + rightWingItems + Array(TouchBarController.shared.items.values) {
            guard let view = item.view, view.window === self else { continue }
            let local = view.convert(point, from: nil)
            if view.bounds.insetBy(dx: -2, dy: -2).contains(local),
               let info = TouchBarController.shared.studioIdentity(for: view) {
                return info
            }
        }
        return nil
    }

    /// VoiceOver presses skip `sendEvent`, so widgets ask here first. While Studio
    /// is showing an edit, a press selects the widget there and never runs it.
    func selectsInsteadOfActing(_ view: NSView) -> Bool {
        guard isPreviewOnlyMode else { return false }
        if heldOpenForStudio, !isLookOnly, let hit = TouchBarController.shared.studioIdentity(for: view) {
            highlightStudioSelection(hit.studioId)
            onStudioNotchEvent?(["type": "select", "studioId": hit.studioId])
        }
        return true
    }

    func expandedNotchBottomY(for screen: NSScreen) -> CGFloat {
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
        if usesPieces { return Self.piecesFrame(for: geo, preferred: preferredWidth, attached: style == .attachedNotch).minY }
        return Self.notchExpandedFrame(for: geo, preferred: preferredWidth, style: style).minY
    }

    func revealEditorPreview(animated: Bool = false) {
        guard isNotchMode else { return }
        previewOnlyUntil = Date().addingTimeInterval(3.1)
        trackingButton = nil
        activeNotchScreen = NotchGeometry.activeScreen()
        expandNotch(animated: animated)
        if !heldOpenForStudio {
            scheduleAutoCollapse(delay: 3)
        }
    }

    static func matchesFullScreenWindowRect(
        _ winRect: CGRect,
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        primaryHeight: CGFloat
    ) -> Bool {
        let fullCGFrame = CGRect(
            x: screenFrame.minX,
            y: primaryHeight - screenFrame.maxY,
            width: screenFrame.width,
            height: screenFrame.height
        )
        func matches(_ target: CGRect) -> Bool {
            guard target.width > 0, target.height > 0 else { return false }
            let exactMatch =
                abs(winRect.minX - target.minX) <= 4 &&
                abs(winRect.minY - target.minY) <= 4 &&
                abs(winRect.width - target.width) <= 4 &&
                abs(winRect.height - target.height) <= 4
            if exactMatch { return true }
            let intersection = winRect.intersection(target)
            guard !intersection.isNull,
                  abs(intersection.width - target.width) <= 4,
                  abs(intersection.height - target.height) <= 4 else { return false }
            return (intersection.width * intersection.height) >= (target.width * target.height * 0.98)
        }
        if matches(fullCGFrame) { return true }
        if safeAreaTop > 0 {
            let belowNotchCGFrame = CGRect(
                x: screenFrame.minX,
                y: primaryHeight - screenFrame.maxY + safeAreaTop,
                width: screenFrame.width,
                height: max(0, screenFrame.height - safeAreaTop)
            )
            if matches(belowNotchCGFrame) { return true }
        }
        return false
    }

    /// Whether Finder's desktop is on this screen. It never is behind a full screen app.
    static func showsDesktop(_ windows: [[String: Any]], on screenFrame: CGRect, primaryHeight: CGFloat) -> Bool {
        let center = CGPoint(x: screenFrame.midX, y: primaryHeight - screenFrame.midY)
        return windows.contains { info in
            info[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.desktopIconWindow)) &&
                (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(center) == true
        }
    }

    static func isFullScreenActive(on screen: NSScreen) -> Bool {
        guard !NSApp.isActive else { return false }
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        // An ordinary window can fill all the room under the menu bar too, but the desktop is still behind that one.
        let safeAreaTop = showsDesktop(windowList, on: screen.frame, primaryHeight: primaryHeight) ? 0 : screen.safeAreaInsets.top
        let maxLayer = Int(CGWindowLevelForKey(.screenSaverWindow))
        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == frontPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer >= 0, layer <= maxLayer,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let winRect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            if matchesFullScreenWindowRect(winRect, screenFrame: screen.frame, safeAreaTop: safeAreaTop, primaryHeight: primaryHeight) {
                return true
            }
        }
        return false
    }

    static func isNewFileDrag(
        pasteboardChangeCount: Int,
        lastObservedChangeCount: Int,
        hasFileTypes: Bool,
        pressedMouseButtons: Int
    ) -> Bool {
        pressedMouseButtons != 0 && hasFileTypes && pasteboardChangeCount != lastObservedChangeCount
    }

    private static let shelfDragTypes: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff, .URL]

    private func isCurrentFileDragActive() -> Bool {
        let dragPB = dragPasteboard()
        let count = dragPB.changeCount
        let hasFileTypes = dragPB.availableType(from: Self.shelfDragTypes) != nil
        let pressed = pressedMouseButtons()
        if let activeCount = activeFileDragChangeCount, activeCount == count, pressed != 0, hasFileTypes {
            return true
        }
        return Self.isNewFileDrag(
            pasteboardChangeCount: count,
            lastObservedChangeCount: lastObservedDragChangeCount,
            hasFileTypes: hasFileTypes,
            pressedMouseButtons: pressed
        )
    }

    func handleLeftMouseUp() {
        lastObservedDragChangeCount = dragPasteboard().changeCount
        activeFileDragChangeCount = nil
        setShelfDragHighlights(false)
        if let press = trayPress {
            trayPress = nil
            let mouse = pointerLocation()
            // Let go where it was pressed with nothing dragged: a click elsewhere, which puts the File Shelf away.
            if press.dragCount == lastObservedDragChangeCount, hypot(mouse.x - press.point.x, mouse.y - press.point.y) < 4,
               isFileTrayOpen, !isPinned, !heldOpenForStudio, !shouldKeepOpenForApproval {
                collapseNotch(animated: true)
                return
            }
        }
        if isNotchMode && isNotchOpen {
            reevaluateAutoCollapse(for: pointerLocation())
        }
    }

    private func setShelfDragHighlights(_ active: Bool) {
        guard isShelfDragHighlighted != active else { return }
        isShelfDragHighlighted = active
        for item in leftWingItems + rightWingItems + Array(TouchBarController.shared.items.values) {
            if let shelfItem = item as? NotchFileShelfBarItem {
                shelfItem.shelfView.setDragHighlight(active)
            }
        }
    }

    // Never arm hover-open while a mouse button is held down (for example,
    // dragging a window titlebar to the top edge to tile/maximize it).
    static func shouldAllowNotchHover(eventType: NSEvent.EventType, pressedMouseButtons: Int) -> Bool {
        eventType == .mouseMoved && pressedMouseButtons == 0
    }

    func handlePointerEvent(_ type: NSEvent.EventType, at mouse: NSPoint) {
        if isCarrying {
            // A widget from Studio's drawer. One off the notch is moved by the notch's own events.
            if type == .leftMouseDragged, directDrag == nil { moveCarry(to: mouse) }
            return
        }
        if type == .mouseMoved || pressedMouseButtons() == 0 {
            if activeFileDragChangeCount != nil {
                lastObservedDragChangeCount = dragPasteboard().changeCount
                activeFileDragChangeCount = nil
            }
            setShelfDragHighlights(false)
        }
        if type == .leftMouseDragged,
           isNotchMode,
           AppSettings.simulatorEnabled,
           AppSettings.touchBarEnabled,
           let screen = NotchGeometry.activeScreen(at: mouse) {
            let geo = NotchGeometry.current(for: screen)
            let hotWidth = geo.notchWidth + 64
            let hotzone = NSRect(
                x: floor(screen.frame.midX - hotWidth / 2),
                y: screen.frame.maxY - 56,
                width: hotWidth,
                height: 60
            )
            // A closed notch only minds a drag that reaches it, and doesn't look at what is dragged before then.
            guard isNotchOpen || hotzone.contains(mouse), isCurrentFileDragActive() else {
                return handleDragOrMove(type, at: mouse)
            }
            if !isNotchOpen, hotzone.contains(mouse) {
                if AppSettings.simulatorHideInFullScreen && !heldOpenForStudio && !isPinned && Self.isFullScreenActive(on: screen) {
                    return
                }
                let count = dragPasteboard().changeCount
                activeFileDragChangeCount = count
                lastObservedDragChangeCount = count
                activeNotchScreen = screen
                wantsTray = usesPieces && layoutTakesFiles
                expandNotch(animated: true, byHotkey: false)
                setShelfDragHighlights(true)
                return
            } else if isNotchOpen {
                if isShowingPieces, pieces.mode == .open, layoutTakesFiles, !heldOpenForStudio, isPointerInsideExpandedNotch(mouse) {
                    openShelfTray()
                }
                setShelfDragHighlights(true)
            }
        }
        handleDragOrMove(type, at: mouse)
    }

    /// What a move or a drag means once it is known to carry no file to the notch.
    private func handleDragOrMove(_ type: NSEvent.EventType, at mouse: NSPoint) {
        if !isNotchOpen && !Self.shouldAllowNotchHover(eventType: type, pressedMouseButtons: pressedMouseButtons()) {
            previousPointer = mouse
            if isMouseInHotzone {
                isMouseInHotzone = false
                hoverOpenTimer?.invalidate()
                hoverOpenTimer = nil
                surface.setDwellAccentVisible(false, in: surface.currentShapeRect)
            }
            return
        }
        handlePointerLocation(mouse)
    }

    private func handlePointerLocation(_ mouse: NSPoint) {
        guard isNotchMode, AppSettings.simulatorEnabled, AppSettings.touchBarEnabled else { return }
        if isNotchOpen {
            updatePassThrough(at: mouse)
            reevaluateAutoCollapse(for: mouse)
            return
        }

        // Keep sampling after side entry so lingering or moving within the
        // menu bar never arms the dwell timer. Exit below to try again.
        defer { previousPointer = mouse }
        guard AppSettings.simulatorTrigger == "hover",
              let screen = NotchGeometry.activeScreen(at: mouse) else { return }
        let geo = NotchGeometry.current(for: screen)
        let hotzone = Self.notchHotzoneFrame(for: geo)
        let inHotzone = hotzone.contains(mouse)

        if inHotzone && !isMouseInHotzone {
            // Where the pointer was only counts if the sensor saw it there. One that arrives from
            // further off in a single flick is taken to have come from below, and the pause below
            // still sorts out a sweep.
            if let previousPointer, Self.notchSensorFrame(for: geo).contains(previousPointer) {
                guard screen.frame.contains(previousPointer),
                      Self.enteredFromBelow(hotzone, from: previousPointer, to: mouse) else { return }
            }
            if AppSettings.simulatorHideInFullScreen && !heldOpenForStudio && !isPinned && Self.isFullScreenActive(on: screen) {
                return
            }
            isMouseInHotzone = true
            activeNotchScreen = screen
            let style = resolvedNotchVisualStyle(for: geo)
            let canvas = notchCanvasFrame(for: geo, style: style)
            let collapsedLocal = localRect(fromScreenRect: Self.notchCollapsedFrame(for: geo, style: style), in: canvas)
            if isShowingPieces {
                if frame != canvas { positionPanel() }
            } else if frame != canvas {
                setFrame(canvas, display: false)
                surface.setShapeRect(collapsedLocal, style: style, expanded: false, animated: false)
            }
            surface.setDwellAccentVisible(true, in: collapsedLocal)

            hoverOpenTimer?.invalidate()
            hoverOpenTimer = Timer.scheduledTimer(withTimeInterval: 0.075, repeats: false) { [weak self] _ in
                guard let self, !self.isNotchOpen else { return }
                if self.pressedMouseButtons() == 0,
                   Self.notchHotzoneFrame(for: geo).contains(self.pointerLocation()) {
                    self.expandNotch(animated: true, byHotkey: false)
                } else {
                    self.isMouseInHotzone = false
                    self.surface.setDwellAccentVisible(false, in: collapsedLocal)
                }
            }
        } else if !inHotzone && isMouseInHotzone {
            isMouseInHotzone = false
            hoverOpenTimer?.invalidate()
            hoverOpenTimer = nil
            surface.setDwellAccentVisible(false, in: surface.currentShapeRect)
        }
    }

    private func currentExpandedScreenRect() -> NSRect {
        guard let screen = validActiveScreen() else {
            return frame
        }
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
        return Self.notchExpandedFrame(for: geo, preferred: preferredWidth, style: style)
    }

    private func cancelAutoCollapseTimers() {
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = nil
        scheduledBasePolicyDelay = nil
        scheduledCollapseDeadline = nil
        hideAfterTapTimer?.invalidate()
        hideAfterTapTimer = nil
        typingRecheckTimer?.invalidate()
        typingRecheckTimer = nil
        typingRecheckDeadline = nil
        approvalRecheckTimer?.invalidate()
        approvalRecheckTimer = nil
        approvalRecheckDeadline = nil
        releaseTimer?.invalidate()
        releaseTimer = nil
    }

    private func cancelTimers() {
        hoverOpenTimer?.invalidate()
        hoverOpenTimer = nil
        cancelAutoCollapseTimers()
    }

    private func currentCollapseContext(for mouse: NSPoint) -> NotchCollapseContext {
        let now = CFAbsoluteTimeGetCurrent()
        let registry = NotchPopoverRegistry.shared
        let recentlySummonedByHotkey = summonedByHotkey && lastHotkeyExpandAt > 0 && (now - lastHotkeyExpandAt) < Self.hotkeyGraceDuration
        return NotchCollapseContext(
            isPinned: isPinned,
            heldOpenForStudio: heldOpenForStudio,
            isHoldingForApproval: shouldKeepOpenForApproval,
            isPointerInsideInteractiveSurface: isPointerInsideInteractiveSurface(mouse)
                || (isShowingPieces && pieces.isInRoomGivenUp(piecesPoint(mouse))),
            isTrackingControl: trackingButton != nil,
            isExpandedSlider: expanded,
            isActivelyTyping: registry.isActivelyTyping(now: now),
            // With the File Shelf up, any held button may be a file on its way, whatever app has it.
            isFileDragActive: isCurrentFileDragActive() || isCarrying || (isFileTrayOpen && pressedMouseButtons() != 0),
            isFileTrayOpen: isFileTrayOpen,
            activePopoverActivity: registry.longestActiveActivity ?? (hasUnregisteredVisibleChildWindow ? .quickPopover : nil),
            hasRecentFileActivity: registry.hasRecentFileActivity(now: now),
            wasSummonedByHotkeyRecently: recentlySummonedByHotkey,
            hasPendingPopover: registry.hasPendingPopover,
            explicitRevealRemaining: max(0, minimumCollapseDeadline - now)
        )
    }

    private func scheduleTypingRecheck(after delay: TimeInterval) {
        let clampedDelay = max(0.05, delay)
        let desiredDeadline = CFAbsoluteTimeGetCurrent() + clampedDelay
        if typingRecheckTimer != nil,
           let existingDeadline = typingRecheckDeadline,
           abs(existingDeadline - desiredDeadline) <= 0.05 {
            return
        }
        typingRecheckTimer?.invalidate()
        typingRecheckDeadline = desiredDeadline
        typingRecheckTimer = Timer.scheduledTimer(withTimeInterval: clampedDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.typingRecheckTimer = nil
            self.typingRecheckDeadline = nil
            guard self.isNotchMode, self.isNotchOpen else { return }
            self.reevaluateAutoCollapse(for: NSEvent.mouseLocation)
        }
    }

    private func scheduleApprovalRecheck(after delay: TimeInterval) {
        let clampedDelay = max(0.05, delay)
        let desiredDeadline = CFAbsoluteTimeGetCurrent() + clampedDelay
        if approvalRecheckTimer != nil,
           let existingDeadline = approvalRecheckDeadline,
           abs(existingDeadline - desiredDeadline) <= 0.05 {
            return
        }
        approvalRecheckTimer?.invalidate()
        approvalRecheckDeadline = desiredDeadline
        approvalRecheckTimer = Timer.scheduledTimer(withTimeInterval: clampedDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.approvalRecheckTimer = nil
            self.approvalRecheckDeadline = nil
            guard self.isNotchMode, self.isNotchOpen else { return }
            self.reevaluateAutoCollapse(for: NSEvent.mouseLocation)
        }
    }

    private func reevaluateAutoCollapse(for mouse: NSPoint) {
        guard isNotchMode, isNotchOpen else {
            cancelAutoCollapseTimers()
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        let context = currentCollapseContext(for: mouse)
        let decision = NotchCollapsePolicy.resolveBaseDelay(context)

        releaseTimer?.invalidate()
        releaseTimer = nil
        if isFileTrayOpen && pressedMouseButtons() != 0 {
            // A drag from another app can end without a release reaching Brim, so look again until it has.
            releaseTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.releaseTimer = nil
                self.reevaluateAutoCollapse(for: self.pointerLocation())
            }
        }

        let needsApprovalRecheck = !NotchApprovalHold.isActive
            && !Self.isSystemApprovalDialogActive()
            && approvalGraceUntil > now

        switch decision {
        case .hold:
            hoverCloseTimer?.invalidate()
            hoverCloseTimer = nil
            scheduledBasePolicyDelay = nil
            scheduledCollapseDeadline = nil
            hideAfterTapTimer?.invalidate()
            hideAfterTapTimer = nil
            if context.isActivelyTyping, let remaining = NotchPopoverRegistry.shared.remainingTypingHold(now: now) {
                scheduleTypingRecheck(after: remaining + 0.05)
            } else {
                typingRecheckTimer?.invalidate()
                typingRecheckTimer = nil
                typingRecheckDeadline = nil
            }
            if needsApprovalRecheck {
                scheduleApprovalRecheck(after: (approvalGraceUntil - now) + 0.05)
            } else {
                approvalRecheckTimer?.invalidate()
                approvalRecheckTimer = nil
                approvalRecheckDeadline = nil
            }
        case .collapseAfter(let baseDelay):
            typingRecheckTimer?.invalidate()
            typingRecheckTimer = nil
            typingRecheckDeadline = nil
            approvalRecheckTimer?.invalidate()
            approvalRecheckTimer = nil
            approvalRecheckDeadline = nil

            let plan = NotchCollapsePolicy.nextTimerPlan(
                now: now,
                baseDelay: baseDelay,
                minimumDeadline: minimumCollapseDeadline,
                existingDeadline: hoverCloseTimer != nil ? scheduledCollapseDeadline : nil,
                existingBaseDelay: hoverCloseTimer != nil ? scheduledBasePolicyDelay : nil
            )
            switch plan {
            case .keepExisting(let trackedBase):
                scheduledBasePolicyDelay = trackedBase
                return
            case .arm(let deadline, let trackedBase):
                armAutoCollapseTimer(delay: max(0.05, deadline - now), deadline: deadline, baseDelay: trackedBase)
            }
        }
    }

    private func armAutoCollapseTimer(delay: TimeInterval, deadline: CFAbsoluteTime, baseDelay: TimeInterval) {
        hoverCloseTimer?.invalidate()
        let clampedDelay = max(0.05, delay)
        scheduledBasePolicyDelay = baseDelay
        scheduledCollapseDeadline = deadline
        hoverCloseTimer = Timer.scheduledTimer(withTimeInterval: clampedDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.hoverCloseTimer = nil
            self.scheduledBasePolicyDelay = nil
            self.scheduledCollapseDeadline = nil
            guard self.isNotchMode, self.isNotchOpen else { return }
            let mouse = self.pointerLocation()
            let recheck = NotchCollapsePolicy.resolveBaseDelay(self.currentCollapseContext(for: mouse))
            guard case .collapseAfter(let newBaseDelay) = recheck else {
                self.reevaluateAutoCollapse(for: mouse)
                return
            }
            if newBaseDelay > baseDelay + 0.05 || CFAbsoluteTimeGetCurrent() + 0.05 < self.minimumCollapseDeadline {
                self.reevaluateAutoCollapse(for: mouse)
                return
            }
            self.collapseNotch(animated: true)
        }
    }

    private func scheduleAutoCollapse(delay: TimeInterval) {
        minimumCollapseDeadline = max(minimumCollapseDeadline, CFAbsoluteTimeGetCurrent() + delay)
        reevaluateAutoCollapse(for: NSEvent.mouseLocation)
    }

    private func canHideAfterTap() -> Bool {
        let context = currentCollapseContext(for: NSEvent.mouseLocation)
        let tapContext = NotchCollapseContext(
            isPinned: context.isPinned,
            heldOpenForStudio: context.heldOpenForStudio,
            isHoldingForApproval: context.isHoldingForApproval,
            isPointerInsideInteractiveSurface: false,
            isTrackingControl: context.isTrackingControl,
            isExpandedSlider: context.isExpandedSlider,
            isActivelyTyping: context.isActivelyTyping,
            isFileDragActive: context.isFileDragActive,
            activePopoverActivity: context.activePopoverActivity,
            hasRecentFileActivity: context.hasRecentFileActivity,
            wasSummonedByHotkeyRecently: context.wasSummonedByHotkeyRecently,
            hasPendingPopover: context.hasPendingPopover,
            explicitRevealRemaining: context.explicitRevealRemaining
        )
        guard case .collapseAfter = NotchCollapsePolicy.resolve(tapContext) else { return false }
        return context.activePopoverActivity == nil && !hasOpenPopover
    }

    private func scheduleHideAfterTap() {
        guard canHideAfterTap() else { return }
        hideAfterTapTimer?.invalidate()
        hideAfterTapTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.hideAfterTapTimer = nil
            guard self.isNotchMode, self.isNotchOpen, self.canHideAfterTap() else { return }
            self.collapseNotch(animated: true)
        }
    }

    private func handleGlobalHotkey() {
        guard AppSettings.simulatorEnabled, AppSettings.touchBarEnabled else { return }
        if !isNotchMode {
            if isVisible { orderOut(nil) } else { orderFrontRegardless() }
            return
        }
        if isNotchOpen {
            collapseNotch(animated: true)
        } else {
            activeNotchScreen = NotchGeometry.activeScreen()
            expandNotch(animated: true, byHotkey: true)
        }
    }

    // MARK: - 120fps Spring Expand & Collapse

    func expandNotch(animated: Bool, byHotkey: Bool = false) {
        guard isNotchMode else { return }
        guard let screen = validActiveScreen() else { return }
        if !byHotkey && AppSettings.simulatorHideInFullScreen && !heldOpenForStudio && !isPinned && Self.isFullScreenActive(on: screen) {
            return
        }
        cancelTimers()
        minimumCollapseDeadline = 0
        isMouseInHotzone = false
        let shouldGreet = animated && !isNotchOpen
        isNotchOpen = true
        summonedByHotkey = byHotkey
        lastHotkeyExpandAt = byHotkey ? CFAbsoluteTimeGetCurrent() : 0

        activeNotchScreen = screen
        let geometry = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geometry)

        if usesPieces {
            presentPieces(geometry, style: style, animated: animated, greets: shouldGreet)
            if byHotkey { reevaluateAutoCollapse(for: NSEvent.mouseLocation) }
            return
        }

        let canvas = notchCanvasFrame(for: geometry, style: style)
        if frame != canvas {
            setFrame(canvas, display: false)
        }
        let collapsedScreen = Self.notchCollapsedFrame(for: geometry, style: style)
        let expandedScreen = Self.notchExpandedFrame(for: geometry, preferred: preferredWidth, style: style)
        let collapsedLocal = localRect(fromScreenRect: collapsedScreen, in: canvas)
        let expandedLocal = localRect(fromScreenRect: expandedScreen, in: canvas)

        surface.setDwellAccentVisible(false, in: collapsedLocal)
        if surface.currentShapeRect == .zero {
            surface.setShapeRect(collapsedLocal, style: style, expanded: false, animated: false)
        }

        ignoresMouseEvents = false
        contentContainer.isHidden = false
        layoutContents(in: expandedLocal, style: style)
        orderFrontRegardless()
        installNotchMouseMonitors()
        if shouldGreet && !leftWingContainer.isHidden {
            for case let profile as NotchProfileBarItem in leftWingItems + rightWingItems {
                profile.greet()
            }
        }

        NotificationCenter.default.post(name: Notification.Name("StudioSimulatorDidOpen"), object: self)

        if animated && Self.reducesMotion {
            fadeWithoutMovement()
        }
        surface.setShapeRect(expandedLocal, style: style, expanded: true, animated: animated && !Self.reducesMotion)

        if animated, !Self.reducesMotion, let layer = contentContainer.layer {
            layer.removeAllAnimations()
            layer.opacity = 1.0
            animateContentBlur(layer, from: 6, to: 0, duration: 0.24) { [weak self] in
                guard let self, self.isNotchOpen else { return }
                self.contentContainer.layer?.filters = nil
            }

            let opacityAnim = CABasicAnimation(keyPath: "opacity")
            opacityAnim.fromValue = 0.0
            opacityAnim.toValue = 1.0
            opacityAnim.duration = 0.16
            opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(opacityAnim, forKey: "contentFadeIn")

            // Scale symmetrically from top-center of contentContainer (not bottom-left 0,0)
            let cx = expandedLocal.width / 2
            let cy = expandedLocal.height
            var startTransform = CATransform3DIdentity
            startTransform = CATransform3DTranslate(startTransform, cx, cy, 0)
            startTransform = CATransform3DScale(startTransform, 0.92, 0.84, 1.0)
            startTransform = CATransform3DTranslate(startTransform, -cx, -cy + 12, 0)

            let transformAnim = CASpringAnimation(keyPath: "transform")
            transformAnim.fromValue = NSValue(caTransform3D: startTransform)
            transformAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            transformAnim.stiffness = 340
            transformAnim.damping = 24
            transformAnim.mass = 0.85
            transformAnim.duration = transformAnim.settlingDuration
            layer.add(transformAnim, forKey: "contentSpringIn")
        } else {
            contentContainer.layer?.removeAllAnimations()
            contentContainer.layer?.opacity = 1.0
            contentContainer.alphaValue = 1.0
        }

        if byHotkey {
            reevaluateAutoCollapse(for: NSEvent.mouseLocation)
        }
    }

    func collapseNotch(animated: Bool) {
        guard isNotchMode else { return }
        trayPress = nil
        activeFileDragChangeCount = nil
        setShelfDragHighlights(false)
        cancelTimers()
        minimumCollapseDeadline = 0
        lastObservedDragChangeCount = dragPasteboard().changeCount
        previousPointer = pointerLocation()
        isMouseInHotzone = false
        isNotchOpen = false
        previewOnlyUntil = nil
        summonedByHotkey = false
        lastHotkeyExpandAt = 0
        approvalGraceUntil = 0
        expanded = false
        ignoresMouseEvents = true
        NotchPopoverRegistry.shared.closeAllPopovers()
        NotificationCenter.default.post(name: Notification.Name("StudioSimulatorDidClose"), object: self)
        childWindows?.filter(\.isVisible).forEach { $0.close() }

        guard let screen = validActiveScreen() else { return }
        let geometry = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geometry)

        resetHoveredButtons(in: usesPieces ? pieces : contentContainer)
        if usesPieces {
            wantsTray = false
            preparePieces(for: geometry, style: style)
            pieces.setMode(.closed, animated: animated)
            return
        }

        let canvas = notchCanvasFrame(for: geometry, style: style)
        if frame != canvas {
            setFrame(canvas, display: false)
        }
        let collapsedLocal = localRect(fromScreenRect: Self.notchCollapsedFrame(for: geometry, style: style), in: canvas)
        let expandedLocal = localRect(fromScreenRect: Self.notchExpandedFrame(for: geometry, preferred: preferredWidth, style: style), in: canvas)
        surface.setDwellAccentVisible(false, in: collapsedLocal)

        if animated && Self.reducesMotion {
            fadeWithoutMovement()
        }
        if animated, !Self.reducesMotion, let layer = contentContainer.layer {
            // Content softly defocuses, fades and is drawn up into the camera housing while the
            // black glass retracts around it, so nothing is ever left floating outside the shape.
            let cx = expandedLocal.width / 2
            let cy = expandedLocal.height
            var endTransform = CATransform3DIdentity
            endTransform = CATransform3DTranslate(endTransform, cx, cy, 0)
            endTransform = CATransform3DScale(endTransform, 0.62, 0.5, 1.0)
            endTransform = CATransform3DTranslate(endTransform, -cx, -cy, 0)
            let startTransform = layer.presentation()?.transform ?? CATransform3DIdentity

            layer.removeAnimation(forKey: "contentSpringIn")
            layer.removeAnimation(forKey: "contentFadeIn")

            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, !self.isNotchOpen else { return }
                self.contentContainer.isHidden = true
                self.contentContainer.layer?.removeAllAnimations()
                self.contentContainer.layer?.transform = CATransform3DIdentity
                self.contentContainer.layer?.filters = nil
            }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
            fade.toValue = 0.0
            fade.duration = 0.2
            fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.0, 0.8, 0.6)
            layer.opacity = 0.0
            layer.add(fade, forKey: "contentFadeOut")

            let pull = CABasicAnimation(keyPath: "transform")
            pull.fromValue = NSValue(caTransform3D: startTransform)
            pull.toValue = NSValue(caTransform3D: endTransform)
            pull.duration = 0.26
            pull.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.0, 0.2, 1.0)
            pull.fillMode = .forwards
            pull.isRemovedOnCompletion = false
            layer.add(pull, forKey: "contentPullOut")

            animateContentBlur(layer, from: 0, to: 8, duration: 0.2, completion: nil)
            CATransaction.commit()

            surface.setShapeRect(collapsedLocal, style: style, expanded: false, animated: true)
        } else {
            surface.setShapeRect(collapsedLocal, style: style, expanded: false, animated: false)
            contentContainer.layer?.removeAllAnimations()
            contentContainer.layer?.filters = nil
            contentContainer.layer?.transform = CATransform3DIdentity
            contentContainer.layer?.opacity = 0.0
            contentContainer.isHidden = true
        }
    }

    private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Reduce Motion: the notch cross-fades between open and closed in place of
    /// the spring, scale and blur.
    private func fadeWithoutMovement() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.15
        surface.layer?.add(fade, forKey: "reducedMotionFade")
    }

    /// Animates a transient Gaussian blur on the content layer. The filter only exists for the
    /// duration of a transition; callers remove it afterwards so the idle notch composites nothing extra.
    private func animateContentBlur(
        _ layer: CALayer,
        from: CGFloat,
        to: CGFloat,
        duration: CFTimeInterval,
        completion: (() -> Void)?
    ) {
        guard let blur = CIFilter(name: "CIGaussianBlur") else {
            completion?()
            return
        }
        blur.setDefaults()
        blur.setValue(to, forKey: kCIInputRadiusKey)
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.filters = [blur]
        CATransaction.commit()
        let anim = CABasicAnimation(keyPath: "filters.CIGaussianBlur.inputRadius")
        anim.fromValue = from
        anim.toValue = to
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: to > from ? .easeIn : .easeOut)
        layer.add(anim, forKey: "contentBlur")
        CATransaction.commit()
    }

    private func resetHoveredButtons(in root: NSView) {
        if let btn = root as? CustomHeightButton {
            btn.cancelSimulatorInteraction()
        } else if let stripBtn = root as? SimulatorStripButton {
            stripBtn.resetHoverState()
        }
        for child in root.subviews {
            resetHoveredButtons(in: child)
        }
    }

    // MARK: - Positioning & Layout

    @objc private func screenParametersChanged() {
        guard AppSettings.simulatorEnabled, AppSettings.touchBarEnabled, row != nil else { return }
        activeNotchScreen = validActiveScreen()
        positionPanel()
        // The sensors follow the screens there are now.
        syncPointerListeners()
    }

    @objc private func positionPanel() {
        if !isNotchMode {
            guard let screen = NSScreen.screens.first else { return }
            leavePieces()
            level = .floating
            ignoresMouseEvents = false
            let frame = Self.panelFrame(in: screen.visibleFrame, preferred: preferredWidth)
            setFrame(frame, display: true)
            let local = CGRect(origin: .zero, size: frame.size)
            surface.setShapeRect(local, style: .bottomBar, expanded: true, animated: false)
            contentContainer.isHidden = false
            contentContainer.layer?.opacity = 1.0
            contentContainer.alphaValue = 1
            layoutContents(in: local, style: .bottomBar)
            return
        }

        guard let screen = validActiveScreen() else { return }
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        let geometry = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geometry)
        if usesPieces {
            preparePieces(for: geometry, style: style)
            ignoresMouseEvents = true
            if isNotchOpen {
                pieces.setMode(wantsTray ? .tray : .open, animated: false)
            } else {
                pieces.setMode(.closed, animated: false)
            }
            updatePassThrough(at: NSEvent.mouseLocation)
            return
        }
        leavePieces()
        let canvas = notchCanvasFrame(for: geometry, style: style)
        setFrame(canvas, display: true)
        let targetScreen = isNotchOpen
            ? Self.notchExpandedFrame(for: geometry, preferred: preferredWidth, style: style)
            : Self.notchCollapsedFrame(for: geometry, style: style)
        let targetLocal = localRect(fromScreenRect: targetScreen, in: canvas)
        ignoresMouseEvents = !isNotchOpen
        surface.setShapeRect(targetLocal, style: style, expanded: isNotchOpen, animated: false)
        contentContainer.isHidden = !isNotchOpen
        contentContainer.layer?.opacity = isNotchOpen ? 1.0 : 0.0
        if isNotchOpen {
            layoutContents(in: targetLocal, style: style)
        }
    }

    func layoutContents(forPanelWidth panelWidth: CGFloat) {
        let local = CGRect(x: 0, y: 0, width: panelWidth, height: max(46, frame.height))
        layoutContents(in: local, style: .bottomBar)
    }

    private func layoutContents(in targetRect: CGRect, style: NotchBackdropView.VisualStyle) {
        let horizontalInset: CGFloat = (style == .attachedNotch) ? 26 : (style == .floatingPill ? 12 : 10)
        let bottomInset: CGFloat = (style == .bottomBar) ? 8 : 12
        contentContainer.frame = targetRect

        let showWings = (style == .attachedNotch) && (!leftWingItems.isEmpty || !rightWingItems.isEmpty)
        leftWingContainer.isHidden = !showWings
        rightWingContainer.isHidden = !showWings
        deck.isHidden = style == .bottomBar
        deck.frame = contentContainer.bounds
        deck.cameraWidth = style == .attachedNotch ? (validActiveScreen().map { NotchGeometry.current(for: $0).notchWidth } ?? 204) : 0
        if !showWings {
            deck.leftSpace = targetRect.width / 2 - deck.cameraWidth / 2 - 38
            deck.rightSpace = deck.leftSpace
        }
        if showWings {
            let notchWidth = deck.cameraWidth
            let topCameraHeight = max(24, targetRect.height - 54)
            let wingHeight: CGFloat = NotchPopoverStyle.wingHeight
            let wingY = targetRect.height - topCameraHeight + (topCameraHeight - wingHeight) / 2
            let leftMinX: CGFloat = 26
            let leftMaxX = max(leftMinX, targetRect.width / 2 - notchWidth / 2 - 12)
            let rightMinX = min(targetRect.width - 26, targetRect.width / 2 + notchWidth / 2 + 12)
            let rightMaxX = max(rightMinX, targetRect.width - 26)

            leftWingContainer.frame = NSRect(x: leftMinX, y: wingY, width: max(0, leftMaxX - leftMinX), height: wingHeight)
            rightWingContainer.frame = NSRect(x: rightMinX, y: wingY, width: max(0, rightMaxX - rightMinX), height: wingHeight)

            layoutWingContainer(leftWingContainer, items: leftWingItems, alignRight: false, height: wingHeight)
            layoutWingContainer(rightWingContainer, items: rightWingItems, alignRight: true, height: wingHeight)
        }

        let width = max(1, targetRect.width - horizontalInset * 2)
        let compactStripAllowance = compact ? min(CGFloat(176), max(0, width - 1)) : 0
        let face = NSRect(x: horizontalInset, y: bottomInset, width: max(1, width - compactStripAllowance), height: NotchPopoverStyle.mainControlHeight)
        (host ?? row)?.isHidden = expanded
        if let host {
            faceWidth?.constant = face.width
            host.frame = face
            host.layoutSubtreeIfNeeded()
        } else {
            row?.frame = face
            row?.needsLayout = true
            row?.layoutSubtreeIfNeeded()
        }
        if let mainView = host ?? row {
            assignVisualRoles(in: mainView, defaultRole: .mainRowAction)
            enforceMainRowMinimums(in: row ?? mainView)
        }
        if let strip {
            if expanded {
                strip.frame = NSRect(x: horizontalInset, y: bottomInset, width: width, height: NotchPopoverStyle.mainControlHeight)
            } else {
                let gapBeforeStrip: CGFloat = compactStripAllowance > 4 ? NotchPopoverStyle.controlSpacing : 0
                let stripWidth = max(1, compactStripAllowance - gapBeforeStrip)
                let stripX = max(horizontalInset, horizontalInset + width - stripWidth)
                strip.frame = NSRect(x: stripX, y: bottomInset, width: stripWidth, height: NotchPopoverStyle.mainControlHeight)
            }
            let gap: CGFloat = expanded ? 5 : 3
            let count = max(1, strip.subviews.count)
            let step = (strip.bounds.width + gap) / CGFloat(count)
            for (index, button) in strip.subviews.enumerated() {
                let x = (CGFloat(index) * step).rounded()
                let end = (CGFloat(index + 1) * step).rounded()
                button.frame = NSRect(x: x, y: 0, width: max(1, end - x - gap), height: NotchPopoverStyle.mainControlHeight)
            }
        }
        contentContainer.layoutSubtreeIfNeeded()
        surface.layoutSubtreeIfNeeded()
    }

    // MARK: - Pieces

    private var usesPieces: Bool { isNotchMode && NotchLook.current.isPieces }
    /// Widgets draw themselves as tiles while this is on.
    var showsTiles: Bool { usesPieces }

    /// Room for the pieces and the camera above them.
    static func piecesFrame(for geometry: NotchGeometry, preferred: CGFloat, attached: Bool) -> NSRect {
        let screen = geometry.screenFrame
        // In glass the sections may run to 40 points from each side of the screen.
        let width = floor((NotchGlass.isOn ? screen.width - 80 + NotchPieceLayout.padding * 2 : min(preferred + 24, screen.width - 24)) / 2) * 2
        let top = max(24, geometry.notchHeight)
        let height = top + NotchPieceLayout.topGap(attached: attached) + NotchPieceLayout.height
        return NSRect(x: screen.midX - width / 2, y: screen.maxY - height, width: width, height: height)
    }

    static func piecesCanvasFrame(for geometry: NotchGeometry, preferred: CGFloat, attached: Bool) -> NSRect {
        let frame = piecesFrame(for: geometry, preferred: preferred, attached: attached)
        let extra = NotchPieceLayout.trayHeight - NotchPieceLayout.height + NotchPieceLayout.bottomMargin
        return NSRect(x: frame.minX - NotchPieceLayout.sideMargin, y: frame.minY - extra,
                      width: frame.width + NotchPieceLayout.sideMargin * 2, height: frame.height + extra)
    }

    private func piecesPoint(_ screenPoint: NSPoint) -> NSPoint {
        pieces.convert(convertPoint(fromScreen: screenPoint), from: nil)
    }

    private var rowViews: [NSView] {
        guard let positioned = row as? StudioPositionedView else { return [] }
        return positioned.visualOrder.map { positioned.subviews[$0] }
    }

    private var layoutTakesFiles: Bool {
        ((leftWingItems + rightWingItems).compactMap(\.view) + rowViews).contains { $0 is NotchFileShelfView || $0 is NotchAirDropView }
    }

    private func preparePieces(for geometry: NotchGeometry, style: NotchBackdropView.VisualStyle) {
        let canvas = Self.piecesCanvasFrame(for: geometry, preferred: preferredWidth, attached: style == .attachedNotch)
        if frame != canvas { setFrame(canvas, display: false) }
        isShowingPieces = true
        contentContainer.isHidden = true
        pieces.isHidden = false
        pieces.frame = surface.bounds
        pieces.metrics = .init(cameraWidth: geometry.notchWidth, menuHeight: max(24, geometry.notchHeight),
                               hasCamera: style == .attachedNotch,
                               limit: canvas.width - NotchPieceLayout.sideMargin * 2)
        pieces.emptyPieces = !heldOpenForStudio ? [] : TouchBarController.shared.previewsGroup ? [1] : [0, 1, 2]
        pieces.slides = heldOpenForStudio
        pieces.mount(left: leftWingItems, in: leftWingContainer, right: rightWingItems, in: rightWingContainer, row: row)
        // Open or closed, all there is above the pieces is the camera.
        let camera = localRect(fromScreenRect: Self.notchCollapsedFrame(for: geometry, style: style), in: canvas)
        if surface.currentShapeRect != camera || surface.visualStyle != style || surface.isNotchExpanded {
            surface.setShapeRect(camera, style: style, expanded: false, animated: false)
        }
    }

    private func layoutPieces() {
        guard isShowingPieces, let screen = validActiveScreen() else { return }
        let geometry = NotchGeometry.current(for: screen)
        preparePieces(for: geometry, style: resolvedNotchVisualStyle(for: geometry))
        pieces.layoutPieces()
    }

    /// Classic and the bottom bar take the widgets back.
    private func leavePieces() {
        guard isShowingPieces else { return }
        isShowingPieces = false
        pieces.setMode(.closed, animated: false)
        pieces.unmount()
        pieces.isHidden = true
        (row as? StudioPositionedView)?.tileFrames = nil
        for container in [leftWingContainer, rightWingContainer] { contentContainer.addSubview(container) }
        if let row, row.superview == nil || !row.isDescendant(of: contentContainer), host == nil { contentContainer.addSubview(row) }
    }

    private func presentPieces(_ geometry: NotchGeometry, style: NotchBackdropView.VisualStyle, animated: Bool, greets: Bool) {
        preparePieces(for: geometry, style: style)
        surface.setDwellAccentVisible(false, in: surface.currentShapeRect)
        orderFrontRegardless()
        installNotchMouseMonitors()
        if greets { for case let profile as NotchProfileBarItem in leftWingItems + rightWingItems { profile.greet() } }
        NotificationCenter.default.post(name: Notification.Name("StudioSimulatorDidOpen"), object: self)
        pieces.setMode(wantsTray ? .tray : .open, animated: animated)
        updatePassThrough(at: NSEvent.mouseLocation)
    }

    func openShelfTray() {
        guard isShowingPieces, isNotchOpen, !heldOpenForStudio else { return }
        wantsTray = true
        pieces.setMode(.tray, animated: true)
        reevaluateAutoCollapse(for: pointerLocation())
    }

    private func closeShelfTray() {
        wantsTray = false
        pieces.setMode(.open, animated: true)
    }

    /// Several readouts often change together, so the notch settles once for all of them.
    func readoutDidChange() {
        // A closed notch shows nothing, and opening it lays everything out afresh.
        guard isShowingPieces, isNotchOpen, !readoutPending else { return }
        readoutPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.readoutPending = false
            guard self.isShowingPieces, self.isNotchOpen, self.isVisible else { return }
            self.pieces.relayoutIfNeeded()
        }
    }

    func tileHoverChanged(_ item: CustomButtonTouchBarItem?, on button: NSView) {
        guard isShowingPieces else { return }
        guard let item else { return pieces.hideLabel() }
        var readout = item.notchReadout
        if let control = (button as? CustomHeightButton)?.litControl, case let .media(_, _, _, _, playing) = readout.kind {
            (readout.name, readout.detail) = (control.name(playing: playing), nil)
        }
        pieces.showLabel(for: readout, under: button)
    }
    func showTileLabel(for readout: NotchReadout, under view: NSView) {
        if isShowingPieces { pieces.showLabel(for: readout, under: view) }
    }
    func hideTileLabel() { pieces.hideLabel() }

    // MARK: Clicks between the pieces

    private func pointerMovedOverPieces() {
        guard isShowingPieces, isNotchOpen else { return }
        updatePassThrough(at: NSEvent.mouseLocation)
    }

    /// The window covers more than the notch. Clicks that miss the notch belong
    /// to whatever is behind it.
    private func updatePassThrough(at mouse: NSPoint) {
        guard isShowingPieces else { return }
        let takesMouse: Bool
        if trackingButton != nil || directDrag != nil || isCarrying || (isNotchOpen && activeFileDragChangeCount != nil) {
            takesMouse = true
        } else {
            takesMouse = isNotchOpen && pieces.contains(piecesPoint(mouse))
        }
        if ignoresMouseEvents == takesMouse { ignoresMouseEvents = !takesMouse }
    }

    private func assignVisualRoles(in root: NSView, defaultRole: NotchControlVisualRole) {
        if let button = root as? CustomHeightButton,
           let item = (button.cell as? CustomButtonCell)?.parentItem {
            // Keep placement role intact; CustomButtonCell gives transient isNotchSelected priority for chrome.
            if defaultRole == .mainRowAction && Self.isTelemetryDisplayItem(item) {
                item.isNotchStatusDisplay = true
                item.notchVisualRole = .statusDisplay
            } else if item.isNotchStatusDisplay && defaultRole == .mainRowAction {
                item.notchVisualRole = .statusDisplay
            } else {
                item.notchVisualRole = defaultRole
            }
            if defaultRole == .wingAction || defaultRole == .mainRowAction {
                button.lineBreakMode = .byTruncatingTail
            }
        }
        for child in root.subviews {
            assignVisualRoles(in: child, defaultRole: defaultRole)
        }
    }

    private static func isTelemetryDisplayItem(_ item: CustomButtonTouchBarItem) -> Bool {
        item is CPUBarItem
            || item is SystemMetricBarItem
            || item is SystemMonitorBarItem
            || item is BoardTemperatureBarItem
            || item is NetworkBarItem
    }

    private struct ControlWidthSpec {
        let naturalWidth: CGFloat
        let minimumWidth: CGFloat
    }

    private static func widthSpec(for view: NSView) -> ControlWidthSpec {
        var natural = view.fittingSize.width
        if !natural.isFinite || natural <= 1 { natural = view.intrinsicContentSize.width }
        if !natural.isFinite || natural <= 1 { natural = view.frame.width }
        if !natural.isFinite || natural <= 1 { natural = NotchPopoverStyle.minIconControlWidth }
        natural = ceil(natural)

        let minIcon = NotchPopoverStyle.minIconControlWidth
        if let button = view as? CustomHeightButton {
            if (button.cell as? CustomButtonCell)?.parentItem is MusicBarItem {
                return ControlWidthSpec(naturalWidth: natural, minimumWidth: min(natural, 64))
            }
            let hasTitle = button.attributedTitle.length > 0
            let hasImage = button.image != nil
            if hasTitle {
                let minText = hasImage ? CGFloat(48) : CGFloat(40)
                return ControlWidthSpec(naturalWidth: max(natural, minText), minimumWidth: min(max(natural, minText), minText))
            }
            let iconWidth = max(natural, minIcon)
            return ControlWidthSpec(naturalWidth: iconWidth, minimumWidth: minIcon)
        }
        if let button = view as? NSButton {
            let hasTitle = !button.title.isEmpty
            let minW: CGFloat = hasTitle ? 40 : minIcon
            return ControlWidthSpec(naturalWidth: max(natural, minW), minimumWidth: min(max(natural, minW), minW))
        }
        if view is NotchFileShelfView {
            return ControlWidthSpec(naturalWidth: natural, minimumWidth: min(natural, 34))
        }
        if let stack = view as? NSStackView, !stack.arrangedSubviews.isEmpty {
            let childSpecs = stack.arrangedSubviews.map { widthSpec(for: $0) }
            let spacing = stack.spacing * CGFloat(max(0, childSpecs.count - 1))
            let minSum = childSpecs.reduce(0) { $0 + $1.minimumWidth } + spacing
            return ControlWidthSpec(naturalWidth: max(natural, minSum), minimumWidth: minSum)
        }
        // Opaque custom view (no button/stack semantics) keeps its intrinsic width so overflow stays explicit.
        return ControlWidthSpec(naturalWidth: natural, minimumWidth: natural)
    }

    private func reflowWingContainers() {
        guard isNotchMode, isNotchOpen, !leftWingContainer.isHidden || !rightWingContainer.isHidden else { return }
        let wingHeight: CGFloat = NotchPopoverStyle.wingHeight
        layoutWingContainer(leftWingContainer, items: leftWingItems, alignRight: false, height: wingHeight)
        layoutWingContainer(rightWingContainer, items: rightWingItems, alignRight: true, height: wingHeight)
    }

    private func layoutWingContainer(_ container: NSView, items: [NSTouchBarItem], alignRight: Bool, height: CGFloat) {
        let views = items.compactMap(\.view).filter { $0.superview === container }
        for view in views {
            assignVisualRoles(in: view, defaultRole: .wingAction)
        }
        let spacing: CGFloat = NotchPopoverStyle.controlSpacing
        let available = max(0, container.bounds.width)
        let specs = views.map { Self.widthSpec(for: $0) }
        var widths = specs.map(\.naturalWidth)
        let totalSpacing = spacing * CGFloat(max(0, views.count - 1))
        let totalNatural = widths.reduce(0, +) + totalSpacing

        // Proportionally shrink flexible wing items down to safe minimums before allowing overflow.
        if totalNatural > available && !views.isEmpty {
            var excess = totalNatural - available
            let flex = zip(specs.map(\.naturalWidth), specs.map(\.minimumWidth)).map { max(0, $0 - $1) }
            let totalFlex = flex.reduce(0, +)
            if totalFlex > 0 {
                for i in widths.indices where flex[i] > 0 {
                    let cut = min(flex[i], floor(excess * (flex[i] / totalFlex)))
                    widths[i] -= cut
                }
                excess = (widths.reduce(0, +) + totalSpacing) - available
                if excess > 0 {
                    for i in widths.indices where excess > 0 {
                        let room = max(0, widths[i] - specs[i].minimumWidth)
                        if room > 0 {
                            let take = min(room, excess)
                            widths[i] -= take
                            excess -= take
                        }
                    }
                }
            }
        }

        let finalTotalWidth = widths.reduce(0, +) + totalSpacing
        let freeSpace = max(0, available - finalTotalWidth)
        if alignRight { deck.rightSpace = freeSpace } else { deck.leftSpace = freeSpace }
        var x: CGFloat = alignRight ? freeSpace : 0
        for (view, width) in zip(views, widths) {
            view.frame = NSRect(x: floor(x), y: 0, width: width, height: height)
            x += width + spacing
        }
    }

    /// Prevents icon-only / transport buttons (Previous, Play/Pause, Next) in the main row
    /// from collapsing into unreadable slivers while preserving saved X positions and alignment lanes.
    private func enforceMainRowMinimums(in rowView: NSView) {
        let subviews = rowView.subviews.filter { !$0.isHidden }
        guard !subviews.isEmpty, rowView.bounds.width > 0 else { return }

        // Ensure nested transport stacks keep each icon-only button >= 30pt wide.
        for subview in subviews {
            StudioPositionedView.enforceNestedIconMinimums(in: subview)
        }

        let ordered = subviews.sorted { $0.frame.minX < $1.frame.minX }
        let entries = ordered.map { view -> StudioPositionedView.MinimumWidthEntry in
            let spec = Self.widthSpec(for: view)
            let isProtectedIcon: Bool
            if let btn = view as? CustomHeightButton {
                isProtectedIcon = btn.attributedTitle.length == 0 && btn.image != nil
            } else if let stack = view as? NSStackView {
                isProtectedIcon = stack.arrangedSubviews.contains {
                    ($0 as? NSButton).map { $0.title.isEmpty && $0.image != nil } ?? false
                }
            } else {
                isProtectedIcon = false
            }
            return StudioPositionedView.MinimumWidthEntry(
                frame: view.frame,
                minimumWidth: spec.minimumWidth,
                isProtectedIcon: isProtectedIcon
            )
        }

        guard let resolved = StudioPositionedView.resolveClusterFrames(
            entries,
            availableWidth: rowView.bounds.width
        ) else { return }

        for (view, frame) in zip(ordered, resolved) {
            view.frame = frame
        }
    }

    private static func containsStandardButton(_ view: NSView) -> Bool {
        if let button = view as? NSButton, !(button is CustomHeightButton) {
            return true
        }
        return view.subviews.contains(where: containsStandardButton)
    }

    func show(_ content: NSView, keepStrip: Bool, touchBar: NSTouchBar? = nil) {
        let wasVisible = isVisible
        if row !== content || compact != keepStrip || bar !== touchBar {
            detachRow()
            bar = touchBar
            row = content
            savedTranslatesAutoresizingMask = content.translatesAutoresizingMaskIntoConstraints
            let initialWidth = max(1, preferredWidth - (keepStrip ? 176 : 0))
            let size = NSSize(width: initialWidth, height: 30)
            if let touchBar, !usesPieces, !Self.containsStandardButton(content) {
                content.translatesAutoresizingMaskIntoConstraints = false
                let widthConstraint = content.widthAnchor.constraint(equalToConstant: size.width)
                widthConstraint.priority = .init(999)
                let heightConstraint = content.heightAnchor.constraint(equalToConstant: 30)
                heightConstraint.priority = .init(999)
                widthConstraint.isActive = true
                heightConstraint.isActive = true
                faceWidth = widthConstraint
                faceHeight = heightConstraint
                if let native = StudioCreateTouchBarHost(touchBar, NSRect(origin: .zero, size: size)) {
                    if content.isDescendant(of: native) {
                        host = native
                        contentContainer.addSubview(native)
                    } else {
                        StudioDetachTouchBarHost(native)
                        widthConstraint.isActive = false
                        heightConstraint.isActive = false
                        faceWidth = nil
                        faceHeight = nil
                        content.translatesAutoresizingMaskIntoConstraints = true
                        content.autoresizingMask = []
                        content.frame = NSRect(origin: .zero, size: size)
                        contentContainer.addSubview(content)
                    }
                } else {
                    widthConstraint.isActive = false
                    heightConstraint.isActive = false
                    faceWidth = nil
                    faceHeight = nil
                    content.translatesAutoresizingMaskIntoConstraints = true
                    content.autoresizingMask = []
                    content.frame = NSRect(origin: .zero, size: size)
                    contentContainer.addSubview(content)
                }
            } else {
                content.translatesAutoresizingMaskIntoConstraints = true
                content.autoresizingMask = []
                content.frame = NSRect(origin: .zero, size: size)
                contentContainer.addSubview(content)
            }
            compact = keepStrip
            expanded = false
            rebuildStrip()
        }
        syncHotKey()
        if isNotchMode {
            installNotchMouseMonitors()
            if !wasVisible {
                activeNotchScreen = NotchGeometry.activeScreen()
                expandNotch(animated: true, byHotkey: false)
                scheduleAutoCollapse(delay: 2.2)
            } else {
                positionPanel()
                orderFrontRegardless()
            }
        } else {
            isNotchOpen = true
            positionPanel()
            orderFrontRegardless()
        }
    }

    private func detachRow() {
        trackingButton?.cancelSimulatorInteraction()
        trackingButton = nil
        faceWidth?.isActive = false
        faceWidth = nil
        faceHeight?.isActive = false
        faceHeight = nil
        if let host {
            StudioDetachTouchBarHost(host)
            host.removeFromSuperview()
            self.host = nil
        }
        bar = nil
        if let row {
            row.removeFromSuperview()
            (row as? StudioPositionedView)?.tileFrames = nil
            if let saved = savedTranslatesAutoresizingMask {
                row.translatesAutoresizingMaskIntoConstraints = saved
            }
            self.row = nil
        }
        savedTranslatesAutoresizingMask = nil
    }

    func clear() {
        lastObservedDragChangeCount = dragPasteboard().changeCount
        activeFileDragChangeCount = nil
        setShelfDragHighlights(false)
        cancelCarry()
        cancelTimers()
        minimumCollapseDeadline = 0
        removeAllMonitors()
        hotKeyManager?.unregister()
        isNotchOpen = false
        heldOpenForStudio = false
        previewOnlyUntil = nil
        directDrag = nil
        highlightStudioSelection(nil)
        isMouseInHotzone = false
        summonedByHotkey = false
        lastHotkeyExpandAt = 0
        approvalGraceUntil = 0
        NotchPopoverRegistry.shared.closeAllPopovers()
        NotificationCenter.default.post(name: Notification.Name("StudioSimulatorDidClose"), object: self)
        childWindows?.filter(\.isVisible).forEach { $0.close() }
        if isPinned {
            isPinned = false
            NotificationCenter.default.post(
                name: Notification.Name("StudioSimulatorPinChanged"),
                object: self,
                userInfo: ["pinned": false]
            )
        }
        orderOut(nil)
        wantsTray = false
        pieces.setMode(.closed, animated: false)
        detachRow()
        leftWingItems = []
        rightWingItems = []
        leftWingContainer.subviews.forEach { $0.removeFromSuperview() }
        rightWingContainer.subviews.forEach { $0.removeFromSuperview() }
        strip?.removeFromSuperview()
        strip = nil
    }

    private func rebuildStrip() {
        strip?.removeFromSuperview()
        strip = nil
        guard compact else { return }
        let entries: [(String, String, Int32)] = expanded ? [
            ("chevron.right", "Collapse", -1), ("sun.min", "Dim display", NX_KEYTYPE_BRIGHTNESS_DOWN),
            ("sun.max", "Brighten display", NX_KEYTYPE_BRIGHTNESS_UP),
            ("light.min", "Dim keyboard", NX_KEYTYPE_ILLUMINATION_DOWN),
            ("light.max", "Brighten keyboard", NX_KEYTYPE_ILLUMINATION_UP),
            ("backward.fill", "Previous", NX_KEYTYPE_PREVIOUS), ("playpause.fill", "Play or pause", NX_KEYTYPE_PLAY),
            ("forward.fill", "Next", NX_KEYTYPE_NEXT), ("speaker.slash.fill", "Mute", NX_KEYTYPE_MUTE),
            ("speaker.wave.1.fill", "Volume down", NX_KEYTYPE_SOUND_DOWN),
            ("speaker.wave.3.fill", "Volume up", NX_KEYTYPE_SOUND_UP)
        ] : [
            ("chevron.left", "Expand", -1), ("sun.max.fill", "Brightness", -2),
            ("speaker.wave.2.fill", "Volume", -3), ("speaker.slash.fill", "Mute", NX_KEYTYPE_MUTE),
            ("waveform.circle.fill", "Siri", -4)
        ]
        let buttons = entries.map { symbol, label, code -> NSButton in
            let button = SimulatorStripButton(frame: .zero)
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
            button.target = self
            button.action = #selector(stripClick(_:))
            if code == -4, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.siri.launcher") {
                let icon = NSWorkspace.shared.icon(forFile: app.path)
                icon.size = NSSize(width: 20, height: 20)
                button.image = icon
            }
            button.tag = Int(code)
            button.toolTip = label
            return button
        }
        let stack = NSView()
        stack.identifier = .init("simulator.strip")
        for button in buttons { stack.addSubview(button) }
        contentContainer.addSubview(stack)
        strip = stack
    }

    @objc private func stripClick(_ sender: NSButton) {
        switch sender.tag {
        case -1: expanded.toggle(); rebuildStrip(); positionPanel()
        case -2, -3: openSlider?(sender.tag == -3)
        case -4:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.siri.launcher") {
                NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
            } else { NSSound.beep() }
        default: HIDPostAuxKey(Int32(sender.tag))
        }
    }
}
