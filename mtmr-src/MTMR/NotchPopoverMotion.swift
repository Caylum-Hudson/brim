import Cocoa
import QuartzCore

/// A pop-up grows out of the widget it belongs to and goes back into it.
///
/// On glass the pop-up's own module starts as the widget's shape, in the widget's place, and
/// moves and sizes from there: glass is never scaled. What is written on it comes into focus
/// once there is room for it. In the other looks the whole pop-up grows from the widget.
///
/// macOS closes one on a press anywhere else, without calling `close()`. It asks the delegate
/// first, so `NotchPopoverGate` stands in there and has it folded up the same way.
///
/// Closing counts at once. `isShown` is false from the click on, the pop-up takes no clicks and
/// gives back the keyboard, and it is only on its way out of sight.
final class NotchPopover: NSPopover {
    /// Those on their way out, held here until they are gone.
    private static var leaving: [NotchPopover] = []
    /// True while one is being put up, when what it shows comes in with it.
    fileprivate static var isOpening = false

    /// 0 is the widget it came from, and 1 is all of it.
    private var progress = NotchRowSpring()
    /// How tall it is seen to be, while it changes size.
    private var height: NotchRowSpring?
    private var isLeaving = false
    private var isFinishing = false
    private var isFading = false
    private lazy var ticker = NotchTicker { [weak self] in self?.tick($0) }
    private var backstop: Timer?
    private weak var anchor: NSView?
    private weak var parent: NSWindow?
    /// The widget on screen, and where AppKit wants the window.
    private var source = NSRect.zero
    private var home = NSPoint.zero
    private var placed: NSPoint?
    private var masked: [(layer: CALayer, mask: CAShapeLayer, view: NSView)] = []

    override var isShown: Bool { isLeaving && !isFinishing ? false : super.isShown }

    /// Still on its way somewhere.
    var isMoving: Bool { ticker.isRunning }

    static var anyMoving: Bool { !leaving.isEmpty }

    private let gate = NotchPopoverGate()
    private weak var owner: NSPopoverDelegate?

