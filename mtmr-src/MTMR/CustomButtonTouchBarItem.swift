//
//  TouchBarItems.swift
//  MTMR
//
//  Created by Anton Palgunov on 18/03/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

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
    fileprivate var isSimulatorHovered = false

    deinit {
        pendingClick?.cancel()
        pendingClick = nil
    }

    func cancelSimulatorInteraction() {
        pendingClick?.cancel()
        pendingClick = nil
        pressedAt = nil
        isSimulatorHovered = false
        highlight(false)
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
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard window is StudioSimulator else { return }
        isSimulatorHovered = true
        needsDisplay = true
    }

    override func viewDidHide() {
        super.viewDidHide()
        if isSimulatorHovered {
            isSimulatorHovered = false
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard window is StudioSimulator else { return }
        isSimulatorHovered = false
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        window is StudioSimulator || super.acceptsFirstMouse(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        guard window is StudioSimulator else { super.mouseDown(with: event); return }
        pendingClick?.cancel()
        pendingClick = nil
        pressedAt = event.timestamp
        highlight(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard window is StudioSimulator else { super.mouseDragged(with: event); return }
        highlight(bounds.contains(convert(event.locationInWindow, from: nil)))
    }

    override func mouseUp(with event: NSEvent) {
        guard window is StudioSimulator else { super.mouseUp(with: event); return }
        highlight(false)
        defer { pressedAt = nil }
        guard let start = pressedAt, bounds.contains(convert(event.locationInWindow, from: nil)),
              let item = (cell as? CustomButtonCell)?.parentItem else { return }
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

    override func drawImage(_ image: NSImage, withFrame frame: NSRect, in controlView: NSView) {
        guard let profile = parentItem as? NotchProfileBarItem, profile.greetingAngle != 0 else {
            super.drawImage(image, withFrame: frame, in: controlView)
            return
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var rotation = AffineTransform()
        rotation.translate(x: frame.midX, y: frame.midY)
        rotation.rotate(byDegrees: profile.greetingAngle)
        rotation.translate(x: -frame.midX, y: -frame.midY)
        (rotation as NSAffineTransform).concat()
        super.drawImage(image, withFrame: frame, in: controlView)
    }

    override func drawBezel(withFrame frame: NSRect, in controlView: NSView) {
        guard let simulator = controlView.window as? StudioSimulator else {
            super.drawBezel(withFrame:frame,in:controlView)
            return
        }
        let hovered = (controlView as? CustomHeightButton)?.isSimulatorHovered == true
        let pillRect = frame.insetBy(dx: 0.75, dy: 0.75)
        let radius: CGFloat = min(9, pillRect.height / 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)

        if let customBg = parentItem?.backgroundColor {
            let base = isHighlighted
                ? (customBg.highlight(withLevel: 0.28) ?? customBg)
                : hovered
                    ? (customBg.highlight(withLevel: 0.14) ?? customBg)
                    : customBg
            let top = base.highlight(withLevel: 0.12) ?? base
            let bottom = base.shadow(withLevel: 0.12) ?? base
            NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: 90)
            NSColor(white: 1.0, alpha: hovered ? 0.28 : 0.16).setStroke()
            path.lineWidth = 0.85
            path.stroke()
            return
        }

        if let accent = simulator.notchAccent {
            let active = isHighlighted || hovered
            let isWing = parentItem is NotchProfileBarItem || parentItem is NotchPinBarItem ||
                parentItem is NotchMirrorBarItem || parentItem is NotchClipboardBarItem || parentItem is NotchScratchpadBarItem
            let resting = isWing ? NSColor.black.withAlphaComponent(0.32) : accent.withAlphaComponent(0.17)
            let fill = active ? accent.withAlphaComponent(isHighlighted ? 0.32 : 0.22) : resting
            fill.setFill()
            path.fill()
            if active {
                accent.withAlphaComponent(0.94).setStroke()
                path.lineWidth = 1.25
                path.stroke()
            }
        } else if isHighlighted {
            let mintTop = NSColor(red: 0.58, green: 0.92, blue: 0.83, alpha: 0.34)
            let mintBottom = NSColor(red: 0.58, green: 0.92, blue: 0.83, alpha: 0.20)
            NSGradient(starting: mintTop, ending: mintBottom)?.draw(in: path, angle: 90)
            NSColor(red: 0.58, green: 0.92, blue: 0.83, alpha: 0.62).setStroke()
            path.lineWidth = 1.0
            path.stroke()
        } else {
            let topAlpha: CGFloat = hovered ? 0.24 : 0.15
            let bottomAlpha: CGFloat = hovered ? 0.14 : 0.08
            let top = NSColor(white: 1.0, alpha: topAlpha)
            let bottom = NSColor(white: 1.0, alpha: bottomAlpha)
            NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: 90)

            // Crisp specular glass rim
            NSColor(white: 1.0, alpha: hovered ? 0.30 : 0.14).setStroke()
            path.lineWidth = 0.85
            path.stroke()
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
