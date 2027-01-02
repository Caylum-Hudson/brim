//
//  NotchSharedUI.swift
//  MTMR
//
//  Shared first-mouse UI primitives, activity/visibility gate for 0% idle CPU,
//  and consistent Notch popover styling helpers.
//

import Cocoa
import ObjectiveC

// MARK: - First-Mouse Controls

/// Buttons inside popovers attached to StudioSimulator (.nonactivatingPanel) must accept first mouse
/// so clicking them works immediately on the first click even when another app is frontmost.
class FirstMouseButton: NSButton {
    var restingBackgroundColor: NSColor? { didSet { updateInteractionAppearance() } }
    var hoverBackgroundColor: NSColor? { didSet { updateInteractionAppearance() } }
    var pressedBackgroundColor: NSColor? { didSet { updateInteractionAppearance() } }
    var restingBorderColor: NSColor? { didSet { updateInteractionAppearance() } }
    var hoverBorderColor: NSColor? { didSet { updateInteractionAppearance() } }
    var horizontalPadding: CGFloat = 0 { didSet { invalidateIntrinsicContentSize() } }
    var buttonHeight: CGFloat = 0 { didSet { invalidateIntrinsicContentSize() } }
    /// The segmented control this is a choice of, and whether it is the one that is on. A glass
    /// header's glyph buttons are round. All three are for the Glass look only.
    fileprivate weak var segments: NotchSegments?
    fileprivate var isChosen = false
    fileprivate var isRound = false

    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isHovered = false
    private(set) var isPressed = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if horizontalPadding > 0 { size.width += horizontalPadding * 2 }
        if buttonHeight > 0 { size.height = buttonHeight }
        return size
    }

    // Some symbols carry alignment padding that would make their button taller than its neighbors.
    override var alignmentRectInsets: NSEdgeInsets {
        buttonHeight > 0 ? NSEdgeInsetsZero : super.alignmentRectInsets
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
            hoverTrackingArea = nil
        }
        guard hoverBackgroundColor != nil || hoverBorderColor != nil else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        updateInteractionAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        updateInteractionAppearance()
    }

    /// A switch and a wide row light up under a press and stay their size.
    fileprivate var shrinksWhenPressed: Bool { true }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        updateInteractionAppearance()
        if isEnabled, shrinksWhenPressed { NotchPopoverMotion.press(self, true) }
        super.mouseDown(with: event)
        isPressed = false
        updateInteractionAppearance()
        if shrinksWhenPressed { NotchPopoverMotion.press(self, false) }
    }

    override func viewDidHide() {
        super.viewDidHide()
        if isHovered || isPressed {
            isHovered = false
            isPressed = false
            updateInteractionAppearance()
        }
    }

    private func updateInteractionAppearance() {
        guard restingBackgroundColor != nil || hoverBackgroundColor != nil || pressedBackgroundColor != nil || restingBorderColor != nil || hoverBorderColor != nil else {
            return
        }
        wantsLayer = true
        needsDisplay = true
        if isPressed, let pressed = pressedBackgroundColor {
            light("backgroundColor", pressed, NotchMotion.press)
        } else if isHovered, let hover = hoverBackgroundColor {
            light("backgroundColor", hover, NotchMotion.hover)
        } else if let resting = restingBackgroundColor {
            light("backgroundColor", resting, NotchMotion.hover)
        }
        if isHovered, let hoverBorder = hoverBorderColor {
            light("borderColor", hoverBorder, NotchMotion.hover)
        } else if let restingBorder = restingBorderColor {
            light("borderColor", restingBorder, NotchMotion.hover)
        }
    }

    /// The light under the pointer fades in and out.
    private func light(_ keyPath: String, _ color: NSColor, _ spring: NotchMotion.Spring) {
        NotchPopoverMotion.ease(self, keyPath, to: color.cgColor, spring)
    }
}

/// A song's button: under the pointer its symbol is full white over the round light.
final class NotchTransportButton: FirstMouseButton {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // Laid twice, the symbol's own 0.9 is all but full.
        if isHovered || isPressed { super.draw(dirtyRect) }
    }
}

/// In glass, a few choices are one segmented control: one capsule track, and a lighter capsule
/// that slides to the one that is on. Each choice stays a button of its own, for keys and VoiceOver.
private final class NotchSegments: NSView {
    private let chosen = NSView()
    private weak var current: FirstMouseButton?
    private var pins: [NSLayoutConstraint] = []

    init(_ buttons: [FirstMouseButton]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.16).cgColor
        chosen.wantsLayer = true
        chosen.layer?.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
        chosen.translatesAutoresizingMaskIntoConstraints = false
        chosen.isHidden = true
        addSubview(chosen)
        let row = NSStackView(views: buttons)
        row.distribution = .fillEqually
        row.spacing = 0
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for button in buttons {
            button.segments = self
            show(button)
        }
    }

    required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Takes a choice's own fill away, and moves the capsule to it if it is on.
    func show(_ button: FirstMouseButton) {
        button.restingBackgroundColor = .clear
        button.hoverBackgroundColor = NSColor(white: 1, alpha: 0.07)
        button.pressedBackgroundColor = NSColor(white: 1, alpha: 0.14)
        guard button.isChosen, button !== current, button.isDescendant(of: self) else { return }
        current = button
        NSLayoutConstraint.deactivate(pins)
        pins = [
            chosen.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 2),
            chosen.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -2),
            chosen.topAnchor.constraint(equalTo: button.topAnchor, constant: 2),
            chosen.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -2),
        ]
        NSLayoutConstraint.activate(pins)
        let slides = !chosen.isHidden && window?.isVisible == true
        chosen.isHidden = false
        guard slides else { return needsLayout = true }
        let before = (chosen.layer?.presentation() ?? chosen.layer)?.frame
        layoutSubtreeIfNeeded()
        guard let layer = chosen.layer, let before else { return }
        // Reduce Motion: it fades in where it now belongs.
        if NotchMotion.reduces {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = NotchMotion.fade
            return layer.add(fade, forKey: "moved")
        }
        let slide = NotchMotion.change.animation("position")
        slide.fromValue = NSValue(point: before.origin)
        layer.add(slide, forKey: "position")
        let grow = NotchMotion.change.animation("bounds.size")
        grow.fromValue = NSValue(size: before.size)
        layer.add(grow, forKey: "bounds.size")
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        chosen.layer?.cornerRadius = max(0, bounds.height - 4) / 2
    }
}

/// A glass pop-up's slider track, as the bar draws it. The knob is the system's.
private final class NotchGlassSliderCell: NSSliderCell {
    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let track = NSRect(x: rect.minX, y: rect.midY - 2, width: rect.width, height: 4)
        let knob = knobRect(flipped: flipped).midX
        NSColor(white: 1, alpha: isEnabled ? 0.12 : 0.08).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        NSColor(white: 1, alpha: !isEnabled ? 0.5 : (controlView as? FirstMouseSlider)?.quiet == true ? 0.4 : 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: max(4, knob - track.minX), height: 4), xRadius: 2, yRadius: 2).fill()
    }
}

/// Gives the pop-up's fields the accent for selected words.
private final class NotchSelectionColor: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotchPopoverStyle.accentSelection(window?.fieldEditor(true, for: nil) as? NSTextView)
    }
}

/// macOS paints selected words gray in a window that is not key. Only the older text system asks
/// what color to use, and in these fields nothing but the selection has a background.
private final class NotchSelectionLayout: NSLayoutManager {
    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        let accent = NotchGlass.accent.withAlphaComponent(0.75)
        accent.setFill()
        super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: accent)
    }
}