    override init() {
        super.init()
        gate.popover = self
        super.delegate = gate
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var delegate: NSPopoverDelegate? {
        get { owner }
        set { owner = newValue }
    }

    private var root: NSView? { contentViewController?.isViewLoaded == true ? contentViewController?.view : nil }
    private var window: NSWindow? { root?.window }

    override func show(relativeTo positioningRect: NSRect, of positioningView: NSView, preferredEdge: NSRectEdge) {
        // A second click while it was still going: it turns round where it is.
        var start = NotchRowSpring()
        if isLeaving {
            start = progress
            finish()
        } else if let old = Self.leaving.first(where: { $0.anchor === positioningView }) {
            start = old.progress
            old.finish()
        }
        animates = false
        Self.isOpening = true
        super.show(relativeTo: positioningRect, of: positioningView, preferredEdge: preferredEdge)
        Self.isOpening = false
        guard let window, window.isVisible, let holder = positioningView.window else { return }
        (holder as? StudioSimulator)?.hideTileLabel()
        anchor = positioningView
        parent = window.parent
        // Whole points, or the glass draws what is behind it as plain white.
        if let controller = contentViewController { set(Self.whole(contentSize), of: controller) }
        let rect = positioningRect.isEmpty ? positioningView.bounds : positioningRect
        source = holder.convertToScreen(positioningView.convert(rect, to: nil))
        (home, placed) = (window.frame.origin, nil)
        progress = start
        isFading = NotchMotion.reduces
        prepare()
        aim(at: 1, isFading ? Self.fading : NotchMotion.popUp)
    }

    override func performClose(_ sender: Any?) {
        if delegate?.popoverShouldClose?(self) == false { return }
        close()
    }

    /// macOS is about to take it away: a press outside it, or its window going.
    fileprivate func closeForSystem() {
        if !isPressedOnItsWidget { performClose(nil) }
    }

    /// A press on the widget it came from is left to that widget, whose click folds it up. Gone
    /// by then, the click would open it again.
    private var isPressedOnItsWidget: Bool {
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown, let anchor, event.window === anchor.window,
              let hit = anchor.window?.contentView?.hitTest(event.locationInWindow) else { return false }
        return hit is NSButton && hit.isDescendant(of: anchor)
    }

    /// Said when it set off, and not again once it is gone.
    fileprivate func willClose(_ notification: Notification) {
        if !isFinishing { owner?.popoverWillClose?(notification) }
    }

    fileprivate func didClose(_ notification: Notification) { owner?.popoverDidClose?(notification) }

    override func close() {
        if isFinishing { return super.close() }
        guard !isLeaving else { return }
        guard super.isShown, let window, window.isVisible else { return super.close() }
        // Those who ask why it closed ask now, while the click that did it is the current event.
        delegate?.popoverWillClose?(Notification(name: NSPopover.willCloseNotification, object: self))
        isLeaving = true
        Self.leaving.append(self)
        window.ignoresMouseEvents = true
        // No longer the notch's child, so that closing the notch does not take it off mid-way.
        if let holder = window.parent {
            parent = holder
            let level = max(window.level.rawValue, holder.level.rawValue + 1)
            holder.removeChildWindow(window)
            window.level = NSWindow.Level(rawValue: level)
        }
        // The keyboard goes back to the app in use.
        if window.isKeyWindow {
            window.orderOut(nil)
            window.orderFrontRegardless()
        }
        if !ticker.isRunning { (home, placed) = (window.frame.origin, nil) }
        height = nil
        isFading = NotchMotion.reduces
        prepare()
        aim(at: 0, isFading ? Self.fading : NotchMotion.popDown)
    }

    /// Reduce Motion: a short fade where it is.
    private static let fading = NotchMotion.Spring(response: NotchMotion.fade / 1.5, damping: 1)

    private func aim(at target: CGFloat, _ spring: NotchMotion.Spring) {
        progress.aim(at: target, spring: spring, duration: spring.settled)
        apply()
        run()
    }

    private func run() {
        guard let root else { return }
        ticker.start(for: root)
        // A window that is hidden on the way gets no refreshes. It still ends where it should.
        backstop?.invalidate()
        let end = Timer(timeInterval: 0.7 * NotchMotion.slowness, repeats: false) { [weak self] _ in self?.settle() }
        RunLoop.main.add(end, forMode: .common)
        backstop = end
    }

    private func tick(_ time: CFTimeInterval) {
        progress.step(time)
        if var spring = height {
            spring.step(time)
            height = spring
            // Glass only moves its lower edge. The other looks take the window along.
            if glass == nil { size(to: spring.value) }
            if !spring.isMoving {
                height = nil
                size(to: spring.target)
            }
        }
        apply()
        if isLeaving, progress.value < 0.02 { return finish() }
        if !progress.isMoving, height == nil { settle() }
    }

    private func settle() {
        if isLeaving { return finish() }
        ticker.stop()
        backstop?.invalidate()
        if let height { size(to: height.target) }
        height = nil
        progress.finish(at: 1)
        apply()
        restore()
    }

    /// Gone at once, with everything put back as it was.
    private func finish() {
        ticker.stop()
        backstop?.invalidate()
        isFinishing = true
        super.close()
        isFinishing = false
        isLeaving = false
        height = nil
        progress.finish(at: 0)
        restore()
        Self.leaving.removeAll { $0 === self }
    }

    // MARK: Size

    /// "Show More", and lists that grow or shrink, take the pop-up with them. On glass the window
    /// is sized once, to the taller of the two, and only the glass's lower edge moves in it, so
    /// that nothing written is laid out again on the way.
    func resize(to asked: NSSize, of controller: NSViewController) {
        let size = Self.whole(asked)
        guard let window, window.isVisible, !isLeaving, !NotchMotion.reduces else {
            height = nil
            return set(size, of: controller)
        }
        if let height, height.target == size.height { return }
        let seen = height?.value ?? contentSize.height
        guard abs(seen - size.height) > 0.5 else {
            height = nil
            return set(size, of: controller)
        }
        if abs(contentSize.width - size.width) > 0.5 { set(NSSize(width: size.width, height: contentSize.height), of: controller) }
        var spring = height ?? NotchRowSpring(value: seen)
        spring.aim(at: size.height, spring: NotchMotion.resize, duration: NotchMotion.resize.settled)
        height = spring
        if !ticker.isRunning { (home, placed) = (window.frame.origin, nil) }
        prepare()
        if glass != nil, size.height > contentSize.height { self.size(to: size.height) }
        apply()
        run()
    }

    private static func whole(_ size: NSSize) -> NSSize { NSSize(width: ceil(size.width), height: ceil(size.height)) }

    private func set(_ size: NSSize, of controller: NSViewController) {
        if controller.preferredContentSize != size { controller.preferredContentSize = size }
        if contentSize != size { contentSize = size }
    }

    private func size(to tall: CGFloat) {
        guard let controller = contentViewController, let window else { return }
        let before = window.frame.size
        set(NSSize(width: contentSize.width, height: tall.rounded()), of: controller)
        // AppKit has just put it under the widget again, and that is where it belongs now.
        if window.frame.size != before { (home, placed) = (window.frame.origin, window.frame.origin) }
    }

    // MARK: Drawing it

    private var glass: NotchGlassView? { root?.subviews.lazy.compactMap { $0 as? NotchGlassView }.first }

    /// What is written on the glass, which is everything beside it.
    private var content: [NSView] { (root?.subviews ?? []).filter { !($0 is NotchGlassView) && !$0.isHidden } }

    private func prepare() {
        guard !isFading else { return }
        if glass != nil {
            for view in content {
                view.wantsLayer = true
                view.layerUsesCoreImageFilters = true
            }
        } else {
            window?.contentView?.wantsLayer = true
        }
    }

    private static func smooth(_ share: CGFloat) -> CGFloat {
        let t = min(1, max(0, share))
        return t * t * (3 - 2 * t)
    }

    private func apply() {
        guard let window, let root else { return }
        let p = progress.value
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if isFading {
            window.alphaValue = min(1, max(0, p))
            return
        }
        // There almost at once on the way out of the widget, and only gone once back in it.
        window.alphaValue = min(1, max(0, p * (isLeaving ? 2.8 : 7)))
        if let glass { grow(glass, in: root, of: window, to: p) }
        else { zoom(window, to: p) }
    }

    /// Where the window is when nothing moves it. AppKit puts it under the widget again whenever
    /// its size changes.
    private func track(_ window: NSWindow) {
        if let placed, window.frame.origin != placed { home = window.frame.origin }
    }

    private func grow(_ glass: NotchGlassView, in root: NSView, of window: NSWindow, to p: CGFloat) {
        track(window)
        let there = min(1, max(0, p))
        // The window starts with its top on the widget's.
        let full = root.convert(root.bounds, to: nil).offsetBy(dx: home.x, dy: home.y)
        let origin = NSPoint(x: home.x, y: home.y + (max(0, source.maxY - full.maxY) * (1 - p)).rounded())
        window.setFrameOrigin(origin)
        placed = window.frame.origin
        // Whole points, or the glass draws what is behind it as plain white.
        let left = (max(0, source.minX - full.minX) * (1 - there)).rounded()
        let right = (max(0, full.maxX - source.maxX) * (1 - there)).rounded()
        // What of its height is not there yet, or no longer, while it changes size.
        let cut = max(0, full.height - (height?.value ?? full.height)).rounded()
        let bottom = (max(0, full.height - source.height) * (1 - there) + cut * there).rounded()
        for constraint in root.constraints where constraint.firstItem === glass {
            switch constraint.firstAttribute {
            case .leading: constraint.constant = left
            case .trailing: constraint.constant = -right
            case .bottom: constraint.constant = -bottom
            default: break
            }
        }
        root.layoutSubtreeIfNeeded()
        focus(root, shape: glass.frame, cut: cut, p: p)
        window.invalidateShadow()
    }

    /// The writing is let in where the glass already is, and sharpens as it settles.
    private func focus(_ root: NSView, shape: NSRect, cut: CGFloat, p: CGFloat) {
        let there = Self.smooth(isLeaving ? (p - 0.6) / 0.35 : (p - 0.45) / 0.5)
        let size = 0.96 + 0.04 * there
        // A line of its own along the bottom rides the glass's edge while that moves.
        let footers = cut > 0 && !root.isFlipped ? content.filter { $0.frame.minY < 20 && $0.frame.height <= 48 && $0.frame.height > 1 } : []
        let floor = footers.map { $0.frame.maxY + cut }.max() ?? shape.minY
        for view in content {
            guard let layer = view.layer else { continue }
            let rides = footers.contains(view)
            var shown = shape
            if rides { shown.origin.y -= cut }
            else if floor > shape.minY { shown = NSRect(x: shape.minX, y: floor, width: shape.width, height: max(0, shape.maxY - floor)) }
            let mask: CAShapeLayer
            if let known = masked.first(where: { $0.layer === layer })?.mask {
                mask = known
            } else {
                mask = CAShapeLayer()
                masked.append((layer, mask, view))
                layer.mask = mask
            }
            let local = view.convert(shown, from: root)
            mask.frame = view.bounds
            let radius = max(0, min(NotchPopoverStyle.glassRadius, min(local.width, local.height) / 2))
            mask.path = CGPath(roundedRect: local, cornerWidth: radius, cornerHeight: radius, transform: nil)
            layer.opacity = Float(there)
            // Toward the top middle, where it came from.
            let pivot = view.convert(NSPoint(x: shape.midX, y: root.isFlipped ? shape.minY : shape.maxY), from: root)
            var transform = CATransform3DMakeTranslation(pivot.x, pivot.y, 0)
            transform = CATransform3DScale(transform, size, size, 1)
            transform = CATransform3DTranslate(transform, -pivot.x, -pivot.y, 0)
            layer.transform = rides ? CATransform3DTranslate(transform, 0, cut, 0) : transform
            if there < 0.98, let blur = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: (1 - there) * 5]) {
                layer.filters = [blur]
            } else {
                layer.filters = nil
            }
        }
    }

    private func zoom(_ window: NSWindow, to p: CGFloat) {
        guard let frame = window.contentView, let layer = frame.layer else { return }
        let size = 0.78 + 0.22 * p
        let point = frame.convert(window.convertPoint(fromScreen: NSPoint(x: source.midX, y: source.minY)), from: nil)
        let pivot = NSPoint(x: min(frame.bounds.maxX, max(frame.bounds.minX, point.x)),
                            y: min(frame.bounds.maxY, max(frame.bounds.minY, point.y)))
        var transform = CATransform3DMakeTranslation(pivot.x - layer.anchorPoint.x * frame.bounds.width,
                                                     pivot.y - layer.anchorPoint.y * frame.bounds.height, 0)
        transform = CATransform3DScale(transform, size, size, 1)
        layer.transform = CATransform3DTranslate(transform, -(pivot.x - layer.anchorPoint.x * frame.bounds.width),
                                                 -(pivot.y - layer.anchorPoint.y * frame.bounds.height), 0)
        window.invalidateShadow()
    }

    private func restore() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, _, _) in masked {
            layer.mask = nil
            layer.filters = nil
            layer.opacity = 1
            layer.transform = CATransform3DIdentity
        }
        masked = []
        if let root, let glass {
            for constraint in root.constraints where constraint.firstItem === glass { constraint.constant = 0 }
        }
        if let window {
            if !isLeaving, window.isVisible {
                if let placed, window.frame.origin == placed { window.setFrameOrigin(home) }
                window.alphaValue = 1
                window.invalidateShadow()
            }
            window.ignoresMouseEvents = false
        }
        window?.contentView?.layer?.transform = CATransform3DIdentity
        placed = nil
        CATransaction.commit()
    }
}

