//
//  TouchBarItems.swift
//  MTMR
//
//  Created by Anton Palgunov on 18/03/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

/// Explicit placement-based visual role for buttons hosted inside the Notch/Dynamic Island simulator.
/// Replaces legacy class-name inspection so wing and main-row chrome stays uniform across widgets.
enum NotchControlVisualRole: Equatable {
    case wingAction
    case mainRowAction
    case selectedAction
    case statusDisplay
}

struct ItemAction {
    typealias TriggerClosure = (() -> Void)?
    
    let trigger: Action.Trigger
    let closure: TriggerClosure
    
    init(trigger: Action.Trigger, _ closure: TriggerClosure) {
        self.trigger = trigger
        self.closure = closure
    }
}

class CustomButtonTouchBarItem: NSCustomTouchBarItem, NSGestureRecognizerDelegate {

    /// A music control. A tap on it never puts the notch away, as the next press usually follows.
    var keepsNotchOpen = false

    /// Current AppKit fitting width for live content. Studio uses this only as
    /// a transient floor; it never writes measured values into the profile.
    var studioContentWidthDidChange: (() -> Void)?
    var studioNaturalContentWidth: CGFloat {
        guard let button else { return 0 }
        let constraintWasActive = studioWidthConstraint?.isActive == true
        if constraintWasActive { studioWidthConstraint?.isActive = false }
        button.layoutSubtreeIfNeeded()
        let fittingWidth = button.fittingSize.width
        if constraintWasActive { studioWidthConstraint?.isActive = true }
        return max(0, fittingWidth)
    }
    
    var actions: [ItemAction] = [] {
        didSet {
            multiClick.isDoubleClickEnabled = actions.filter({ $0.trigger == .doubleTap }).count > 0
            multiClick.isTripleClickEnabled = actions.filter({ $0.trigger == .tripleTap }).count > 0
            longClick.isEnabled = actions.filter({ $0.trigger == .longTap }).count > 0
        }
    }
    var finishViewConfiguration: ()->() = {}

    /// Explicit placement-based role assigned by `StudioSimulator` when hosting this item.
    var notchVisualRole: NotchControlVisualRole? {
        didSet {
            if notchVisualRole != oldValue {
                button?.needsDisplay = true
            }
        }
    }

    /// Marks passive telemetry/status displays (e.g. CPU temp, network speed) so they render
    /// quieter with monospaced digits instead of heavy action-button chrome.
    var isNotchStatusDisplay: Bool = false {
        didSet {
            if isNotchStatusDisplay != oldValue {
                button?.needsDisplay = true
            }
        }
    }

    /// Marks an actively selected/toggled control in the Notch UI.
    var isNotchSelected: Bool = false {
        didSet {
            if isNotchSelected != oldValue {
                button?.needsDisplay = true
            }
        }
    }
    
    /// Name, logo and color in the notch, set from the widget's type.
    var notchIdentity: NotchIdentity? { didSet { noteReadoutChanged() } }

    /// A color the user picked for this widget.
    var notchFill: NSColor?

    /// What this widget shows when the notch is open. Widgets with live
    /// information override this.
    var notchReadout: NotchReadout { baseReadout() }

    /// Dock icons keep their own drawing, dots and badges.
    var drawsAsTile: Bool { true }

    /// Redraws the tile and lets an open notch make room for it.
    func noteReadoutChanged() {
        guard let button else { return }
        button.needsDisplay = true
        (button.window as? StudioSimulator)?.readoutDidChange()
    }

    private var button: NSButton!
    private var configuredStudioWidth: CGFloat?
    private var studioWidthConstraint: NSLayoutConstraint?
    private var longClick: LongPressGestureRecognizer!
    private var multiClick: MultiClickGestureRecognizer!