/// An on/off setting in a glass pop-up: its words, and a small switch at the row's right end.
/// Drawn here, as macOS grays its own switch in a window that is not key.
final class NotchSwitchButton: FirstMouseButton {
    /// Where the knob is on its way from off, 0, to on, 1. Only for the moment after a click.
    private var knob = NotchRowSpring()
    private lazy var ticker = NotchTicker { [weak self] in self?.step($0) }
    override var shrinksWhenPressed: Bool { false }
    var isAnimating: Bool { ticker.isRunning }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        slide()
        return super.sendAction(action, to: target)
    }

    private func slide() {
        let on: CGFloat = state == .on ? 1 : 0
        guard window?.isVisible == true, !NotchMotion.reduces else { return ticker.stop() }
        if !ticker.isRunning { knob.finish(at: 1 - on) }
        knob.aim(at: on, spring: NotchMotion.change, duration: NotchMotion.change.settled)
        ticker.start(for: self)
        needsDisplay = true
    }

    private func step(_ time: CFTimeInterval) {
        knob.step(time)
        needsDisplay = true
        if !knob.isMoving { ticker.stop() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { ticker.stop() }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: ceil(attributedTitle.size().width) + 36, height: 24) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
    override func draw(_ dirtyRect: NSRect) {
        let words = NSMutableAttributedString(attributedString: attributedTitle)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        words.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: words.length))
        let height = ceil(words.size().height)
        words.draw(with: NSRect(x: 0, y: (bounds.height - height) / 2, width: max(0, bounds.width - 34), height: height), options: [.usesLineFragmentOrigin])
        let track = NSRect(x: bounds.maxX - 26, y: (bounds.height - 15) / 2, width: 26, height: 15)
        let on = ticker.isRunning ? knob.value : state == .on ? 1 : 0
        let off = NSColor(white: 1, alpha: 0.25)
        let lit = NotchGlass.accent.withAlphaComponent(isEnabled ? 1 : 0.5)
        (off.blended(withFraction: min(1, max(0, on)), of: lit) ?? lit).setFill()
        NSBezierPath(roundedRect: track, xRadius: 7.5, yRadius: 7.5).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: track.minX + 1 + (track.width - 15) * on, y: track.minY + 1, width: 13, height: 13)).fill()
    }
}

/// A glass pop-up's hairline: drawn only between the pop-up's side margins.
private final class NotchHairline: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let root = window?.contentView ?? superview ?? self
        let left = convert(NSPoint(x: NotchPopoverStyle.textInset, y: 0), from: root).x
        let right = convert(NSPoint(x: root.bounds.width - NotchPopoverStyle.textInset, y: 0), from: root).x
        NotchPopoverStyle.dividerColor.setFill()
        NSRect(x: max(0, left), y: 0, width: max(0, min(bounds.width, right) - max(0, left)), height: bounds.height).fill()
    }
}

/// Reminders' round box in glass, a little apart from its words and beside their first line.
final class NotchCheckButton: FirstMouseButton {
    func wearCircles(height: CGFloat = 16) {
        (image, alternateImage) = (NotchPopoverStyle.ring(done: false, height: height), NotchPopoverStyle.ring(done: true, height: height))
        // A long item wraps; it never widens the pop-up.
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    override func layout() {
        super.layout()
        // macOS centers the image on all the lines, so for two it is as tall as both, its circle on top.
        if let height = image?.size.height, bounds.height > height + 1 { wearCircles(height: bounds.height) }
    }
}

private final class OverflowMenuButtonHandler: NSObject {
    private let menuBuilder: () -> NSMenu
    init(menuBuilder: @escaping () -> NSMenu) {
        self.menuBuilder = menuBuilder
    }
    @objc func showMenu(_ sender: NSButton) {
        let menu = menuBuilder()
        let origin = NSPoint(x: 0, y: sender.bounds.maxY + 4)
        menu.popUp(positioning: nil, at: origin, in: sender)
    }
}

private var overflowMenuHandlerKey: UInt8 = 0

/// Sliders inside popovers attached to StudioSimulator (.nonactivatingPanel) must accept first mouse
/// so dragging works immediately on the first click even when another app is frontmost.
class FirstMouseSlider: NSSlider {
    /// What it sets is muted: on glass its fill stands back.
    var quiet = false { didSet { if quiet != oldValue { needsDisplay = true } } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// In glass it draws its own track, which macOS would gray in a window that is not key.
    static func make(value: Double, target: AnyObject? = nil, action: Selector? = nil) -> FirstMouseSlider {
        NotchGlass.isOn ? GlassSlider(value: value, minValue: 0, maxValue: 1, target: target, action: action)
            : FirstMouseSlider(value: value, minValue: 0, maxValue: 1, target: target, action: action)
    }
}

/// Named as the slider's cell class, or macOS draws it with a view of its own.
private final class GlassSlider: FirstMouseSlider {
    override class var cellClass: AnyClass? {
        get { NotchGlassSliderCell.self }
        set {}
    }
}

/// Search field inside a non-activating popover that activates Brim on click so typing works immediately.
class FirstMouseSearchField: NSSearchField {
    static func make() -> FirstMouseSearchField { NotchGlass.isOn ? GlassSearchField() : FirstMouseSearchField() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKey()
        super.mouseDown(with: event)
    }
}

/// Text field inside a non-activating popover that activates Brim on click so inline rename/editing works immediately.
class FirstMouseTextField: NSTextField {
    static func make() -> FirstMouseTextField { NotchGlass.isOn ? GlassTextField() : FirstMouseTextField() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKey()
        super.mouseDown(with: event)
    }
}

/// The dark system draws a field as a near black box. On glass only its contents are drawn,
/// over a faint pill, so the metrics stay the system's. A class of its own, because a field
/// that so much as overrides drawing no longer looks as the system's does.
private final class GlassSearchField: FirstMouseSearchField {
    override func layout() {
        super.layout()
        sitOnGlass()
    }
    override func draw(_ dirtyRect: NSRect) { cell?.drawInterior(withFrame: bounds, in: self) }
}

private final class GlassTextField: FirstMouseTextField {
    override class var cellClass: AnyClass? {
        get { GlassFieldCell.self }
        set {}
    }

    override func layout() {
        super.layout()
        sitOnGlass()
    }
    override func draw(_ dirtyRect: NSRect) { cell?.drawInterior(withFrame: bounds, in: self) }
}

/// A field made as tall as the button beside it keeps its words in the middle.
private final class GlassFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: rect.insetBy(dx: 0, dy: max(0, floor((rect.height - 22) / 2))))
    }
}

private extension NSTextField {
    func sitOnGlass() {
        drawsBackground = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.1).cgColor
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = bounds.height / 2
    }
}

// MARK: - Activity & Idle-CPU Gate

/// Tracks display sleep, system sleep, Low Power Mode, and Notch open/close state
/// so polling widgets stay at 0% idle CPU when invisible or asleep.
final class BrimActivityGate {
    static let shared = BrimActivityGate()
    static let didBecomeActiveNotification = Notification.Name("BrimActivityGateDidBecomeActive")

    private let lock = NSLock()
    private var _isScreenAwake = true
    private var _isNotchOpen = false
    private var _isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var _hasObservedNotchLifecycle = false
    private var tokens: [NSObjectProtocol] = []

    private init() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter

        tokens.append(nc.addObserver(forName: Notification.Name("StudioSimulatorDidOpen"), object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            self._hasObservedNotchLifecycle = true
            self._isNotchOpen = true
            self.lock.unlock()
            self.resume()
        })

        tokens.append(nc.addObserver(forName: Notification.Name("StudioSimulatorDidClose"), object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            self._hasObservedNotchLifecycle = true
            self._isNotchOpen = false
            self.lock.unlock()
        })

        tokens.append(wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: nil) { [weak self] _ in
            self?.setScreenAwake(false)
        })
        tokens.append(wnc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
            self?.setScreenAwake(false)
        })
        tokens.append(wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.setScreenAwake(true)
        })
        tokens.append(wnc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.setScreenAwake(true)
        })
        tokens.append(nc.addObserver(forName: NSNotification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            self.lock.lock()
            self._isLowPowerMode = lowPower
            self.lock.unlock()
        })
    }

    private func setScreenAwake(_ awake: Bool) {
        lock.lock()
        let wasAwake = _isScreenAwake
        _isScreenAwake = awake
        lock.unlock()
        if awake && !wasAwake { resume() }
    }

    /// Widgets stop their timers while they can't be seen, and start them again on this.
    func resume() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didBecomeActiveNotification, object: self)
        }
    }

    var isScreenAwake: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isScreenAwake
    }

    var isNotchOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isNotchOpen
    }

    var isLowPowerMode: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isLowPowerMode
    }

    /// Returns true if periodic background polling should proceed right now.
    /// - Always returns false while the screen/Mac is asleep.
    /// - When running in Notch mode without a physical Touch Bar (and once Notch lifecycle is active),
    ///   returns false while the Notch is collapsed so idle CPU stays at 0%.
    /// - For Touch Bar mode or headless unit checks before the simulator has been opened/closed,
    ///   remains allowed while the screen is awake.
    func shouldPoll(whenNotchCollapsedAllowIfTouchBar: Bool = true) -> Bool {
        lock.lock()
        let awake = _isScreenAwake
        let notchOpen = _isNotchOpen
        let observedLifecycle = _hasObservedNotchLifecycle
        lock.unlock()

        guard awake else { return false }
        if notchOpen { return true }
        if observedLifecycle && AppSettings.simulatorEnabled && AppSettings.simulatorMode == "notch" && !StudioHardware.hasPhysicalTouchBar {
            return false
        }
        return whenNotchCollapsedAllowIfTouchBar
    }

    /// Scales a base interval under Low Power Mode to save battery.
    func adaptiveInterval(base: TimeInterval, lowPowerMultiplier: Double = 2.5) -> TimeInterval {
        isLowPowerMode ? base * lowPowerMultiplier : base
    }
}