/// Hears from macOS in the widget's place, and passes on what widgets listen for.
private final class NotchPopoverGate: NSObject, NSPopoverDelegate {
    weak var popover: NotchPopover?

    func popoverShouldClose(_: NSPopover) -> Bool {
        popover?.closeForSystem()
        return false
    }

    func popoverWillClose(_ notification: Notification) { popover?.willClose(notification) }
    func popoverDidClose(_ notification: Notification) { popover?.didClose(notification) }
}

/// What is left for a moment of a row that has gone.
private final class NotchLeavingPicture: NSImageView {
    override func hitTest(_: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }
}

/// The light under the pointer for things a view draws itself. Each fades in and out on its
/// own, and nothing runs once they are all where they are going.
final class NotchLights {
    private var springs: [Int: NotchRowSpring] = [:]
    private weak var view: NSView?
    private lazy var ticker = NotchTicker { [weak self] in self?.step($0) }

    init(_ view: NSView) { self.view = view }

    var isRunning: Bool { ticker.isRunning }

    /// How lit this one is, 0 to 1.
    subscript(_ key: Int) -> CGFloat { min(1, max(0, springs[key]?.value ?? 0)) }

    func set(_ key: Int, _ on: Bool) {
        var spring = springs[key] ?? NotchRowSpring()
        let target: CGFloat = on ? 1 : 0
        guard let view, spring.target != target else { return }
        view.needsDisplay = true
        if view.window?.isVisible == true {
            spring.aim(at: target, spring: NotchMotion.hover, duration: NotchMotion.hover.settled)
            springs[key] = spring
            ticker.start(for: view)
        } else {
            spring.finish(at: target)
            springs[key] = spring
        }
    }