    init(identifier: NSTouchBarItem.Identifier, title: String) {
        attributedTitle = title.defaultTouchbarAttributedString

        super.init(identifier: identifier)
        button = CustomHeightButton(title: title, target: nil, action: nil)

        longClick = LongPressGestureRecognizer(target: self, action: #selector(handleGestureLong))
        longClick.isEnabled = false
        longClick.allowedTouchTypes = .direct
        longClick.delegate = self
        
        multiClick = MultiClickGestureRecognizer(
            target: self,
            action: #selector(handleGestureSingleTap),
            doubleAction: #selector(handleGestureDoubleTap),
            tripleAction: #selector(handleGestureTripleTap)
        )
        multiClick.allowedTouchTypes = .direct
        multiClick.delegate = self
        multiClick.isDoubleClickEnabled = false
        multiClick.isTripleClickEnabled = false

        reinstallButton()
        button.attributedTitle = attributedTitle
        studioContentWidthDidChange?()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var isBordered: Bool = true {
        didSet {
            reinstallButton()
        }
    }

    var backgroundColor: NSColor? {
        didSet {
            reinstallButton()
        }
    }

    var title: String {
        get {
            return attributedTitle.string
        }
        set {
            attributedTitle = newValue.defaultTouchbarAttributedString
        }
    }

    var attributedTitle: NSAttributedString {
        didSet {
            button?.imagePosition = attributedTitle.length > 0 ? .imageLeading : .imageOnly
            button?.attributedTitle = attributedTitle
            notifyStudioContentWidthDidChange()
        }
    }

    var image: NSImage? {
        didSet {
            button.image = image
            notifyStudioContentWidthDidChange()
        }
    }

    func setStudioConfiguredWidth(_ width: CGFloat) {
        configuredStudioWidth = width
        updateStudioWidthConstraint()
    }

    private func updateStudioWidthConstraint() {
        guard let configuredStudioWidth, let button else { return }
        let width = max(configuredStudioWidth, studioNaturalContentWidth)
        if let studioWidthConstraint {
            studioWidthConstraint.constant = width
        } else {
            let constraint = button.widthAnchor.constraint(equalToConstant: width)
            constraint.isActive = true
            studioWidthConstraint = constraint
        }
    }

    private func notifyStudioContentWidthDidChange() {
        noteReadoutChanged()
        updateStudioWidthConstraint()
        studioContentWidthDidChange?()
    }

    private func reinstallButton() {
        let title = button.attributedTitle
        let image = button.image
        let cell = CustomButtonCell(parentItem: self)
        button.cell = cell
        if let color = backgroundColor {
            cell.isBordered = true
            button.bezelColor = color
            button.bezelStyle = .rounded
            cell.backgroundColor = color
        } else {
            button.isBordered = isBordered
            button.bezelStyle = isBordered ? .rounded : .inline
        }
        button.imageScaling = .scaleProportionallyDown
        button.imageHugsTitle = true
        button.attributedTitle = title
        button?.imagePosition = title.length > 0 ? .imageLeading : .imageOnly
        button.image = image
        view = button

        if longClick.view !== view { view.addGestureRecognizer(longClick) }
        if multiClick.view !== view { view.addGestureRecognizer(multiClick) }
        finishViewConfiguration()
        notifyStudioContentWidthDidChange()
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        if gestureRecognizer == multiClick && otherGestureRecognizer == longClick
            || gestureRecognizer == longClick && otherGestureRecognizer == multiClick // need it
        {
            return false
        }
        return true
    }
    
    func callActions(for trigger: Action.Trigger) {
        let itemActions = self.actions.filter { $0.trigger == trigger }
        for itemAction in itemActions {
            itemAction.closure?()
        }
    }
    
    @objc func handleGestureSingleTap() {
        callActions(for: .singleTap)
    }
    
    @objc func handleGestureDoubleTap() {
        callActions(for: .doubleTap)
    }
    
    @objc func handleGestureTripleTap() {
        callActions(for: .tripleTap)
    }

    @objc func handleGestureLong(gr: NSPressGestureRecognizer) {
        switch gr.state {
        case .possible: // tiny hack because we're calling action manually
            callActions(for: .longTap)
            break
        default:
            break
        }
    }
}

class CustomHeightButton: NSButton {
    private var pressedAt: TimeInterval?
    private var pendingClick: DispatchWorkItem?
    private var hoverTrackingArea: NSTrackingArea?
    fileprivate(set) var isSimulatorHovered = false
    /// The control of a glass song module under the pointer.
    private(set) var litControl: NotchGlassModule.Control?
    /// The light under the pointer and how far the button is pushed in, on their way. Glass
    /// does its own in `NotchGlassView`.
    private var light = NotchRowSpring()
    private var pushed = NotchRowSpring()
    private lazy var ticker = NotchTicker { [weak self] in self?.step($0) }

    var hoverLight: CGFloat { min(1, max(0, light.value)) }
    var pressLight: CGFloat { min(1, max(0, pushed.value)) }
    var isAnimating: Bool { ticker.isRunning }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        move()
    }

    /// Sends the light and the press on their way to what the pointer now asks. A click counts
    /// at once: this is only how it looks.
    private func move() {
        guard window is StudioSimulator else { return rest() }
        light.aim(at: isSimulatorHovered ? 1 : 0, spring: NotchMotion.hover, duration: NotchMotion.hover.settled)
        // Down at once under the finger, and back up with a small bounce.
        let spring = isHighlighted ? NotchMotion.press : NotchMotion.release
        pushed.aim(at: isHighlighted ? 1 : 0, spring: spring, duration: spring.settled)
        guard light.isMoving || pushed.isMoving else { return }
        ticker.start(for: self)
    }

    private func step(_ time: CFTimeInterval) {
        light.step(time)
        pushed.step(time)
        push()
        needsDisplay = true
        if !light.isMoving && !pushed.isMoving { ticker.stop() }
    }

    /// Where the pointer has it, without moving there: for a notch that is going away.
    private func rest() {
        ticker.stop()
        light.finish(at: isSimulatorHovered ? 1 : 0)
        pushed.finish(at: isHighlighted ? 1 : 0)
        push()
    }

    /// Smaller about its middle while held. The view itself stays, and so does what a click hits.
    /// Glass is never scaled, and Reduce Motion only has the light.
    private func push() {
        let size = NotchGlass.isOn || NotchMotion.reduces ? 1 : 1 - 0.04 * pushed.value
        guard size != 1 || layer.map({ !CATransform3DIsIdentity($0.transform) }) == true else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let middle = CATransform3DMakeTranslation(bounds.width / 2 * (1 - size), bounds.height / 2 * (1 - size), 0)
        layer?.transform = size == 1 ? CATransform3DIdentity : CATransform3DScale(middle, size, size, 1)
        CATransaction.commit()
    }

    deinit {
        pendingClick?.cancel()
        pendingClick = nil
    }

    func cancelSimulatorInteraction() {
        pendingClick?.cancel()
        pendingClick = nil
        pressedAt = nil
        isSimulatorHovered = false
        litControl = nil
        highlight(false)
        rest()
        needsDisplay = true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if !(newWindow is StudioSimulator) {
            cancelSimulatorInteraction()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
            hoverTrackingArea = nil
        }
        guard window is StudioSimulator else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func viewWillDraw() {
        super.viewWillDraw()
        if NotchGlass.isOn, tileItem != nil { NotchGlass.attachIfShown(self) }
        else { NotchGlass.glass(in: self)?.removeFromSuperview() }
    }

    /// The widget this button draws as a tile, when the notch is in pieces.
    var tileItem: CustomButtonTouchBarItem? {
        guard (window as? StudioSimulator)?.showsTiles == true else { return nil }
        guard let item = (cell as? CustomButtonCell)?.parentItem, item.drawsAsTile else { return nil }
        return item
    }

    override func accessibilityLabel() -> String? {
        guard let readout = tileItem?.notchReadout, !readout.name.isEmpty, !readout.isAction else { return super.accessibilityLabel() }
        return readout.name
    }

    override func accessibilityValue() -> Any? {
        tileItem?.notchReadout.spokenValue ?? super.accessibilityValue()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard let simulator = window as? StudioSimulator else { return }
        isSimulatorHovered = true
        lightControl(at: event)
        move()
        needsDisplay = true
        if let item = tileItem { simulator.tileHoverChanged(item, on: self) }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard isSimulatorHovered, lightControl(at: event), let simulator = window as? StudioSimulator, let item = tileItem else { return }
        // The label under the module names the control now.
        simulator.tileHoverChanged(item, on: self)
    }

    /// Lights the control a click here would press, by the same test, or none. True if that
    /// is another than before.
    @discardableResult private func lightControl(at event: NSEvent) -> Bool {
        var control: NotchGlassModule.Control?
        let point = convert(event.locationInWindow, from: nil)
        if NotchGlass.isOn, bounds.contains(point), tileItem is NotchTransport { control = NotchGlass.glass(in: self)?.control(at: point) }
        guard control != litControl else { return false }
        litControl = control
        needsDisplay = true
        return true
    }

    override func viewDidHide() {
        super.viewDidHide()
        if isSimulatorHovered || litControl != nil {
            isSimulatorHovered = false
            litControl = nil
            needsDisplay = true
        }
        rest()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard let simulator = window as? StudioSimulator else { return }
        isSimulatorHovered = false
        litControl = nil
        move()
        needsDisplay = true
        simulator.tileHoverChanged(nil, on: self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        window is StudioSimulator || super.acceptsFirstMouse(for: event)
    }

    // The notch handles clicks itself, so the button has no target or action for
    // VoiceOver and other assistive apps to trigger.
    override func accessibilityPerformPress() -> Bool {
        if let notch = window as? StudioSimulator, notch.selectsInsteadOfActing(self) { return true }
        guard isEnabled, let item = (cell as? CustomButtonCell)?.parentItem,
              item.actions.contains(where: { $0.trigger == .singleTap }) else { return super.accessibilityPerformPress() }
        item.callActions(for: .singleTap)
        return true
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let item = (cell as? CustomButtonCell)?.parentItem else { return super.accessibilityCustomActions() }
        let extras: [(Action.Trigger, String)] = [(.doubleTap, "Double-click"), (.tripleTap, "Triple-click"), (.longTap, "Press and hold")]
        var controls: [NSAccessibilityCustomAction] = []
        if NotchGlass.isOn, tileItem != nil, let player = item as? NotchTransport {
            let named: [(NotchGlassModule.Control, String)] = [(.previous, "Previous track"), (.playPause, "Play or pause"), (.next, "Next track")]
            controls = named.map { control, name in
                NSAccessibilityCustomAction(name: name) { [weak player] in
                    player?.perform(control)
                    return true
                }
            }
        }
        return controls + extras.compactMap { trigger, name in
            guard item.actions.contains(where: { $0.trigger == trigger }) else { return nil }
            return NSAccessibilityCustomAction(name: name) { [weak self, weak item] in
                if let self, let notch = self.window as? StudioSimulator, notch.selectsInsteadOfActing(self) { return true }
                item?.callActions(for: trigger)
                return true
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard window is StudioSimulator else { super.mouseDown(with: event); return }
        pendingClick?.cancel()
        pendingClick = nil
        pressedAt = event.timestamp
        lightControl(at: event)
        highlight(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard window is StudioSimulator else { super.mouseDragged(with: event); return }
        lightControl(at: event)
        highlight(bounds.contains(convert(event.locationInWindow, from: nil)))
    }

    override func mouseUp(with event: NSEvent) {
        guard window is StudioSimulator else { super.mouseUp(with: event); return }
        highlight(false)
        defer { pressedAt = nil }
        guard let start = pressedAt, bounds.contains(convert(event.locationInWindow, from: nil)),
              let item = (cell as? CustomButtonCell)?.parentItem else { return }
        // A song's module has previous, play and next on it.
        if NotchGlass.isOn, let player = item as? NotchTransport,
           let control = NotchGlass.glass(in: self)?.control(at: convert(event.locationInWindow, from: nil)) {
            player.perform(control)
            return
        }
        let has = { (trigger: Action.Trigger) in item.actions.contains { $0.trigger == trigger } }
        if event.timestamp - start >= 0.4 && has(.longTap) {
            item.callActions(for: .longTap)
            return
        }
        let clicks = event.clickCount
        if !has(.doubleTap) && !has(.tripleTap) {
            item.callActions(for: .singleTap)
            return
        }
        if clicks == 3 && has(.tripleTap) {
            item.callActions(for: .tripleTap)
            return
        }
        if clicks == 2 && !has(.tripleTap) && has(.doubleTap) {
            item.callActions(for: .doubleTap)
            return
        }
        let delayedTrigger: Action.Trigger?
        if clicks == 1 {
            delayedTrigger = .singleTap
        } else if clicks == 2 && has(.tripleTap) && has(.doubleTap) {
            delayedTrigger = .doubleTap
        } else {
            delayedTrigger = nil
        }
        if let trigger = delayedTrigger {
            var workItem: DispatchWorkItem?
            let click = DispatchWorkItem { [weak self, weak item] in
                if let self, self.pendingClick === workItem {
                    self.pendingClick = nil
                }
                item?.callActions(for: trigger)
            }
            workItem = click
            pendingClick = click
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: click)
        }
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.height = 30
        return size
    }
}

class CustomButtonCell: NSButtonCell {
    weak var parentItem: CustomButtonTouchBarItem?

    init(parentItem: CustomButtonTouchBarItem) {
        super.init(textCell: "")
        self.parentItem = parentItem
    }

    // In pieces the whole tile comes from the widget's readout, so the button's
    // own title and image never show.
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        guard let button = controlView as? CustomHeightButton, let item = button.tileItem else {
            super.draw(withFrame: cellFrame, in: controlView)
            return
        }
        // Buttons that share one glass module show their glyphs in it.
        if NotchGlass.isOn, NotchGlass.isGrouped(button) {
            let bounds = controlView.bounds
            let alpha = NotchTile.State(hover: button.hoverLight, press: button.pressLight).light(0.15, 0.25)
            if alpha > 0 {
                NSColor(white: 1, alpha: alpha).setFill()
                NSBezierPath(ovalIn: NSRect(x: bounds.midX - 15, y: bounds.midY - 15, width: 30, height: 30)).fill()
            }
            NotchTile.drawLogo(item.notchReadout, in: NSRect(x: bounds.midX - 8, y: bounds.midY - 8, width: 16, height: 16), color: .white)
            return
        }
        NotchTile.draw(item.notchReadout, in: controlView.bounds, look: NotchLook.current,
                       state: .init(hover: button.hoverLight, press: button.pressLight, selected: item.isNotchSelected))
    }

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        if (controlView as? CustomHeightButton)?.tileItem != nil { draw(withFrame: cellFrame, in: controlView) }
        else { super.drawInterior(withFrame: cellFrame, in: controlView) }
    }

    override func drawImage(_ image: NSImage, withFrame frame: NSRect, in controlView: NSView) {
        let isSimulator = controlView.window is StudioSimulator
        let imageToDraw: NSImage
        let drawFrame: NSRect

        if isSimulator && image.isTemplate,
           let configured = image.withSymbolConfiguration(
               NSImage.SymbolConfiguration(pointSize: NotchPopoverStyle.symbolPointSize, weight: .medium)
           ) {
            imageToDraw = configured
        } else {
            imageToDraw = image
        }

        if isSimulator, (parentItem?.attributedTitle.length ?? 0) == 0 {
            let bounds = controlView.bounds
            // Keep icon-only / transport symbols crisply centered with preserved aspect ratio.
            // On glass a Dock icon fills its button.
            let margin: CGFloat = (parentItem as? DockBarItem)?.isOnGlass == true ? 0 : 8
            let maxW = max(12, bounds.width - margin)
            let maxH = max(12, bounds.height - margin)
            let rawSize = imageToDraw.size
            let drawW: CGFloat
            let drawH: CGFloat
            if rawSize.width > 0 && rawSize.height > 0 {
                let scale = min(maxW / rawSize.width, maxH / rawSize.height, 1.0)
                drawW = rawSize.width * scale
                drawH = rawSize.height * scale
            } else {
                let side = min(maxW, maxH, 16)
                drawW = side
                drawH = side
            }
            drawFrame = NSRect(
                x: round(bounds.midX - drawW / 2),
                y: round(bounds.midY - drawH / 2),
                width: drawW,
                height: drawH
            )
        } else {
            drawFrame = frame
        }

        guard let profile = parentItem as? NotchProfileBarItem, profile.greetingAngle != 0 else {
            super.drawImage(imageToDraw, withFrame: drawFrame, in: controlView)
            return
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var rotation = AffineTransform()
        rotation.translate(x: drawFrame.midX, y: drawFrame.midY)
        rotation.rotate(byDegrees: profile.greetingAngle)
        rotation.translate(x: -drawFrame.midX, y: -drawFrame.midY)
        (rotation as NSAffineTransform).concat()
        super.drawImage(imageToDraw, withFrame: drawFrame, in: controlView)
    }

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        guard controlView.window is StudioSimulator, title.length > 0 else {
            return super.drawTitle(title, withFrame: frame, in: controlView)
        }
        let font = resolvedNotchTypographyFont(in: controlView)
        let styled = NSMutableAttributedString(attributedString: title)
        let fullRange = NSRange(location: 0, length: styled.length)
        styled.addAttribute(.font, value: font, range: fullRange)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = alignment
        styled.addAttribute(.paragraphStyle, value: paragraph, range: fullRange)
        return super.drawTitle(styled, withFrame: frame, in: controlView)
    }

    override func imageRect(forBounds rect: NSRect) -> NSRect {
        let base = super.imageRect(forBounds: rect)
        guard let controlView, controlView.window is StudioSimulator,
              image != nil, (parentItem?.attributedTitle.length ?? 0) > 0 else {
            return base
        }
        let contentPad: CGFloat = rect.width >= 60 ? NotchPopoverStyle.controlHorizontalPadding : 6
        let gap = NotchPopoverStyle.symbolToLabelGap
        let imgSize = min(max(13, base.width), max(12, rect.height - 10))
        let availableForText = max(0, rect.width - contentPad * 2 - imgSize - gap)
        let font = resolvedNotchTypographyFont(in: controlView)
        let measuredTitleWidth = (parentItem?.attributedTitle.string ?? "").size(withAttributes: [.font: font]).width
        let titleWidth = min(measuredTitleWidth, availableForText)
        let groupWidth = imgSize + gap + titleWidth
        let startX = max(contentPad, round(rect.midX - groupWidth / 2))
        return NSRect(x: startX, y: round(rect.midY - imgSize / 2), width: imgSize, height: imgSize)
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        let base = super.titleRect(forBounds: rect)
        guard let controlView, controlView.window is StudioSimulator,
              (parentItem?.attributedTitle.length ?? 0) > 0 else {
            return base
        }
        let contentPad: CGFloat = rect.width >= 60 ? NotchPopoverStyle.controlHorizontalPadding : 6
        if image != nil {
            let imgRect = imageRect(forBounds: rect)
            let x = imgRect.maxX + NotchPopoverStyle.symbolToLabelGap
            let width = max(0, rect.maxX - contentPad - x)
            return NSRect(x: x, y: base.minY, width: width, height: base.height)
        }
        let width = max(0, rect.width - contentPad * 2)
        return NSRect(x: rect.minX + contentPad, y: base.minY, width: width, height: base.height)
    }

    private func resolvedNotchVisualRole(in controlView: NSView) -> NotchControlVisualRole {
        // Transient selection state always takes precedence for chrome/fill/stroke.
        if parentItem?.isNotchSelected == true {
            return .selectedAction
        }
        if let explicit = parentItem?.notchVisualRole {
            return explicit
        }
        if parentItem?.isNotchStatusDisplay == true {
            return .statusDisplay
        }
        // Pure placement fallback if a standalone button is added before StudioSimulator assigns roles.
        return controlView.bounds.height <= NotchPopoverStyle.wingHeight + 0.5 ? .wingAction : .mainRowAction
    }

    private func resolvedNotchTypographyFont(in controlView: NSView) -> NSFont {
        // Typography stays tied to placement/role even while selection overrides chrome.
        if parentItem?.notchVisualRole == .wingAction {
            return NotchPopoverStyle.wingLabelFont
        }
        if parentItem?.isNotchStatusDisplay == true || parentItem?.notchVisualRole == .statusDisplay {
            return NotchPopoverStyle.monoMetricFont
        }
        if controlView.bounds.height <= NotchPopoverStyle.wingHeight + 0.5 {
            return NotchPopoverStyle.wingLabelFont
        }
        return NotchPopoverStyle.mainActionFont
    }

    override func drawBezel(withFrame frame: NSRect, in controlView: NSView) {
        guard let simulator = controlView.window as? StudioSimulator else {
            super.drawBezel(withFrame: frame, in: controlView)
            return
        }
        let pillRect = frame.insetBy(dx: 0.5, dy: 0.5)
        let radius = min(NotchPopoverStyle.controlRadius, pillRect.height / 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)
        let button = controlView as? CustomHeightButton
        // At rest, under the pointer and held down, and on the way between them.
        let states = bezel(in: controlView, accent: simulator.notchAccent)
        let chrome = states.rest.toward(states.hover, button?.hoverLight ?? 0).toward(states.press, button?.pressLight ?? 0)
        if chrome.top == chrome.bottom {
            chrome.top.setFill()
            path.fill()
        } else {
            NSGradient(starting: chrome.top, ending: chrome.bottom)?.draw(in: path, angle: 90)
        }
        if chrome.width > 0, chrome.stroke.alphaComponent > 0 {
            chrome.stroke.setStroke()
            path.lineWidth = chrome.width
            path.stroke()
        }
    }

    private struct Bezel {
        var top: NSColor
        var bottom: NSColor
        var stroke: NSColor
        var width: CGFloat

        init(_ top: NSColor, _ bottom: NSColor? = nil, stroke: NSColor = .clear, width: CGFloat = 0.5) {
            (self.top, self.bottom, self.stroke, self.width) = (top, bottom ?? top, stroke, width)
        }

        func toward(_ next: Bezel, _ share: CGFloat) -> Bezel {
            if share <= 0 { return self }
            if share >= 1 { return next }
            func mix(_ from: NSColor, _ to: NSColor) -> NSColor {
                // Nothing at all has no hue of its own, so it takes the other's.
                let start = from.alphaComponent == 0 ? to.withAlphaComponent(0) : from
                let end = to.alphaComponent == 0 ? from.withAlphaComponent(0) : to
                return start.blended(withFraction: share, of: end) ?? to
            }
            return Bezel(mix(top, next.top), mix(bottom, next.bottom), stroke: mix(stroke, next.stroke),
                         width: width + (next.width - width) * share)
        }
    }

    private func bezel(in controlView: NSView, accent: NSColor?) -> (rest: Bezel, hover: Bezel, press: Bezel) {
        func white(_ alpha: CGFloat) -> NSColor { NSColor(white: 1.0, alpha: alpha) }

        if let custom = parentItem?.backgroundColor {
            func shaded(_ base: NSColor, _ edge: CGFloat) -> Bezel {
                Bezel(base.highlight(withLevel: 0.10) ?? base, base.shadow(withLevel: 0.10) ?? base, stroke: white(edge))
            }
            return (shaded(custom, 0.16), shaded(custom.highlight(withLevel: 0.12) ?? custom, 0.26),
                    shaded(custom.highlight(withLevel: 0.24) ?? custom, 0.26))
        }

        guard let accent else {
            let mint = { (alpha: CGFloat) in NSColor(red: 0.58, green: 0.92, blue: 0.83, alpha: alpha) }
            return (Bezel(white(0.08), stroke: white(0.10)), Bezel(white(0.13), stroke: white(0.20)),
                    Bezel(mint(0.30), mint(0.18), stroke: mint(0.60), width: 1.0))
        }

        switch resolvedNotchVisualRole(in: controlView) {
        case .selectedAction:
            let filled = { (alpha: CGFloat) in Bezel(accent.withAlphaComponent(alpha), stroke: accent.withAlphaComponent(0.90), width: 1.0) }
            return (filled(0.22), filled(0.25), filled(0.28))
        case .statusDisplay:
            // Passive telemetry stays visually quiet; only softly tint on direct hover/press.
            return (Bezel(white(0.03)), Bezel(white(0.08), stroke: white(0.12)), Bezel(white(0.12), stroke: white(0.12)))
        case .wingAction:
            return (Bezel(NotchPopoverStyle.wingRestingFill, stroke: white(0.09)), Bezel(white(0.13), stroke: white(0.16)),
                    Bezel(accent.withAlphaComponent(0.24), stroke: accent.withAlphaComponent(0.85), width: 1.0))
        case .mainRowAction:
            return (Bezel(NotchPopoverStyle.mainRowRestingFill, stroke: white(0.08)), Bezel(white(0.13), stroke: accent.withAlphaComponent(0.32)),
                    Bezel(accent.withAlphaComponent(0.24), stroke: accent.withAlphaComponent(0.88), width: 1.0))
        }
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        if !isBordered {
            if flag {
                setAttributedTitle(attributedTitle, withColor: .lightGray)
            } else if let parentItem = self.parentItem {
                attributedTitle = parentItem.attributedTitle
            }
        }
    }
    
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        return rect // need that so content may better fit in button with very limited width
    }

    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setAttributedTitle(_ title: NSAttributedString, withColor color: NSColor) {
        let attrTitle = NSMutableAttributedString(attributedString: title)
        attrTitle.addAttributes([.foregroundColor: color], range: NSRange(location: 0, length: attrTitle.length))
        attributedTitle = attrTitle
    }
}

// Thanks to https://stackoverflow.com/a/49843893
final class MultiClickGestureRecognizer: NSClickGestureRecognizer {

    private let _action: Selector
    private let _doubleAction: Selector
    private let _tripleAction: Selector
    private var _clickCount: Int = 0
    
    public var isDoubleClickEnabled = true
    public var isTripleClickEnabled = true

    override var action: Selector? {
        get {
            return nil /// prevent base class from performing any actions
        } set {
            if newValue != nil { // if they are trying to assign an actual action
                fatalError("Only use init(target:action:doubleAction) for assigning actions")
            }
        }
    }

    required init(target: AnyObject, action: Selector, doubleAction: Selector, tripleAction: Selector) {
        _action = action
        _doubleAction = doubleAction
        _tripleAction = tripleAction
        super.init(target: target, action: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(target:action:doubleAction:tripleAction) is only support atm")
    }
    
    override func touchesBegan(with event: NSEvent) {
        HapticFeedback.instance.tap(type: .click)
        super.touchesBegan(with: event)
    }

    override func touchesEnded(with event: NSEvent) {
        HapticFeedback.instance.tap(type: .back)
        super.touchesEnded(with: event)
        NSObject.cancelPreviousPerformRequests(withTarget:self)
        _clickCount += 1
        
        var delayThreshold: TimeInterval // fine tune this as needed
        
        guard isDoubleClickEnabled || isTripleClickEnabled else {
            _ = target?.perform(_action)
            return
        }
        
        if (isTripleClickEnabled) {
            delayThreshold = 0.4
            perform(#selector(_resetAndPerformActionIfNecessary), with: nil, afterDelay: delayThreshold)
            if _clickCount == 3 {
                _ = target?.perform(_tripleAction)
            }
        } else {
            delayThreshold = 0.3
            perform(#selector(_resetAndPerformActionIfNecessary), with: nil, afterDelay: delayThreshold)
            if _clickCount == 2 {
                _ = target?.perform(_doubleAction)
            }
        }
    }

    override func touchesCancelled(with event: NSEvent) {
        NSObject.cancelPreviousPerformRequests(withTarget:self)
        _clickCount = 0
        super.touchesCancelled(with:event)
    }

    @objc private func _resetAndPerformActionIfNecessary() {
        if _clickCount == 1 {
            _ = target?.perform(_action)
        }
        if isTripleClickEnabled && _clickCount == 2 {
            _ = target?.perform(_doubleAction)
        }
        _clickCount = 0
    }
}

class LongPressGestureRecognizer: NSPressGestureRecognizer {
    var recognizeTimeout = 0.4
    private var timer: Timer?
    
    override func touchesBegan(with event: NSEvent) {
        timerInvalidate()
        
        guard let view else { return }
        let touches = event.touches(for:view)
        if touches.count == 1 { // to prevent it for built-in two/three-finger gestures
            timer = Timer.scheduledTimer(timeInterval: recognizeTimeout, target: self, selector: #selector(self.onTimer), userInfo: nil, repeats: false)
        }
        
        super.touchesBegan(with: event)
    }
    
    override func touchesMoved(with event: NSEvent) {
        timerInvalidate() // to prevent it for built-in two/three-finger gestures
        super.touchesMoved(with: event)
    }
    
    override func touchesCancelled(with event: NSEvent) {
        timerInvalidate()
        super.touchesCancelled(with: event)
    }
    
    override func touchesEnded(with event: NSEvent) {
        timerInvalidate()
        super.touchesEnded(with: event)
    }
    
    private func timerInvalidate() {
        if let timer = timer {
            timer.invalidate()
            self.timer = nil
        }
    }
    
    @objc private func onTimer() {
        if let target = self.target, let action = self.action {
            target.performSelector(onMainThread: action, with: self, waitUntilDone: false)
            HapticFeedback.instance.tap(type: .strong)
        }
    }
    
    deinit {
        timerInvalidate()
    }
}

extension String {
    var defaultTouchbarAttributedString: NSAttributedString {
        let attrTitle = NSMutableAttributedString(string: self, attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 15, weight: .regular), .baselineOffset: 1])
        attrTitle.setAlignment(.center, range: NSRange(location: 0, length: utf16.count))
        return attrTitle
    }
}