/// A row of a glass pop-up that keeps one control at its end at rest. The others show while the
/// pointer is on it or the keyboard is in it, and stay within reach of the keyboard and VoiceOver
/// the whole time.
class NotchQuietRow: NSView {
    /// As under the pointer.
    var isPointedAt = false { didSet { show() } }
    private var hasFocus = false { didSet { show() } }
    private var quiet: [NSView] = [], covered: [NSView] = []
    private var shown: [NSLayoutConstraint] = [], resting: [NSLayoutConstraint] = []
    private var focus: NSKeyValueObservation?
    private var area: NSTrackingArea?

    /// `views` show only on demand, standing where `covered` rests. `shown` and `resting` are the
    /// constraints for either state.
    func keepQuiet(_ views: [NSView], covering covered: [NSView] = [], shown: [NSLayoutConstraint] = [], resting: [NSLayoutConstraint] = []) {
        (quiet, self.covered, self.shown, self.resting) = (views, covered, shown, resting)
        show()
    }

    private func show() {
        guard !quiet.isEmpty else { return }
        let on = isPointedAt || hasFocus
        // Clear, not hidden: the keyboard and VoiceOver go on finding them.
        for (views, alpha) in [(quiet, CGFloat(on ? 1 : 0)), (covered, on ? 0 : 1)] {
            for view in views where view.alphaValue != alpha {
                let from = view.layer?.presentation()?.opacity ?? Float(view.alphaValue)
                view.alphaValue = alpha
                guard window?.isVisible == true, let layer = view.layer else { continue }
                let fade = NotchMotion.hover.animation("opacity")
                fade.fromValue = from
                layer.add(fade, forKey: "quiet")
            }
        }
        NSLayoutConstraint.deactivate(on ? resting : shown)
        NSLayoutConstraint.activate(on ? shown : resting)
        NotchPopoverMotion.ease(self, "backgroundColor", to: NSColor(white: 1, alpha: on ? 0.1 : 0).cgColor, NotchMotion.hover)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focus = window?.observe(\.firstResponder, options: [.initial, .new]) { [weak self] window, _ in
            guard let self else { return }
            self.hasFocus = (window.firstResponder as? NSView)?.isDescendant(of: self) == true
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
}

// MARK: - Consistent Notch Popover Design Tokens & Helpers

enum NotchPopoverStyle {
    // MARK: Width Classes
    static let compactWidth: CGFloat = 288
    static let standardWidth: CGFloat = 352
    static let listWidth: CGFloat = 384

    // MARK: Concentric Radius Scale (matches Studio CSS 1:1)
    static let shellRadius: CGFloat = 20
    static let containerRadius: CGFloat = 14
    static let cardCornerRadius: CGFloat = containerRadius
    static let groupRadius: CGFloat = 12
    // Liquid Glass rounds controls the way its pop-ups are round: buttons are capsules.
    static var controlRadius: CGFloat { NotchGlass.isOn ? 12 : 8 }
    static var rowCornerRadius: CGFloat { controlRadius }
    static var buttonCornerRadius: CGFloat { controlRadius }
    static var compactRadius: CGFloat { NotchGlass.isOn ? 12 : 6 }
    static let microRadius: CGFloat = 4
    static let badgeCornerRadius: CGFloat = microRadius

    // Backwards-compatible aliases
    static let cornerRadius: CGFloat = containerRadius
    static var controlCornerRadius: CGFloat { controlRadius }

    // MARK: Standardized Metrics
    // In a glass pop-up, highlights and fields stand 8 from the edge, round with its corner, and
    // every word, glyph and picture on one line 16 from it, the top one included.
    static var contentInset: CGFloat { NotchGlass.isOn ? 8 : 12 }
    static var padding: CGFloat { contentInset }
    /// The left and right edge of words that no highlight pads.
    static var textInset: CGFloat { NotchGlass.isOn ? 16 : 12 }
    /// What a bare label inside a container at `contentInset` adds to reach that edge.
    static var bareInset: CGFloat { textInset - contentInset }
    /// How far in a row or card holds its words: `plain`, or in glass what reaches the one edge.
    static func rowPad(_ plain: CGFloat) -> CGFloat { NotchGlass.isOn ? bareInset : plain }
    static var headerHeight: CGFloat { NotchGlass.isOn ? 38 : 36 }
    // One rhythm in a glass pop-up: a row of one line is 30, of two 44, of a slider 34, and the
    // sections stand 12 apart. Other looks keep what each pop-up had.
    /// A long name is cut at its tail, so the pop-up keeps its width. Pointing at it gives
    /// the whole name, which VoiceOver reads in any case.
    static func truncatesName(_ label: NSTextField) {
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.toolTip = label.stringValue
    }

    static let sectionSpacing: CGFloat = 8
    static var rowHeight: CGFloat { line(34) }
    static func line(_ plain: CGFloat) -> CGFloat { NotchGlass.isOn ? 30 : plain }
    static func tallLine(_ plain: CGFloat) -> CGFloat { NotchGlass.isOn ? 44 : plain }
    static func sliderLine(_ plain: CGFloat) -> CGFloat { NotchGlass.isOn ? 34 : plain }
    /// Rows of that rhythm touch.
    static func rowGap(_ plain: CGFloat) -> CGFloat { NotchGlass.isOn ? 0 : plain }
    static var footerHeight: CGFloat { NotchGlass.isOn ? 44 : 36 }
    /// What a glass pop-up keeps under its last control or words, as it does beside them.
    static let bottomRoom: CGFloat = 14
    /// Every labeled button in a popover is one of these two heights.
    static let actionButtonHeight: CGFloat = 28
    static let compactButtonHeight: CGFloat = 24
    static let separatorHeight: CGFloat = 0.5
    static let maxScrollableListHeight: CGFloat = 320

    // MARK: Fitting on screen
    /// How far below the top of the screen a notch pop-up starts.
    static let notchDropHeight: CGFloat = 110
    /// The popover's arrow and a little air above the Dock.
    static let popoverChrome: CGFloat = 22

#if STUDIO_SELF_TEST
    static var checksScreen: (frame: NSRect, visible: NSRect)?
#endif

    /// The tallest a pop-up can be and still hang below the notch, above the Dock.
    static var maxPopoverHeight: CGFloat {
#if STUDIO_SELF_TEST
        if let screen = checksScreen { return maxPopoverHeight(screenFrame: screen.frame, visibleFrame: screen.visible) }
#endif
        // A pop-up opens from a click, so the pointer is on its screen.
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return 560 }
        return maxPopoverHeight(screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
    }

    static func maxPopoverHeight(screenFrame: NSRect, visibleFrame: NSRect) -> CGFloat {
        max(240, screenFrame.maxY - notchDropHeight - visibleFrame.minY - popoverChrome)
    }

    /// A scrolling list gives up height before the rest of its pop-up goes off screen.
    /// `chrome` is everything in the pop-up that isn't the list.
    static func listHeightLimit(_ preferred: CGFloat, chrome: CGFloat) -> CGFloat {
        max(96, min(preferred, maxPopoverHeight - chrome))
    }

    // Notch Strip / Wing Metrics
    static let wingHeight: CGFloat = 28
    static let mainControlHeight: CGFloat = 30
    static let minIconControlWidth: CGFloat = 30
    static let controlSpacing: CGFloat = 6
    static let controlHorizontalPadding: CGFloat = 10
    static let symbolToLabelGap: CGFloat = 5
    static let symbolPointSize: CGFloat = 13

    // MARK: Typography
    /// In a glass pop-up only a title or a big result is heavier than the rest, as in Apple's.
    static func weight(_ elsewhere: NSFont.Weight, glass: NSFont.Weight = .regular) -> NSFont.Weight {
        NotchGlass.isOn ? glass : elsewhere
    }
    static var titleFont: NSFont { NSFont.systemFont(ofSize: 13, weight: .semibold) }
    static var bodyFont: NSFont { NSFont.systemFont(ofSize: 12, weight: .regular) }
    static var bodyMediumFont: NSFont { NSFont.systemFont(ofSize: 12, weight: weight(.medium)) }
    static var secondaryFont: NSFont { NSFont.systemFont(ofSize: 11, weight: .regular) }
    static var hintFont: NSFont { NSFont.systemFont(ofSize: 10.5, weight: .regular) }
    static var monoMetricFont: NSFont { NSFont.monospacedDigitSystemFont(ofSize: 12, weight: weight(.medium)) }
    static var mainActionFont: NSFont { NSFont.systemFont(ofSize: 12, weight: .medium) }
    static var wingLabelFont: NSFont { NSFont.systemFont(ofSize: 11.5, weight: .medium) }

    // MARK: Colors
    static var accent: NSColor { NotchPalette.current.rim }
    /// The corner macOS gives a pop-up.
    static let glassRadius: CGFloat = 20
    /// Behind a whole pop-up. With Liquid Glass it is a module of its own: the same glass, rim
    /// and dark as on the bar, following the same slider.
    static func surface(_ root: NSView) {
        root.wantsLayer = true
        guard NotchGlass.isOn else {
            root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor
            return
        }
        var module = NotchGlassModule(.plain)
        (module.radius, module.dense) = (glassRadius, true)
        let glass = NotchGlass.show(module, in: root)
        root.addSubview(NotchSelectionColor())
        // Pinned, as a pop-up that sizes itself can leave a resizing mask behind.
        glass.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: root.leadingAnchor), glass.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            glass.topAnchor.constraint(equalTo: root.topAnchor), glass.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
    }
    /// Rows sit directly on glass, with no card of their own.
    static var surfaceFill: NSColor { NotchGlass.isOn ? .clear : NSColor(white: 1.0, alpha: 0.06) }
    static var surfaceHoverFill: NSColor { NSColor(white: 1.0, alpha: 0.13) }
    static var cardBorderColor: NSColor { outline(NSColor(white: 1.0, alpha: 0.10)) }
    static var activeFill: NSColor { accent.withAlphaComponent(NotchGlass.isOn ? 0.16 : 0.22) }
    /// A few choices of which one is on: one segmented control in glass, the buttons themselves elsewhere.
    static func choices(_ buttons: [FirstMouseButton]) -> [NSView] {
        NotchGlass.isOn ? [NotchSegments(buttons)] : buttons
    }
    /// Selected words wear the accent in any window, not a gray box.
    static func accentSelection(_ textView: NSTextView?) {
        guard let textView, let container = textView.textContainer, !(textView.layoutManager is NotchSelectionLayout) else { return }
        container.replaceLayoutManager(NotchSelectionLayout())
    }
    /// A checkbox, in glass a setting with a small switch at the end of its row.
    static func checkbox(_ title: String, target: AnyObject? = nil, action: Selector? = nil) -> FirstMouseButton {
        guard NotchGlass.isOn else { return FirstMouseButton(checkboxWithTitle: title, target: target, action: action) }
        let button = NotchSwitchButton(checkboxWithTitle: title, target: target, action: action)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setAccessibilitySubrole(NSAccessibility.Subrole(rawValue: "AXSwitch"))
        return button
    }
    /// The words of a row's checkbox: in glass a row like any other, elsewhere a small quiet one.
    static func checkboxWords(_ title: String) -> NSAttributedString {
        NSAttributedString(string: title, attributes: [.font: NotchGlass.isOn ? bodyFont : secondaryFont,
                                                       .foregroundColor: NotchGlass.isOn ? primaryText : secondaryText])
    }
    /// A ring, or a white disc with a dark check. The clear strip after it parts it from the words.
    fileprivate static func ring(done: Bool, height: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: 21, height: height), flipped: true) { _ in
            let rect = NSRect(x: 0, y: 0, width: 16, height: 16)
            guard done else {
                NSColor(white: 1, alpha: 0.55).setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1.25, dy: 1.25))
                ring.lineWidth = 1.5
                ring.stroke()
                return true
            }
            NSColor.white.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor(white: 0.12, alpha: 1).setStroke()
            let check = NSBezierPath()
            check.move(to: NSPoint(x: 4.5, y: 7.8))
            check.line(to: NSPoint(x: 7, y: 10.4))
            check.line(to: NSPoint(x: 11.5, y: 5.4))
            (check.lineWidth, check.lineCapStyle, check.lineJoinStyle) = (1.8, .round, .round)
            check.stroke()
            return true
        }
    }
    static var selectedFill: NSColor { activeFill }
    static var selectedStroke: NSColor { outline(accent.withAlphaComponent(0.90)) }
    /// Nothing in a Liquid Glass pop-up is an outlined box.
    static func outline(_ color: NSColor) -> NSColor { NotchGlass.isOn ? .clear : color }
    /// Small words in red, orange or green, as light as they must be to read on glass over white.
    /// Where a dot carries the color, the dot takes the system's own.
    static func state(_ color: NSColor, dot: Bool = false) -> NSColor {
        guard !dot, NotchGlass.isOn, let base = color.usingColorSpace(.sRGB) else { return color }
        for share in stride(from: 0.6, to: 1, by: 0.04) {
            if let made = base.blended(withFraction: share, of: .white), NotchGlass.luminance(made) >= 0.79 { return made }
        }
        return .white
    }
    /// On glass a warning is said in white words, with a small dot of the system's own color
    /// before them. Elsewhere the words take the color.
    static func warn(_ label: NSTextField, _ words: String, _ color: NSColor) {
        guard NotchGlass.isOn else {
            label.stringValue = words
            label.textColor = color
            return
        }
        let paragraph = NSMutableParagraphStyle()
        (paragraph.alignment, paragraph.lineBreakMode) = (label.alignment, label.lineBreakMode)
        let font = label.font ?? secondaryFont
        let made = NSMutableAttributedString(string: "\u{25CF} ", attributes: [.foregroundColor: color, .font: NSFont.systemFont(ofSize: 7), .baselineOffset: 1])
        made.append(NSAttributedString(string: words.trimmingCharacters(in: .whitespaces), attributes: [.foregroundColor: primaryText, .font: font]))
        made.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: made.length))
        label.attributedStringValue = made
        label.setAccessibilityValue(words)
    }
    /// A small dot of a system color, to go before a button's words.
    static func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 6, height: 6), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
    }
    /// Fills the one button that is the thing to do.
    static var prominent: NSColor { NotchGlass.isOn ? NotchGlass.accent : accent }
    /// A pop-up from the menu bar has no arrow. On glass AppKit's own animation stays off: it
    /// scales the pop-up, and under a transform the shade over the glass turns solid white.
    /// `NotchPopover` moves it instead, by its frame.
    static func dress(_ popover: NSPopover) {
        guard NotchGlass.isOn else { return }
        popover.animates = false
        guard popover.responds(to: NSSelectorFromString("setShouldHideAnchor:")) else { return }
        popover.setValue(true, forKey: "shouldHideAnchor")
    }
    static var wingRestingFill: NSColor { NSColor(white: 0.0, alpha: 0.34) }
    static var mainRowRestingFill: NSColor { NSColor(white: 1.0, alpha: 0.08) }
    static var hoverFill: NSColor { NSColor(white: 1.0, alpha: 0.13) }
    static var hairlineColor: NSColor { NSColor(white: 1.0, alpha: 0.09) }
    /// Parts a glass pop-up's groups, from margin to margin, as in Control Center's panels.
    static var dividerColor: NSColor { NotchGlass.isOn ? NSColor(white: 1, alpha: 0.12) : hairlineColor }
    /// Glass over a white page is a middling gray, so words on it are whiter than elsewhere.
    static var primaryText: NSColor { NSColor(white: 1.0, alpha: NotchGlass.isOn ? 1 : 0.94) }
    // Over a white page a glass pop-up is mid gray, where 0.62 would not read.
    static var secondaryText: NSColor { NSColor(white: 1.0, alpha: NotchGlass.isOn ? 0.8 : 0.62) }
    static var mutedHintText: NSColor { NSColor.white.withAlphaComponent(NotchGlass.isOn ? 0.8 : 0.56) }
    static var destructiveTint: NSColor { NSColor.systemRed.withAlphaComponent(0.92) }
    static var destructiveFill: NSColor { NSColor.systemRed.withAlphaComponent(0.16) }

    /// `.primary` is a solid fill: the one thing to do here. `active: true` is a tinted
    /// outline: this choice is on. Keep the two apart.
    enum ActionButtonStyle {
        case primary
        case secondary
        case compact
        case destructive
        case ghost
    }

    // MARK: Glass Rows

    /// On glass, what acts on the whole pop-up is a plain row of words, as "Wi-Fi Settings" is
    /// in Control Center, lit only under the pointer.
    static func plainRow(_ button: FirstMouseButton) {
        guard NotchGlass.isOn else { return }
        button.isBordered = false
        button.image = nil
        button.imagePosition = .noImage
        button.alignment = .left
        let paragraph = NSMutableParagraphStyle()
        (paragraph.firstLineHeadIndent, paragraph.lineBreakMode) = (bareInset, .byTruncatingTail)
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [.font: bodyFont, .foregroundColor: primaryText, .paragraphStyle: paragraph])
        button.wantsLayer = true
        button.layer?.cornerRadius = 8
        button.layer?.cornerCurve = .continuous
        button.layer?.borderWidth = 0
        button.layer?.backgroundColor = NSColor.clear.cgColor
        (button.restingBorderColor, button.hoverBorderColor) = (.clear, .clear)
        (button.restingBackgroundColor, button.hoverBackgroundColor, button.pressedBackgroundColor) = (.clear, hoverFill, NSColor(white: 1, alpha: 0.2))
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    /// The round disc before a choice that has an icon, as in Control Center's Sound panel:
    /// white with a dark glyph when it is the one, else faint with a white glyph.
    static func disc(_ symbol: String, chosen: Bool) -> NSImage {
        NSImage(size: NSSize(width: 26, height: 26), flipped: false) { rect in
            NSColor(white: 1, alpha: chosen ? 1 : 0.16).setFill()
            NSBezierPath(ovalIn: rect).fill()
            let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                .applying(.init(paletteColors: [chosen ? NSColor(white: 0.12, alpha: 1) : .white]))
            if let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
                let fit = min(1, 18 / max(glyph.size.width, glyph.size.height))
                let size = NSSize(width: glyph.size.width * fit, height: glyph.size.height * fit)
                glyph.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            }
            return true
        }
    }

    // MARK: Hairline Divider & Card Container

    /// Standard 0.5pt horizontal hairline divider (`white 9%`) for Notch popovers.
    static func makeDivider() -> NSView {
        let line = NotchGlass.isOn ? NotchHairline() : NSView()
        line.wantsLayer = true
        if !NotchGlass.isOn { line.layer?.backgroundColor = dividerColor.cgColor }
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: separatorHeight).isActive = true
        return line
    }

    /// Backwards-compatible alias for `makeDivider()`.
    static func makeHairline() -> NSView {
        makeDivider()
    }

    /// Concentric subtle dark surface container (`14pt` or `12pt` radius, `white 6%` fill + `0.5pt` `white 10%` border).
    static func makeCardContainer(cornerRadius: CGFloat = containerRadius) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = cornerRadius
        card.layer?.cornerCurve = .continuous
        card.layer?.backgroundColor = surfaceFill.cgColor
        card.layer?.borderWidth = separatorHeight
        card.layer?.borderColor = cardBorderColor.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        return card
    }

    // MARK: Action & Overflow Buttons

    /// Consistent unified action button built on `FirstMouseButton` with concentric `8pt` / `6pt` radii.
    static func makeActionButton(
        title: String,
        symbolName: String? = nil,
        style: ActionButtonStyle = .secondary,
        target: AnyObject? = nil,
        action: Selector? = nil
    ) -> FirstMouseButton {
        let btn = FirstMouseButton(title: title, target: target, action: action)
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerCurve = .continuous
        btn.layer?.masksToBounds = true
        btn.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        btn.imageHugsTitle = true
        btn.translatesAutoresizingMaskIntoConstraints = false

        let pointSize: CGFloat = (style == .compact) ? 11 : 12
        if let symbolName, let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: title.isEmpty ? symbolName : title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            let styled = img.withSymbolConfiguration(cfg) ?? img
            styled.isTemplate = true
            btn.image = styled
        }

        styleActionButton(btn, style: style)
        if style == .compact {
            btn.horizontalPadding = title.isEmpty ? 5 : 8
            btn.buttonHeight = compactButtonHeight
        } else {
            btn.horizontalPadding = title.isEmpty ? 6 : controlHorizontalPadding
            btn.buttonHeight = actionButtonHeight
        }
        return btn
    }

    /// Updates colors, border, font, and hover states on a button for a given `ActionButtonStyle`.
    static func styleActionButton(_ btn: NSButton, style: ActionButtonStyle, active: Bool = false) {
        btn.wantsLayer = true
        btn.layer?.cornerCurve = .continuous

        var radius: CGFloat
        let fontSize: CGFloat
        let fontWeight: NSFont.Weight
        var restingBg: NSColor
        var hoverBg: NSColor
        var pressedBg: NSColor
        var borderWidth: CGFloat
        var restingBorder: NSColor
        var hoverBorder: NSColor
        var tint: NSColor

        switch style {
        case .primary:
            radius = controlRadius
            fontSize = 12
            fontWeight = weight(.semibold, glass: .medium)
            restingBg = prominent
            hoverBg = prominent.blended(withFraction: 0.22, of: .white) ?? prominent
            pressedBg = prominent.blended(withFraction: 0.18, of: .black) ?? prominent
            borderWidth = 0
            restingBorder = .clear
            hoverBorder = .clear
            // As macOS's own prominent buttons: white on the accent in glass.
            tint = NotchGlass.isOn ? NotchGlass.onAccent : NSColor(white: 0.05, alpha: 1.0)
        case .secondary:
            radius = controlRadius
            fontSize = 12
            fontWeight = active ? weight(.semibold, glass: .medium) : .medium
            restingBg = active ? selectedFill : mainRowRestingFill
            hoverBg = active ? accent.withAlphaComponent(0.28) : hoverFill
            pressedBg = active ? accent.withAlphaComponent(0.34) : NSColor(white: 1.0, alpha: 0.18)
            borderWidth = active ? 1.0 : separatorHeight
            restingBorder = active ? selectedStroke : NSColor(white: 1.0, alpha: 0.12)
            hoverBorder = active ? accent : NSColor(white: 1.0, alpha: 0.22)
            tint = active ? accent : primaryText
        case .compact:
            radius = compactRadius
            fontSize = 11
            fontWeight = active ? weight(.semibold, glass: .medium) : .medium
            restingBg = active ? selectedFill : NSColor(white: 1.0, alpha: 0.07)
            hoverBg = active ? accent.withAlphaComponent(0.28) : hoverFill
            pressedBg = active ? accent.withAlphaComponent(0.34) : NSColor(white: 1.0, alpha: 0.18)
            borderWidth = active ? 1.0 : separatorHeight
            restingBorder = active ? selectedStroke : cardBorderColor
            hoverBorder = active ? accent : NSColor(white: 1.0, alpha: 0.20)
            tint = active ? accent : primaryText
        case .destructive:
            radius = controlRadius
            fontSize = 12
            fontWeight = .medium
            restingBg = destructiveFill
            hoverBg = NSColor.systemRed.withAlphaComponent(0.24)
            pressedBg = NSColor.systemRed.withAlphaComponent(0.32)
            borderWidth = separatorHeight
            restingBorder = NSColor.systemRed.withAlphaComponent(0.42)
            hoverBorder = NSColor.systemRed.withAlphaComponent(0.68)
            tint = destructiveTint
        case .ghost:
            radius = compactRadius
            fontSize = 11.5
            fontWeight = active ? weight(.semibold, glass: .medium) : .medium
            restingBg = active ? NSColor(white: 1.0, alpha: 0.10) : .clear
            hoverBg = NSColor(white: 1.0, alpha: 0.09)
            pressedBg = NSColor(white: 1.0, alpha: 0.14)
            borderWidth = 0
            restingBorder = .clear
            hoverBorder = .clear
            tint = active ? accent : secondaryText
        }

        if NotchGlass.isOn {
            // A capsule with no outline; a choice that is on is only lighter.
            radius = (style == .compact || style == .ghost ? compactButtonHeight : actionButtonHeight) / 2
            (borderWidth, restingBorder, hoverBorder) = (0, .clear, .clear)
            switch style {
            case .primary: break
            case .destructive:
                (restingBg, hoverBg, pressedBg) = (NSColor(white: 1, alpha: 0.1), NSColor(white: 1, alpha: 0.16), NSColor(white: 1, alpha: 0.2))
                // Its words stay white; a dot or its own symbol says it in red.
                tint = primaryText
            case .secondary, .compact:
                restingBg = NSColor(white: 1, alpha: active ? 0.22 : 0.1)
                (hoverBg, pressedBg) = (NSColor(white: 1, alpha: active ? 0.28 : 0.16), NSColor(white: 1, alpha: 0.32))
            case .ghost: break
            }
            if (btn as? FirstMouseButton)?.isRound == true {
                radius = headerButtonSize / 2
                (restingBg, hoverBg, pressedBg) = (NSColor(white: 1, alpha: 0.1), NSColor(white: 1, alpha: 0.18), NSColor(white: 1, alpha: 0.32))
            }
        }

        btn.layer?.cornerRadius = radius
        btn.layer?.backgroundColor = restingBg.cgColor
        btn.layer?.borderWidth = borderWidth
        btn.layer?.borderColor = restingBorder.cgColor
        btn.contentTintColor = tint

        let font = NSFont.systemFont(ofSize: fontSize, weight: fontWeight)
        btn.font = font
        if !btn.title.isEmpty {
            // On glass a button that removes is red only in its symbol; small red words read badly.
            let words = NotchGlass.isOn && style == .destructive ? primaryText : tint
            btn.attributedTitle = NSAttributedString(
                string: btn.title,
                attributes: [.foregroundColor: words, .font: font]
            )
        }

        if let firstMouse = btn as? FirstMouseButton {
            firstMouse.restingBackgroundColor = restingBg
            firstMouse.hoverBackgroundColor = hoverBg
            firstMouse.pressedBackgroundColor = pressedBg
            firstMouse.restingBorderColor = restingBorder
            firstMouse.hoverBorderColor = hoverBorder
            // A new title would otherwise be drawn across a round button's glyph.
            if firstMouse.isRound { firstMouse.imagePosition = .imageOnly }
        }
        settle(btn, active: active)
    }

    private static func settle(_ btn: NSButton, active: Bool) {
        guard let button = btn as? FirstMouseButton else { return }
        button.isChosen = active
        button.segments?.show(button)
    }

    private static let headerButtonSize: CGFloat = 28

    /// In glass a header has one kind of button: a round one for a glyph, a capsule for words.
    private static func headerStyle(_ view: NSView) {
        // A button with no fill of its own is a line of words, such as the mixer's note.
        guard let button = view as? FirstMouseButton, button.restingBackgroundColor != nil else { return }
        guard button.title.isEmpty || button.imagePosition == .imageOnly else { return styleActionButton(button, style: .compact) }
        NSLayoutConstraint.deactivate(button.constraints.filter {
            $0.secondItem == nil && ($0.firstAttribute == .width || $0.firstAttribute == .height)
        })
        (button.isRound, button.horizontalPadding, button.buttonHeight) = (true, 0, headerButtonSize)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: headerButtonSize),
            button.heightAnchor.constraint(equalToConstant: headerButtonSize),
        ])
        // The button is the circle; a glyph with one of its own would be a second.
        if button.image?.accessibilityDescription == "ellipsis.circle", let dots = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: button.toolTip) {
            button.image = dots.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        }
        styleActionButton(button, style: .secondary)
    }

    /// Clean overflow menu button (`ellipsis.circle`) so popovers avoid cramming inline row buttons.
    static func makeOverflowMenuButton(
        symbolName: String = "ellipsis.circle",
        accessibilityLabel: String = "More Actions",
        menuBuilder: @escaping () -> NSMenu
    ) -> FirstMouseButton {
        let handler = OverflowMenuButtonHandler(menuBuilder: menuBuilder)
        let btn = makeOverflowMenuButton(
            symbolName: symbolName,
            accessibilityLabel: accessibilityLabel,
            target: handler,
            action: #selector(OverflowMenuButtonHandler.showMenu(_:))
        )
        objc_setAssociatedObject(btn, &overflowMenuHandlerKey, handler, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return btn
    }

    /// Target/action overload for overflow menu buttons (`ellipsis.circle`).
    static func makeOverflowMenuButton(
        symbolName: String = "ellipsis.circle",
        accessibilityLabel: String = "More Actions",
        target: AnyObject?,
        action: Selector?
    ) -> FirstMouseButton {
        let btn = makeActionButton(title: "", symbolName: symbolName, style: .ghost, target: target, action: action)
        btn.toolTip = accessibilityLabel
        btn.setAccessibilityLabel(accessibilityLabel)
        btn.horizontalPadding = 0
        btn.buttonHeight = 24
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 24),
            btn.heightAnchor.constraint(equalToConstant: 24),
        ])
        return btn
    }

    /// Consistent pill button with active/inactive styling and optional SF Symbol.
    static func makePillButton(
        title: String,
        symbol: String? = nil,
        active: Bool = false,
        fontSize: CGFloat = 11,
        target: AnyObject?,
        action: Selector?
    ) -> FirstMouseButton {
        let btn = FirstMouseButton(title: title, target: target, action: action)
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = controlRadius
        btn.layer?.cornerCurve = .continuous
        btn.layer?.masksToBounds = true
        btn.font = NSFont.systemFont(ofSize: fontSize, weight: active ? weight(.semibold, glass: .medium) : .medium)
        btn.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title.isEmpty ? symbol : title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: fontSize, weight: .medium)
            let styled = img.withSymbolConfiguration(cfg) ?? img
            styled.isTemplate = true
            btn.image = styled
        }
        stylePillButton(btn, active: active)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    static func stylePillButton(_ btn: NSButton, active: Bool) {
        btn.wantsLayer = true
        btn.layer?.cornerRadius = controlRadius
        btn.layer?.cornerCurve = .continuous
        let glass = NotchGlass.isOn
        let restingBg = glass ? NSColor(white: 1, alpha: active ? 0.22 : 0.1) : active ? selectedFill : mainRowRestingFill
        let hoverBg = active ? accent.withAlphaComponent(0.28) : hoverFill
        let border = outline(active ? selectedStroke : NSColor(white: 1.0, alpha: 0.10))
        if glass { btn.layer?.cornerRadius = btn.bounds.height > 0 ? btn.bounds.height / 2 : compactButtonHeight / 2 }
        btn.layer?.backgroundColor = restingBg.cgColor
        btn.layer?.borderWidth = active ? 1.0 : separatorHeight
        btn.layer?.borderColor = border.cgColor
        btn.contentTintColor = active && !glass ? accent : primaryText
        let title = btn.title
        if !title.isEmpty {
            let color = active && !glass ? accent : primaryText
            let font = btn.font ?? NSFont.systemFont(ofSize: 11, weight: active ? weight(.semibold, glass: .medium) : .medium)
            btn.attributedTitle = NSAttributedString(
                string: title,
                attributes: [.foregroundColor: color, .font: font]
            )
        }
        if let firstMouse = btn as? FirstMouseButton {
            firstMouse.restingBackgroundColor = restingBg
            firstMouse.hoverBackgroundColor = hoverBg
            firstMouse.pressedBackgroundColor = active ? accent.withAlphaComponent(0.34) : NSColor(white: 1.0, alpha: 0.18)
            firstMouse.restingBorderColor = border
            firstMouse.hoverBorderColor = outline(active ? accent : NSColor(white: 1.0, alpha: 0.20))
        }
        settle(btn, active: active)
    }

    /// On glass a button as wide as its pop-up is white glass; the accent is for small ones.
    /// Call again after restyling it.
    static func widen(_ button: FirstMouseButton) {
        guard NotchGlass.isOn else { return }
        button.restingBackgroundColor = NSColor(white: 1, alpha: 0.2)
        button.hoverBackgroundColor = NSColor(white: 1, alpha: 0.26)
        button.pressedBackgroundColor = NSColor(white: 1, alpha: 0.32)
        button.contentTintColor = primaryText
    }

    /// Tiny muted keyboard shortcut hint pill (e.g. "↵", "⌘C", "ESC").
    static func makeKeyHint(_ keys: String) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = microRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.backgroundColor = (NotchGlass.isOn ? surfaceFill : NSColor(white: 1.0, alpha: 0.07)).cgColor
        container.layer?.borderWidth = separatorHeight
        container.layer?.borderColor = outline(NSColor(white: 1.0, alpha: 0.14)).cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: keys)
        label.font = NotchGlass.isOn ? NSFont.systemFont(ofSize: 10.5) : NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)
        label.textColor = mutedHintText
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: NotchGlass.isOn ? 0 : 4),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: NotchGlass.isOn ? 0 : -4),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -1.5),
        ])
        return container
    }

    // MARK: Header, Empty State & Footer

    /// A button with no box on glass has its own margin, which the edge takes up, so that its
    /// word or glyph stands on the line.
    private static func headerTrailing(_ last: NSView?) -> CGFloat {
        guard NotchGlass.isOn, let button = last as? FirstMouseButton else { return -textInset }
        if button.isRound { return -textInset }
        guard (button.restingBackgroundColor?.alphaComponent ?? 0) == 0 else { return -textInset }
        return button.title.isEmpty ? -contentInset - 4 : -contentInset
    }

    /// Crisp 36pt unified popover header with 13pt semibold title, optional subtle subtitle,
    /// trailing controls, and optional 0.5pt hairline bottom divider.
    static func makeHeader(
        title: String,
        subtitle: String? = nil,
        trailingViews: [NSView] = [],
        showsDivider: Bool = true
    ) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.heightAnchor.constraint(equalToConstant: headerHeight).isActive = true

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(row)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = titleFont
        titleLabel.textColor = primaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        row.addArrangedSubview(titleLabel)

        if let subtitle, !subtitle.isEmpty {
            let sub = NSTextField(labelWithString: subtitle)
            sub.font = secondaryFont
            sub.textColor = secondaryText
            sub.lineBreakMode = .byTruncatingTail
            row.addArrangedSubview(sub)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        for view in trailingViews {
            if NotchGlass.isOn { headerStyle(view) }
            row.addArrangedSubview(view)
        }

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: textInset),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: headerTrailing(trailingViews.last)),
            row.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])

        if showsDivider {
            let divider = makeDivider()
            container.addSubview(divider)
            NSLayoutConstraint.activate([
                divider.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                divider.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                divider.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        return container
    }

    /// Backwards-compatible popover header bar with optional leading SF Symbol.
    static func makeHeader(
        title: String,
        symbol: String? = nil,
        subtitle: String? = nil,
        trailing: [NSView] = []
    ) -> NSView {
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.heightAnchor.constraint(equalToConstant: headerHeight).isActive = true

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(row)

        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
            let iv = NSImageView(image: img.withSymbolConfiguration(cfg) ?? img)
            iv.contentTintColor = accent
            iv.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                iv.widthAnchor.constraint(equalToConstant: 14),
                iv.heightAnchor.constraint(equalToConstant: 14),
            ])
            row.addArrangedSubview(iv)
        }

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = titleFont
        titleLabel.textColor = primaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        row.addArrangedSubview(titleLabel)

        if let subtitle, !subtitle.isEmpty {
            let sub = NSTextField(labelWithString: subtitle)
            sub.font = secondaryFont
            sub.textColor = secondaryText
            sub.lineBreakMode = .byTruncatingTail
            row.addArrangedSubview(sub)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        for view in trailing {
            if NotchGlass.isOn { headerStyle(view) }
            row.addArrangedSubview(view)
        }

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: textInset),
            row.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -textInset),
            row.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ])
        return bar
    }

    /// Clean centered empty state with subtle SF Symbol, guidance text, and one optional primary action.
    static func makeEmptyState(
        symbolName: String,
        title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        target: AnyObject? = nil,
        action: Selector? = nil
    ) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
            let iv = NSImageView(image: img.withSymbolConfiguration(cfg) ?? img)
            iv.contentTintColor = NSColor(white: 1.0, alpha: NotchGlass.isOn ? 0.8 : 0.36)
            stack.addArrangedSubview(iv)
        }

        let titleField = NSTextField(labelWithString: title)
        titleField.font = bodyMediumFont
        titleField.textColor = secondaryText
        titleField.alignment = .center
        stack.addArrangedSubview(titleField)

        if let subtitle, !subtitle.isEmpty {
            let subField = NSTextField(labelWithString: subtitle)
            subField.font = secondaryFont
            subField.textColor = mutedHintText
            subField.alignment = .center
            subField.maximumNumberOfLines = 2
            stack.addArrangedSubview(subField)
        }

        if let actionTitle, !actionTitle.isEmpty {
            let btn = makeActionButton(title: actionTitle, style: .primary, target: target, action: action)
            stack.addArrangedSubview(btn)
            stack.setCustomSpacing(10, after: stack.arrangedSubviews[stack.arrangedSubviews.count - 2])
        }
        return stack
    }

    /// Backwards-compatible centered empty-state view.
    static func makeEmptyState(symbol: String, title: String, subtitle: String? = nil) -> NSView {
        makeEmptyState(symbolName: symbol, title: title, subtitle: subtitle, actionTitle: nil, target: nil, action: nil)
    }

    /// Standardized footer bar with top 0.5pt hairline divider and leading/trailing view slots.
    static func makeFooterBar(
        leadingViews: [NSView] = [],
        trailingViews: [NSView] = [],
        showsDivider: Bool = true,
        leading: CGFloat? = nil
    ) -> NSView {
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.heightAnchor.constraint(equalToConstant: footerHeight).isActive = true

        if showsDivider {
            let divider = makeDivider()
            bar.addSubview(divider)
            NSLayoutConstraint.activate([
                divider.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                divider.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                divider.topAnchor.constraint(equalTo: bar.topAnchor),
            ])
        }

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(row)

        for view in leadingViews {
            row.addArrangedSubview(view)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        for view in trailingViews {
            row.addArrangedSubview(view)
        }

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: leading ?? textInset),
            row.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -textInset),
            NotchGlass.isOn ? row.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -bottomRoom)
                : row.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ])
        return bar
    }

    /// Backwards-compatible compact muted footer bar with keyboard hints on the left and actions on the right.
    static func makeFooterBar(hints: [(String, String)] = [], trailing: [NSView] = []) -> NSView {
        let hintViews: [NSView] = hints.map { key, desc in
            let group = NSStackView()
            group.orientation = .horizontal
            group.alignment = .centerY
            group.spacing = 3
            group.addArrangedSubview(makeKeyHint(key))
            let lbl = NSTextField(labelWithString: desc)
            lbl.font = hintFont
            lbl.textColor = mutedHintText
            group.addArrangedSubview(lbl)
            return group
        }
        return makeFooterBar(leadingViews: hintViews, trailingViews: trailing, showsDivider: false)
    }

    static func updatePopoverSize(
        for viewController: NSViewController,
        popover: NSPopover?,
        width: CGFloat,
        height: CGFloat,
        minHeight: CGFloat = 120,
        maxHeight: CGFloat? = nil
    ) {
        let clamped = min(maxHeight ?? maxPopoverHeight, max(minHeight, ceil(height)))
        resize(viewController, popover: popover, to: NSSize(width: width, height: clamped))
    }

    /// Resizes a pop-up. An open one goes there smoothly, without movement when Reduce Motion is
    /// on. That moves its frame and scales nothing.
    static func resize(_ viewController: NSViewController, popover: NSPopover?, to size: NSSize) {
        if let popover = popover as? NotchPopover, popover.isShown { return popover.resize(to: size, of: viewController) }
        if viewController.preferredContentSize != size { viewController.preferredContentSize = size }
        if let popover, popover.contentSize != size { popover.contentSize = size }
    }
}