    /// All there at once, for a view that is going away or whose things have moved.
    func rest() {
        ticker.stop()
        springs = springs.mapValues { NotchRowSpring(value: $0.target) }
    }

    private func step(_ time: CFTimeInterval) {
        for key in springs.keys { springs[key]?.step(time) }
        view?.needsDisplay = true
        if !springs.values.contains(where: \.isMoving) { ticker.stop() }
    }
}

/// What the rest of the notch asks of a pop-up's movement, and what the controls in one use.
enum NotchPopoverMotion {
    /// Sets a layer's value and lets it get there on a spring, from where it is seen now. Core
    /// Animation does the moving, so nothing runs here and nothing is left when it arrives.
    static func ease(_ view: NSView, _ keyPath: String, to value: Any?, _ spring: NotchMotion.Spring) {
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        let from = (layer.presentation() ?? layer).value(forKeyPath: keyPath)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(value, forKeyPath: keyPath)
        CATransaction.commit()
        guard view.window?.isVisible == true, from != nil else { return layer.removeAnimation(forKey: keyPath) }
        let animation = spring.animation(keyPath)
        animation.fromValue = from
        layer.add(animation, forKey: keyPath)
    }

    /// A list made afresh, moved softly: a row that stayed slides from where it was, a new one
    /// fades in, and one that is gone fades out where it stood. A picture of it, which takes no
    /// clicks and is not read out, does the leaving. Reduce Motion: fades only.
    static func rebuild<Key: Hashable>(_ list: NSView, rows: () -> [(Key, NSView)], _ make: () -> Void) {
        guard list.window?.isVisible == true, !rows().isEmpty else { return make() }
        var before: [Key: (frame: NSRect, seen: NSBitmapImageRep?)] = [:]
        for (key, row) in rows() {
            let seen = row.bitmapImageRepForCachingDisplay(in: row.bounds)
            if let seen { row.cacheDisplay(in: row.bounds, to: seen) }
            before[key] = (row.frame, seen)
        }
        make()
        list.layoutSubtreeIfNeeded()
        var stayed = Set<Key>()
        for (key, row) in rows() {
            row.wantsLayer = true
            guard let layer = row.layer else { continue }
            if let old = before[key] {
                stayed.insert(key)
                guard old.frame.origin != row.frame.origin, !NotchMotion.reduces else { continue }
                let slide = NotchMotion.change.animation("position")
                slide.fromValue = NSValue(point: old.frame.origin)
                layer.add(slide, forKey: "moved")
            } else {
                let arrive = CABasicAnimation(keyPath: "opacity")
                arrive.fromValue = 0
                arrive.duration = NotchMotion.fade
                layer.add(arrive, forKey: "arrived")
            }
        }
        for (key, old) in before where !stayed.contains(key) {
            guard let seen = old.seen else { continue }
            let image = NSImage(size: old.frame.size)
            image.addRepresentation(seen)
            let ghost = NotchLeavingPicture(frame: old.frame)
            ghost.image = image
            ghost.wantsLayer = true
            list.addSubview(ghost)
            CATransaction.begin()
            CATransaction.setCompletionBlock { ghost.removeFromSuperview() }
            let go = CABasicAnimation(keyPath: "opacity")
            go.fromValue = 1
            go.toValue = 0
            go.duration = NotchMotion.fade
            go.fillMode = .forwards
            go.isRemovedOnCompletion = false
            ghost.layer?.add(go, forKey: "left")
            CATransaction.commit()
        }
    }

    /// A press: a little smaller about the middle at once, and back up with a small bounce.
    /// A wide row gives way by no more than a small button does. The view itself stays, and so
    /// does what a click hits. Reduce Motion has none of it.
    static func press(_ view: NSView, _ down: Bool) {
        guard !NotchMotion.reduces, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let size = down ? 1 - min(0.04, 5 / max(view.bounds.width, view.bounds.height)) : 1
        var transform = CATransform3DIdentity
        if down {
            transform = CATransform3DMakeTranslation(view.bounds.width / 2 * (1 - size), view.bounds.height / 2 * (1 - size), 0)
            transform = CATransform3DScale(transform, size, size, 1)
        }
        ease(view, "transform", to: NSValue(caTransform3D: transform), down ? NotchMotion.press : NotchMotion.release)
    }

    /// A pop-up that does not grow out of a widget is there at once, as finished glass, and only
    /// what is written on it fades in. One that does brings its writing with it.
    static func contentArrives(beside glass: NSView) {
        guard !NotchPopover.isOpening, !NotchMotion.reduces else { return }
        for view in glass.superview?.subviews ?? [] where view !== glass {
            view.wantsLayer = true
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = 0.1
            view.layer?.add(fade, forKey: "popoverContent")
        }
    }
}
