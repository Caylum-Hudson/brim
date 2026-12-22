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

    static func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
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
        fillLayer.shadowOpacity = 0.55
        fillLayer.shadowRadius = 20
        fillLayer.shadowOffset = CGSize(width: 0, height: -6)

        glowLayer.mask = glowMaskLayer

        strokeLayer.fillColor = NSColor.clear.cgColor
        strokeLayer.strokeColor = NSColor(white: 1.0, alpha: 0.14).cgColor
        strokeLayer.lineWidth = 1.0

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
            targetStrokeAlpha = 0.18
            targetShadowOpacity = 0.42
            targetShadowRadius = 14
            targetGlowOpacity = 0.8
        case .attachedNotch:
            targetFillColor = NSColor.black.cgColor
            targetStrokeAlpha = expanded ? 0.12 : 0.0
            targetShadowOpacity = expanded ? 0.62 : 0.0
            targetShadowRadius = expanded ? 22 : 0
            targetGlowOpacity = expanded ? 0.9 : 0.0
        case .floatingPill:
            targetFillColor = NSColor(white: 0.04, alpha: expanded ? 0.97 : 0.86).cgColor
            targetStrokeAlpha = expanded ? 0.14 : 0.28
            targetShadowOpacity = expanded ? 0.56 : 0.28
            targetShadowRadius = expanded ? 20 : 6
            targetGlowOpacity = expanded ? 0.92 : 0.0
        }

        let currentBounds = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let palette = NotchPalette.current
        let stroke = style == .bottomBar ? NSColor.white : palette.rim
        dwellAccentLayer.backgroundColor = palette.rim.cgColor
        strokeLayer.lineWidth = 1
        if style == .bottomBar {
            glowLayer.colors = [0.07, 0.01, 0].map { NSColor(white: 1, alpha: $0).cgColor }
            glowLayer.locations = [0, 0.35, 1]
            glowLayer.startPoint = CGPoint(x: 0.5, y: 1)
            glowLayer.endPoint = CGPoint(x: 0.5, y: 0)
        } else {
            // Dark centre blends into the camera. Keep the colour on the shoulders.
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
        layer?.cornerRadius = 9
        layer?.borderWidth = 0.85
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
        layer?.backgroundColor = NSColor(white: 1.0, alpha: isHovered ? 0.22 : 0.12).cgColor
        layer?.borderColor = NSColor(white: 1.0, alpha: isHovered ? 0.28 : 0.14).cgColor
    }
}

/// Host the controller's real item views in a panel that cannot steal keyboard focus.
/// Supports both Bottom Floating Bar mode and 120fps Notch / Dynamic Island Drop-Down mode.
final class StudioSimulator: NSPanel {
    private let surface = NotchBackdropView()
    private let contentContainer = NSView()
    private let leftWingContainer = NSView()
    private let rightWingContainer = NSView()
    private let deck = NotchDeckView()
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

    // Notch Drop-Down state, monitors & timers
    private(set) var isNotchOpen = false
    private(set) var isPinned = false
    private(set) var heldOpenForStudio = false
    private var previewOnlyUntil: Date?
    private var selectedStudioId: String?
    private var selectionRing: NSView?
    private struct DirectNotchDrag {
        let studioId: String
        let zone: String
        let startScreenPoint: NSPoint
        let clickCount: Int
        var hasDragged: Bool
    }
    private var directDrag: DirectNotchDrag?
    var isPreviewOnlyMode: Bool {
        if heldOpenForStudio || TouchBarController.shared.isPreviewingEditorLayout { return true }
        if let until = previewOnlyUntil, Date() < until { return true }
        return false
    }
    private var summonedByHotkey = false
    private var hoverOpenTimer: Timer?
    private var hoverCloseTimer: Timer?
    private var hideAfterTapTimer: Timer?
    private var collapseBackdropWorkItem: DispatchWorkItem?
    private var previousPointer: NSPoint?
    private var isMouseInHotzone = false
    private var activeNotchScreen: NSScreen?
    private var hotKeyManager: StudioHotKeyManager?
    private var globalMoveMonitor: Any?
    private var localMoveMonitor: Any?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var lastObservedDragChangeCount: Int = NSPasteboard(name: .drag).changeCount