// MARK: - Show More

/// The one row at the bottom of a pop-up that hides what most people rarely need.
final class NotchShowMoreButton: FirstMouseButton {
    override var shrinksWhenPressed: Bool { false }
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override func keyDown(with event: NSEvent) {
        // Space, Return and Enter.
        if [49, 36, 76].contains(Int(event.keyCode)) { return performClick(nil) }
        super.keyDown(with: event)
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: NotchPopoverStyle.controlRadius, yRadius: NotchPopoverStyle.controlRadius).fill()
    }
}

private final class NotchShowMoreLabels: NSView {
    override func hitTest(_: NSPoint) -> NSView? { nil }
}

final class NotchShowMore: NSStackView {
    static var rowHeight: CGFloat { NotchPopoverStyle.line(28) }
    private static let gap: CGFloat = 6
    /// Open or closed, for as long as Brim runs.
    private static var choices: [String: Bool] = [:]

    let button = NotchShowMoreButton(title: "", target: nil, action: nil)
    let content: NSView
    private let key: String
    private let summary: () -> String
    private let chevron = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let summaryLabel = NSTextField(labelWithString: "")
    private(set) var isExpanded: Bool
    /// The pop-up resizes itself here.
    var onToggle: () -> Void = {}
    /// What the row is called instead, where what it opens has a name of its own.
    var name: String? { didSet { refresh() } }

    /// `needsAttention` opens it whatever was last chosen: something hidden is running or wrong.
    /// `summary` names what is switched on inside, so closing never hides that.
    init(key: String, content: NSView, needsAttention: Bool = false, summary: @escaping () -> String = { "" }) {
        self.key = key
        self.content = content
        self.summary = summary
        isExpanded = needsAttention || (Self.choices[key] ?? false)
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = Self.gap
        translatesAutoresizingMaskIntoConstraints = false
        setHuggingPriority(.defaultHigh, for: .vertical)

        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = NotchPopoverStyle.controlRadius
        button.layer?.cornerCurve = .continuous
        button.restingBackgroundColor = .clear
        button.hoverBackgroundColor = NotchPopoverStyle.surfaceHoverFill
        button.pressedBackgroundColor = NSColor(white: 1.0, alpha: 0.16)
        button.focusRingType = .exterior
        button.target = self
        button.action = #selector(toggle)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setAccessibilityRole(.disclosureTriangle)
        if NotchGlass.isOn {
            button.hoverBackgroundColor = NotchPopoverStyle.hoverFill
            button.layer?.cornerRadius = 8
        }

        let labels = NotchShowMoreLabels()
        chevron.contentTintColor = NotchPopoverStyle.secondaryText
        chevron.setAccessibilityElement(false)
        titleLabel.font = NotchGlass.isOn ? NotchPopoverStyle.bodyFont : NotchPopoverStyle.bodyMediumFont
        titleLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.primaryText : NotchPopoverStyle.secondaryText
        summaryLabel.font = NotchPopoverStyle.secondaryFont
        summaryLabel.textColor = NotchPopoverStyle.mutedHintText
        summaryLabel.alignment = .right
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [labels, chevron, titleLabel, summaryLabel] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false }
        button.addSubview(labels)
        [chevron, titleLabel, summaryLabel].forEach { labels.addSubview($0) }
        // On glass it opens the pop-up's last group, under a hairline.
        if NotchGlass.isOn {
            let line = NotchPopoverStyle.makeDivider()
            addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
            setCustomSpacing(NotchPopoverStyle.sectionSpacing, after: line)
        }
        addArrangedSubview(button)
        content.translatesAutoresizingMaskIntoConstraints = false
        addArrangedSubview(content)

        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: Self.rowHeight),
            button.widthAnchor.constraint(equalTo: widthAnchor),
            content.widthAnchor.constraint(equalTo: widthAnchor),
            labels.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            labels.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            labels.topAnchor.constraint(equalTo: button.topAnchor),
            labels.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            chevron.centerYAnchor.constraint(equalTo: labels.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 12),
            chevron.heightAnchor.constraint(equalToConstant: 12),
            titleLabel.centerYAnchor.constraint(equalTo: labels.centerYAnchor),
            summaryLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),
            summaryLabel.centerYAnchor.constraint(equalTo: labels.centerYAnchor),
        ])
        // On glass a row like any other, its chevron at the right end.
        NSLayoutConstraint.activate(NotchGlass.isOn ? [
            titleLabel.leadingAnchor.constraint(equalTo: labels.leadingAnchor, constant: NotchPopoverStyle.bareInset),
            chevron.trailingAnchor.constraint(equalTo: labels.trailingAnchor, constant: -NotchPopoverStyle.bareInset),
            summaryLabel.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -6),
        ] : [
            chevron.leadingAnchor.constraint(equalTo: labels.leadingAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 6),
            summaryLabel.trailingAnchor.constraint(equalTo: labels.trailingAnchor, constant: -8),
        ])
        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The row, plus what it hides when open.
    var height: CGFloat {
        let above = NotchGlass.isOn ? NotchPopoverStyle.separatorHeight + NotchPopoverStyle.sectionSpacing : 0
        return above + (lead?.fittingSize.height ?? 0) + Self.rowHeight + (isExpanded ? Self.gap + content.fittingSize.height : 0)
    }

    private var lead: NSView?
    /// On glass, puts a row of the pop-up's own into the last group, over this one.
    func lead(with row: NSView) {
        lead = row
        insertArrangedSubview(row, at: arrangedSubviews.firstIndex(of: button) ?? 0)
        row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        setCustomSpacing(0, after: row)
    }

    /// Call when something inside has been switched on or off.
    func refresh() {
        let title = name ?? (isExpanded ? "Show Less" : "Show More")
        let detail = summary()
        content.isHidden = !isExpanded
        titleLabel.stringValue = title
        summaryLabel.stringValue = detail == title ? "" : detail
        chevron.image = NSImage(systemSymbolName: isExpanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.setAccessibilityLabel(detail.isEmpty || detail == title ? title : "\(title), \(detail)")
        button.setAccessibilityExpanded(isExpanded)
    }

    @objc private func toggle() {
        isExpanded.toggle()
        Self.choices[key] = isExpanded
        // The words and the arrow change in place, and what it opens fades in as there is room.
        if window?.isVisible == true {
            for view in [titleLabel.superview, isExpanded ? content : nil].compactMap({ $0 }) {
                view.wantsLayer = true
                let fade = CATransition()
                fade.duration = NotchMotion.fade
                view.layer?.add(fade, forKey: "toggled")
            }
        }
        refresh()
        onToggle()
        NSAccessibility.post(element: button, notification: .layoutChanged)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Tab reaches the row and whatever it reveals.
        window?.autorecalculatesKeyViewLoop = true
    }

#if STUDIO_SELF_TEST
    static func checksForgetChoices() { choices = [:] }
#endif
}

/// On glass, a list with more below fades out over its last 16 points instead of cutting a line.
final class NotchFadingScrollView: NSScrollView {
    override func reflectScrolledClipView(_ clip: NSClipView) {
        super.reflectScrolledClipView(clip)
        fade()
    }

    override func layout() {
        super.layout()
        fade()
    }

    private func fade() {
        guard NotchGlass.isOn, let content = documentView, bounds.height > 16 else { return }
        let seen = contentView.bounds
        let more = content.isFlipped ? seen.maxY < content.frame.maxY - 1 : seen.minY > content.frame.minY + 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard more else {
            layer?.mask = nil
            return
        }
        wantsLayer = true
        guard let layer else { return }
        let mask = layer.mask as? CAGradientLayer ?? CAGradientLayer()
        mask.frame = layer.bounds
        mask.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        mask.locations = [0, NSNumber(value: Double(1 - 16 / bounds.height)), 1]
        let flipped = layer.contentsAreFlipped()
        mask.startPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
        mask.endPoint = CGPoint(x: 0.5, y: flipped ? 1 : 0)
        layer.mask = mask
    }
}

final class NotchFlippedView: NSView {
    override var isFlipped: Bool { true }
}