    private var hasOpenPopover: Bool {
        (childWindows ?? []).contains { $0.isVisible }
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
                if heldOpenForStudio, let hit = studioHit(atWindowPoint: event.locationInWindow) {
                    directDrag = DirectNotchDrag(
                        studioId: hit.studioId,
                        zone: hit.zone,
                        startScreenPoint: convertPoint(toScreen: event.locationInWindow),
                        clickCount: event.clickCount,
                        hasDragged: false
                    )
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
                if !drag.hasDragged && hypot(mouse.x - drag.startScreenPoint.x, mouse.y - drag.startScreenPoint.y) >= 6 {
                    drag.hasDragged = true
                    editorLanes = [0.0...(1.0 / 3.0), (1.0 / 3.0)...(2.0 / 3.0), (2.0 / 3.0)...1.0]
                    editorDrag = true
                }
                directDrag = drag
                if drag.hasDragged {
                    let target = updateEditorDrag(at: mouse)
                    if target == nil {
                        NSCursor.disappearingItem.set()
                    } else {
                        NSCursor.closedHand.set()
                    }
                }
                return
            case .leftMouseUp:
                trackingButton = nil
                guard heldOpenForStudio, let drag = directDrag else {
                    directDrag = nil
                    return
                }
                directDrag = nil
                if drag.hasDragged {
                    let mouse = convertPoint(toScreen: event.locationInWindow)
                    let target = finishEditorDrag(cancelled: false, at: mouse)
                    NSCursor.arrow.set()
                    if let target {
                        onStudioNotchEvent?(["type": "move", "studioId": drag.studioId, "target": target])
                    } else {
                        highlightStudioSelection(nil)
                        onStudioNotchEvent?(["type": "remove", "studioId": drag.studioId])
                    }
                } else {
                    onStudioNotchEvent?([
                        "type": drag.clickCount >= 2 ? "edit" : "select",
                        "studioId": drag.studioId,
                    ])
                }
                return
            case .rightMouseDown, .rightMouseDragged, .rightMouseUp,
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
            lastObservedDragChangeCount = NSPasteboard(name: .drag).changeCount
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
                    hoverCloseTimer?.invalidate()
                    hoverCloseTimer = nil
                    button.mouseDown(with: event)
                    return
                }
                hit = view.superview
            }
        case .leftMouseDragged:
            if let button = trackingButton { button.mouseDragged(with: event); return }
        case .leftMouseUp:
            if let button = trackingButton {
                let wasSlider = button.superview is NSSlider
                let groupPathBefore = TouchBarController.shared.studioGroupPath
                let rowBefore = self.row
                trackingButton = nil
                if button.window === self { button.mouseUp(with: event) }
                let enteredOrChangedSubmenu = TouchBarController.shared.studioGroupPath != groupPathBefore
                let rowChanged = rowBefore !== self.row
                if isNotchMode && isNotchOpen && !isPinned && !heldOpenForStudio && !hasOpenPopover && !wasSlider && !expanded && !enteredOrChangedSubmenu && !rowChanged && (AppSettings.simulatorHideAfterTap || summonedByHotkey) {
                    scheduleHideAfterTap()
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
    }

    @objc private func handleCollapseImmediatelyNotification() {
        if isNotchMode && isNotchOpen {
            collapseNotch(animated: false)
        }
    }

    @objc private func handleTogglePinNotification() {
        isPinned.toggle()
        if isPinned {
            hoverCloseTimer?.invalidate()
            hoverCloseTimer = nil
            hideAfterTapTimer?.invalidate()
            hideAfterTapTimer = nil
            if isNotchMode && !isNotchOpen {
                expandNotch(animated: true, byHotkey: false)
            }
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
        removeAllMonitors()
        hotKeyManager?.unregister()
        NotificationCenter.default.removeObserver(self)
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        let openStudioItem = menu.addItem(withTitle: "Open Brim Studio", action: #selector(openStudioFromNotch), keyEquivalent: "")
        openStudioItem.target = self
        menu.addItem(.separator())

        let hideTapItem = menu.addItem(withTitle: "Hide After Clicking a Button", action: #selector(toggleHideAfterTap), keyEquivalent: "")
        hideTapItem.tag = 1003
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
        hideItem.tag = 1004
        hideItem.target = self
        return menu
    }

    private func updateContextMenuState(_ menu: NSMenu) {
        for item in menu.items {
            switch item.tag {
            case 1003:
                item.state = AppSettings.simulatorHideAfterTap ? .on : .off
                item.isHidden = !isNotchMode
            case 1004:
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
        let extraHorizontal: CGFloat = (style == .attachedNotch) ? 52 : 28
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

    private func notchCanvasFrame(for geometry: NotchGeometry, style: NotchBackdropView.VisualStyle) -> NSRect {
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
        if globalMoveMonitor == nil {
            globalMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                self?.handlePointerEvent(event.type, at: NSEvent.mouseLocation)
            }
        }
        if localMoveMonitor == nil {
            localMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                self?.handlePointerEvent(event.type, at: NSEvent.mouseLocation)
                return event
            }
        }
        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.handleOutsideOrNotchClick(at: NSEvent.mouseLocation)
            }
        }
        if localClickMonitor == nil {
            localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.handleOutsideOrNotchClick(at: NSEvent.mouseLocation)
                return event
            }
        }
        if globalKeyMonitor == nil {
            globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isNotchMode, self.isNotchOpen else { return }
                if event.keyCode == UInt16(kVK_Escape) {
                    self.collapseNotch(animated: true)
                }
            }
        }
        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isNotchMode, self.isNotchOpen else { return event }
                if event.keyCode == UInt16(kVK_Escape) && !self.heldOpenForStudio {
                    self.collapseNotch(animated: true)
                    return nil
                }
                return event
            }
        }
    }

    private func removeAllMonitors() {
        if let m = globalMoveMonitor { NSEvent.removeMonitor(m); globalMoveMonitor = nil }
        if let m = localMoveMonitor { NSEvent.removeMonitor(m); localMoveMonitor = nil }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localClickMonitor { NSEvent.removeMonitor(m); localClickMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }

    private func validActiveScreen() -> NSScreen? {
        if let active = activeNotchScreen, NSScreen.screens.contains(active) {
            return active
        }
        activeNotchScreen = NotchGeometry.activeScreen()
        return activeNotchScreen
    }

    private func isPointerInsideExpandedNotch(_ mouse: NSPoint) -> Bool {
        if hasOpenPopover { return true }
        if (childWindows ?? []).contains(where: { $0.isVisible && $0.frame.insetBy(dx: -10, dy: -10).contains(mouse) }) {
            return true
        }
        guard let screen = validActiveScreen() else { return false }
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
        let expandedRect = Self.notchExpandedFrame(for: geo, preferred: preferredWidth, style: style).insetBy(dx: -12, dy: -12)
        if expandedRect.contains(mouse) { return true }
        // Allow cursor pushed up into the top bezel directly above the expanded bar,
        // capped at screen.frame.maxY + 4 so vertically stacked monitors still collapse.
        return mouse.x >= expandedRect.minX &&
            mouse.x <= expandedRect.maxX &&
            mouse.y >= expandedRect.minY &&
            mouse.y <= screen.frame.maxY + 4
    }

    private func handleOutsideOrNotchClick(at mouse: NSPoint) {
        lastObservedDragChangeCount = NSPasteboard(name: .drag).changeCount
        guard isNotchMode else { return }
        if isNotchOpen {
            guard !isPinned, !heldOpenForStudio else { return }
            if (childWindows ?? []).contains(where: { $0.isVisible && $0.frame.contains(mouse) }) {
                return
            }
            let expandedScreenRect = currentExpandedScreenRect()
            if !expandedScreenRect.contains(mouse) {
                collapseNotch(animated: true)
            }
            return
        }
        // Collapsed: allow clicking directly on the camera notch / pill to open
        guard AppSettings.simulatorTrigger != "hotkey",
              let screen = NotchGeometry.activeScreen() else { return }
        let geo = NotchGeometry.current(for: screen)
        if Self.notchHotzoneFrame(for: geo).contains(mouse) {
            activeNotchScreen = screen
            expandNotch(animated: true, byHotkey: false)
        }
    }

    // Only Studio widget drags enter this path. Window drags and the system
    // drag pasteboard continue to use their own event handling below.
    private var editorDrag = false
    private var dropGlow: NSView?
    private let dropCaret = NSView()
    private var editorLanes: [ClosedRange<CGFloat>] = []

    var overflowingWings: [String] {
        [("left", leftWingContainer), ("right", rightWingContainer)].compactMap { side, wing in
            guard !wing.isHidden else { return nil }
            return wing.subviews.contains { $0.frame.maxX > wing.bounds.width + 0.5 } ? side : nil
        }
    }
    private var openedForEditor = false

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

    func beginEditorDrag(lanes: [[Double]]) {
        guard isNotchMode, isVisible, !expanded else { return }
        editorLanes = lanes.compactMap { lane in
            guard lane.count == 2, lane[0] >= 0, lane[1] <= 1, lane[0] < lane[1] else { return nil }
            return CGFloat(lane[0])...CGFloat(lane[1])
        }
        editorDrag = true
        openedForEditor = !isNotchOpen
        updateEditorDrag(at: NSEvent.mouseLocation)
    }

    @discardableResult
    private func updateEditorDrag(at mouse: NSPoint) -> [String:Any]? {
        guard editorDrag, isNotchMode, isVisible, let screen = validActiveScreen() ?? NotchGeometry.activeScreen() else { return nil }
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
        let bounds = Self.notchExpandedFrame(for: geo, preferred: preferredWidth, style: style)
        guard mouse.y >= bounds.minY - 36, mouse.x >= bounds.minX - 18, mouse.x <= bounds.maxX + 18 else {
            dropGlow?.isHidden = true
            return nil
        }
        if !isNotchOpen || activeNotchScreen != screen {
            activeNotchScreen = screen
            expandNotch(animated: false)
        }
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = nil
        let point = contentContainer.convert(convertPoint(fromScreen: mouse), from: nil)
        guard let face = (host ?? row)?.frame, face.width > 0 else { return nil }
        let barRect = NSRect(x: face.minX, y: 0, width: face.width, height: 48)
        let left = leftWingContainer.frame.insetBy(dx: -5, dy: -6)
        let right = rightWingContainer.frame.insetBy(dx: -5, dy: -6)
        let zone = Self.editorDestination(point: point,
            left: leftWingContainer.isHidden ? nil : left,
            right: rightWingContainer.isHidden ? nil : right, bar: barRect)
        guard let zone else { dropGlow?.isHidden = true; return nil }
        if dropGlow == nil {
            let glow = NSView()
            glow.wantsLayer = true
            glow.layer?.borderWidth = 2
            glow.layer?.cornerRadius = 7
            contentContainer.addSubview(glow, positioned: .above, relativeTo: nil)
            dropCaret.wantsLayer = true
            dropCaret.layer?.cornerRadius = 1.5
            glow.addSubview(dropCaret)
            dropGlow = glow
        }
        guard let glow = dropGlow else { return nil }
        glow.isHidden = false
        let wing = zone == "leftWing" ? leftWingContainer : rightWingContainer
        let target = zone == "bar" ? face : wing.frame
        glow.frame = target.insetBy(dx: -3, dy: -3)
        let localX = point.x - target.minX
        var result: [String:Any] = ["zone":zone, "fraction":min(1, max(0, localX / max(1, target.width)))]
        dropCaret.isHidden = zone == "bar"
        let color: NSColor = zone == "bar" && editorLanes.isEmpty ? .systemOrange : NotchPalette.current.rim
        dropCaret.layer?.backgroundColor = color.cgColor
        glow.layer?.borderColor = color.cgColor
        glow.layer?.backgroundColor = color.withAlphaComponent(0.15).cgColor
        if zone == "bar" {
            let fraction = localX / target.width
            func distance(_ lane: ClosedRange<CGFloat>) -> CGFloat {
                max(0, lane.lowerBound - fraction, fraction - lane.upperBound)
            }
            if let lane = editorLanes.min(by: { distance($0) < distance($1) }) {
                glow.frame = NSRect(x: target.minX + lane.lowerBound * target.width, y: target.minY - 3,
                                    width: (lane.upperBound - lane.lowerBound) * target.width, height: target.height + 6)
            }
        } else {
            let frames = wing.subviews.map(\.frame).sorted { $0.minX < $1.minX }
            let placement = Self.wingInsertion(at: localX, frames: frames)
            result["index"] = placement.index
            result["count"] = frames.count
            dropCaret.frame = NSRect(x: min(target.width, max(0, placement.caret)) + 1.5, y: 3,
                                     width: 3, height: target.height)
        }
        return result
    }

    // The release belongs to the WebKit window even over the non-key panel.
    func finishEditorDrag(release: NSEvent) -> [String:Any]? {
        let point = release.window?.convertPoint(toScreen: release.locationInWindow) ?? NSEvent.mouseLocation
        return finishEditorDrag(cancelled: false, at: point)
    }

    func finishEditorDrag(cancelled: Bool, at point: NSPoint = NSEvent.mouseLocation) -> [String:Any]? {
        guard editorDrag else { return nil }
        let result = cancelled ? nil : updateEditorDrag(at: point)
        editorDrag = false
        dropCaret.removeFromSuperview()
        dropGlow?.removeFromSuperview()
        dropGlow = nil
        if isNotchOpen && openedForEditor && !isPinned && !heldOpenForStudio {
            if result == nil { collapseNotch(animated: true) }
            else { scheduleAutoCollapse(delay: 2.5) }
        }
        openedForEditor = false
        return result
    }

    func setStudioKeepOpen(_ active: Bool, screen: NSScreen? = nil) {
        if active {
            guard isNotchMode, AppSettings.simulatorEnabled, AppSettings.touchBarEnabled else { return }
            heldOpenForStudio = true
            trackingButton = nil
            hoverCloseTimer?.invalidate()
            hoverCloseTimer = nil
            hideAfterTapTimer?.invalidate()
            hideAfterTapTimer = nil
            let targetScreen = screen ?? activeNotchScreen ?? NotchGeometry.activeScreen()
            if !isNotchOpen || (targetScreen != nil && activeNotchScreen != targetScreen) {
                activeNotchScreen = targetScreen
                expandNotch(animated: true, byHotkey: false)
            }
        } else {
            let wasHeld = heldOpenForStudio
            heldOpenForStudio = false
            previewOnlyUntil = nil
            directDrag = nil
            highlightStudioSelection(nil)
            NSCursor.arrow.set()
            if wasHeld && isNotchMode && isNotchOpen && !isPinned && !hasOpenPopover && !editorDrag {
                collapseNotch(animated: true)
            }
        }
    }

    func refreshStudioOpenLayout() {
        guard isNotchMode else { return }
        if !isNotchOpen {
            activeNotchScreen = activeNotchScreen ?? NotchGeometry.activeScreen()
            expandNotch(animated: false, byHotkey: false)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.highlightStudioSelection(self.selectedStudioId)
        }
    }

    func highlightStudioSelection(_ studioId: String?) {
        selectedStudioId = studioId
        selectionRing?.removeFromSuperview()
        selectionRing = nil
        guard heldOpenForStudio, let studioId,
              let targetView = TouchBarController.shared.itemView(forStudioId: studioId),
              targetView.window === self else { return }
        let rectInContent = contentContainer.convert(targetView.bounds, from: targetView)
        guard rectInContent.width > 2, rectInContent.height > 2 else { return }
        let ring = NSView(frame: rectInContent.insetBy(dx: -2, dy: -2))
        ring.wantsLayer = true
        ring.layer?.cornerRadius = 7
        ring.layer?.borderWidth = 2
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

    func expandedNotchBottomY(for screen: NSScreen) -> CGFloat {
        let geo = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geo)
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

    // Never arm hover-open while a mouse button is held down (for example,
    // dragging a window titlebar to the top edge to tile/maximize it).
    static func shouldAllowNotchHover(eventType: NSEvent.EventType, pressedMouseButtons: Int) -> Bool {
        eventType == .mouseMoved && pressedMouseButtons == 0
    }

    private func handlePointerEvent(_ type: NSEvent.EventType, at mouse: NSPoint) {
        if editorDrag {
            if type == .leftMouseDragged { updateEditorDrag(at: mouse) }
            return
        }
        if type == .leftMouseDragged,
           isNotchMode,
           !isNotchOpen,
           AppSettings.simulatorEnabled,
           AppSettings.touchBarEnabled,
           let screen = NotchGeometry.activeScreen() {
            let s = screen.frame
            let dragWidth = s.width * 0.70
            let minX = floor(s.midX - dragWidth / 2)
            let maxX = minX + dragWidth
            let dragPasteboard = NSPasteboard(name: .drag)
            if mouse.x >= minX, mouse.x <= maxX, mouse.y >= s.maxY - 90, mouse.y <= s.maxY + 4,
               dragPasteboard.changeCount != lastObservedDragChangeCount,
               dragPasteboard.pasteboardItems?.isEmpty == false {
                lastObservedDragChangeCount = dragPasteboard.changeCount
                activeNotchScreen = screen
                expandNotch(animated: true, byHotkey: false)
                return
            }
        }
        if !isNotchOpen && !Self.shouldAllowNotchHover(eventType: type, pressedMouseButtons: NSEvent.pressedMouseButtons) {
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
            if isPointerInsideExpandedNotch(mouse) {
                hoverCloseTimer?.invalidate()
                hoverCloseTimer = nil
            } else if !isPinned && !heldOpenForStudio && !hasOpenPopover && trackingButton == nil && !expanded && hoverCloseTimer == nil {
                scheduleAutoCollapse(delay: 0.34)
            }
            return
        }

        // Keep sampling after side entry so lingering or moving within the
        // menu bar never arms the dwell timer. Exit below to try again.
        defer { previousPointer = mouse }
        guard AppSettings.simulatorTrigger == "hover",
              let screen = NotchGeometry.activeScreen() else { return }
        let geo = NotchGeometry.current(for: screen)
        let hotzone = Self.notchHotzoneFrame(for: geo)
        let inHotzone = hotzone.contains(mouse)

        if inHotzone && !isMouseInHotzone {
            guard let previousPointer, screen.frame.contains(previousPointer),
                  Self.enteredFromBelow(hotzone, from: previousPointer, to: mouse) else { return }
            isMouseInHotzone = true
            activeNotchScreen = screen
            let style = resolvedNotchVisualStyle(for: geo)
            let canvas = notchCanvasFrame(for: geo, style: style)
            let collapsedLocal = localRect(fromScreenRect: Self.notchCollapsedFrame(for: geo, style: style), in: canvas)
            if frame != canvas {
                setFrame(canvas, display: false)
                surface.setShapeRect(collapsedLocal, style: style, expanded: false, animated: false)
            }
            surface.setDwellAccentVisible(true, in: collapsedLocal)

            hoverOpenTimer?.invalidate()
            hoverOpenTimer = Timer.scheduledTimer(withTimeInterval: 0.075, repeats: false) { [weak self] _ in
                guard let self, !self.isNotchOpen else { return }
                let nowMouse = NSEvent.mouseLocation
                if NSEvent.pressedMouseButtons == 0,
                   Self.notchHotzoneFrame(for: geo).contains(nowMouse) {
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

    private func cancelTimers() {
        hoverOpenTimer?.invalidate()
        hoverOpenTimer = nil
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = nil
        hideAfterTapTimer?.invalidate()
        hideAfterTapTimer = nil
        collapseBackdropWorkItem?.cancel()
        collapseBackdropWorkItem = nil
    }

    private func scheduleAutoCollapse(delay: TimeInterval) {
        guard !isPinned, !heldOpenForStudio, !hasOpenPopover else { return }
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self, self.isNotchMode, self.isNotchOpen, !self.isPinned, !self.heldOpenForStudio, !self.hasOpenPopover else { return }
            self.hoverCloseTimer = nil
            guard self.trackingButton == nil, !self.expanded else { return }
            if self.isPointerInsideExpandedNotch(NSEvent.mouseLocation) {
                return
            }
            self.collapseNotch(animated: true)
        }
    }

    private func scheduleHideAfterTap() {
        guard !isPinned, !heldOpenForStudio, !hasOpenPopover else { return }
        hideAfterTapTimer?.invalidate()
        hideAfterTapTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: false) { [weak self] _ in
            guard let self, self.isNotchMode, self.isNotchOpen, !self.isPinned, !self.heldOpenForStudio, !self.hasOpenPopover, self.trackingButton == nil else { return }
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
        cancelTimers()
        isMouseInHotzone = false
        let shouldGreet = animated && !isNotchOpen
        isNotchOpen = true
        summonedByHotkey = byHotkey

        let screen = validActiveScreen()
        guard let screen else { return }
        activeNotchScreen = screen
        let geometry = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geometry)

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

        surface.setShapeRect(expandedLocal, style: style, expanded: true, animated: animated)

        if animated, let layer = contentContainer.layer {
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
    }

    func collapseNotch(animated: Bool) {
        guard isNotchMode else { return }
        cancelTimers()
        lastObservedDragChangeCount = NSPasteboard(name: .drag).changeCount
        childWindows?.filter(\.isVisible).forEach { $0.close() }
        previousPointer = NSEvent.mouseLocation
        isMouseInHotzone = false
        isNotchOpen = false
        previewOnlyUntil = nil
        summonedByHotkey = false
        expanded = false
        ignoresMouseEvents = true

        guard let screen = validActiveScreen() else { return }
        let geometry = NotchGeometry.current(for: screen)
        let style = resolvedNotchVisualStyle(for: geometry)

        resetHoveredButtons(in: contentContainer)

        let canvas = notchCanvasFrame(for: geometry, style: style)
        if frame != canvas {
            setFrame(canvas, display: false)
        }
        let collapsedLocal = localRect(fromScreenRect: Self.notchCollapsedFrame(for: geometry, style: style), in: canvas)
        let expandedLocal = localRect(fromScreenRect: Self.notchExpandedFrame(for: geometry, preferred: preferredWidth, style: style), in: canvas)
        surface.setDwellAccentVisible(false, in: collapsedLocal)

        if animated, let layer = contentContainer.layer {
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
    }

    @objc private func positionPanel() {
        if !isNotchMode {
            guard let screen = NSScreen.screens.first else { return }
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
        let horizontalInset: CGFloat = (style == .attachedNotch) ? 26 : (style == .floatingPill ? 14 : 10)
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
            let wingHeight: CGFloat = 28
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
        let face = NSRect(x: horizontalInset, y: bottomInset, width: max(1, width - compactStripAllowance), height: 30)
        (host ?? row)?.isHidden = expanded
        if let host {
            faceWidth?.constant = face.width
            host.frame = face
            host.layoutSubtreeIfNeeded()
        } else {
            row?.frame = face
            row?.needsLayout = true
        }
        if let strip {
            if expanded {
                strip.frame = NSRect(x: horizontalInset, y: bottomInset, width: width, height: 30)
            } else {
                let gapBeforeStrip: CGFloat = compactStripAllowance > 4 ? 6 : 0
                let stripWidth = max(1, compactStripAllowance - gapBeforeStrip)
                let stripX = max(horizontalInset, horizontalInset + width - stripWidth)
                strip.frame = NSRect(x: stripX, y: bottomInset, width: stripWidth, height: 30)
            }
            let gap: CGFloat = expanded ? 5 : 3
            let count = max(1, strip.subviews.count)
            let step = (strip.bounds.width + gap) / CGFloat(count)
            for (index, button) in strip.subviews.enumerated() {
                let x = (CGFloat(index) * step).rounded()
                let end = (CGFloat(index + 1) * step).rounded()
                button.frame = NSRect(x: x, y: 0, width: max(1, end - x - gap), height: 30)
            }
        }
        contentContainer.layoutSubtreeIfNeeded()
        surface.layoutSubtreeIfNeeded()
    }

    private func reflowWingContainers() {
        guard isNotchMode, isNotchOpen, !leftWingContainer.isHidden || !rightWingContainer.isHidden else { return }
        let wingHeight: CGFloat = 28
        layoutWingContainer(leftWingContainer, items: leftWingItems, alignRight: false, height: wingHeight)
        layoutWingContainer(rightWingContainer, items: rightWingItems, alignRight: true, height: wingHeight)
    }

    private func layoutWingContainer(_ container: NSView, items: [NSTouchBarItem], alignRight: Bool, height: CGFloat) {
        let views = items.compactMap(\.view).filter { $0.superview === container }
        let spacing: CGFloat = 6
        let widths: [CGFloat] = views.map { view in
            var w = view.fittingSize.width
            if !w.isFinite || w <= 1 { w = view.intrinsicContentSize.width }
            if !w.isFinite || w <= 1 { w = view.frame.width }
            if !w.isFinite || w <= 1 { w = 28 }
            return ceil(w)
        }
        let totalWidth = widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
        let freeSpace = max(0, container.bounds.width - totalWidth)
        if alignRight { deck.rightSpace = freeSpace } else { deck.leftSpace = freeSpace }
        var x: CGFloat = alignRight ? freeSpace : 0
        for (view, width) in zip(views, widths) {
            view.frame = NSRect(x: floor(x), y: 0, width: width, height: height)
            x += width + spacing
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
            if let touchBar, !Self.containsStandardButton(content) {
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
            if let saved = savedTranslatesAutoresizingMask {
                row.translatesAutoresizingMaskIntoConstraints = saved
            }
            self.row = nil
        }
        savedTranslatesAutoresizingMask = nil
    }

    func clear() {
        _ = finishEditorDrag(cancelled: true)
        cancelTimers()
        removeAllMonitors()
        hotKeyManager?.unregister()
        isNotchOpen = false
        heldOpenForStudio = false
        previewOnlyUntil = nil
        directDrag = nil
        highlightStudioSelection(nil)
        isMouseInHotzone = false
        summonedByHotkey = false
        if isPinned {
            isPinned = false
            NotificationCenter.default.post(
                name: Notification.Name("StudioSimulatorPinChanged"),
                object: self,
                userInfo: ["pinned": false]
            )
        }
        orderOut(nil)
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
