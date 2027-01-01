import Cocoa
import QuartzCore

/// Calls back once per screen refresh while something in the notch is moving.
final class NotchTicker: NSObject {
    private var timer: Timer?
    private var link: AnyObject?
    private var last: CFTimeInterval = 0
    private let onTick: (CFTimeInterval) -> Void

    init(_ onTick: @escaping (CFTimeInterval) -> Void) { self.onTick = onTick }
    deinit { stop() }

    var isRunning: Bool { timer != nil || link != nil }

    func start(for view: NSView) {
        guard !isRunning else { return }
        last = CACurrentMediaTime()
        // A window nobody can see gets no screen refreshes to follow.
        if #available(macOS 14.0, *), let window = view.window, window.alphaValue > 0 {
            let link = view.displayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            let timer = Timer(timeInterval: 1 / 120, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if #available(macOS 14.0, *) { (link as? CADisplayLink)?.invalidate() }
        link = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let step = min(1 / 20, max(1 / 500, now - last))
        last = now
        onTick(step / NotchMotion.slowness)
    }
}

/// How far a spring has travelled from 0 to 1, a little past it, and back.
enum NotchSpring {
    static let duration: CFTimeInterval = 0.62
    static func progress(_ time: CFTimeInterval, response: Double = 0.36, damping: Double = 0.78) -> CGFloat {
        guard time > 0 else { return 0 }
        guard time < duration else { return 1 }
        let speed = 2 * Double.pi / response
        let swing = speed * (1 - damping * damping).squareRoot()
        return CGFloat(1 - exp(-damping * speed * time) * (cos(swing * time) + damping * speed / swing * sin(swing * time)))
    }
    static func mix(_ from: CGFloat, _ to: CGFloat, _ amount: CGFloat) -> CGFloat { from + (to - from) * amount }
    static func mix(_ from: NSRect, _ to: NSRect, _ amount: CGFloat) -> NSRect {
        NSRect(x: mix(from.minX, to.minX, amount), y: mix(from.minY, to.minY, amount),
               width: max(1, mix(from.width, to.width, amount)), height: max(1, mix(from.height, to.height, amount)))
    }
}

/// The widget in your hand. It floats above every window, follows the pointer, and
/// springs into its place when the notch takes hold of it.
final class NotchGhost {
    private let panel: NSPanel
    private let host = NSView()
    private let plate = CALayer()
    private let tile = CALayer()
    /// Liquid Glass carries the module itself. A transform would break its glass, so it is the
    /// frame that grows.
    private var glass: NotchGlassView?
    private var blur: NotchGlassBlur?
    /// Lifted off the notch, a module casts a shadow. None of it lies under the glass.
    private let shadow = CALayer()
    /// Where the module is on the screen, or nil once it is all but gone.
    var onMoved: ((NSRect?) -> Void)?
    let size: NSSize

    private enum Goal { case pointer, place(NSRect) }
    private var goal = Goal.pointer
    private var pointer: NSPoint
    /// Where on the tile it was picked up, so it does not jump to the pointer.
    let grip: NSSize
    /// What is left of the last jump between goals. Springs to nothing.
    private var slack = NSSize.zero
    private var speed = NSSize.zero
    private var lift: CGFloat = 0
    private var scale: CGFloat
    private var alpha: CGFloat = 0
    private var isLeaving = false
    private var isFading = false
    private var onLanded: (() -> Void)?
    private var ticker: NotchTicker!
    var isSmall = false
    /// Held over the outline of its spot, it is drawn thinly enough to see that through it.
    var isSeeThrough = false
    private var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(image: CGImage?, size: NSSize, module: NotchGlassModule? = nil, from start: NSRect?, pointer: NSPoint, over notch: NSWindow) {
        self.size = size
        self.pointer = pointer
        grip = start.map { NSSize(width: $0.midX - pointer.x, height: $0.midY - pointer.y) } ?? .zero
        scale = start == nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.6 : 1
        // Room around the tile for its shadow. A module's reaches further.
        let margin: CGFloat = module == nil ? 40 : 64
        let bounds = NSRect(x: 0, y: 0, width: size.width + margin * 2, height: size.height + margin * 2)
        panel = (module == nil ? NSPanel.self : NotchGlassPanel.self).init(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: notch.level.rawValue + 1)
        panel.alphaValue = notch.alphaValue
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.setAccessibilityElement(false)
        // Views cannot go in a layer this class hosts itself.
        if module == nil { host.layer = CALayer() }
        host.wantsLayer = true
        host.frame = bounds
        panel.contentView = host

        let body = NSRect(x: margin, y: margin, width: size.width, height: size.height)
        plate.frame = body.insetBy(dx: -5, dy: -5)
        plate.backgroundColor = NSColor(srgbRed: 0.03, green: 0.05, blue: 0.06, alpha: 0.96).cgColor
        plate.cornerRadius = min(20, plate.frame.height / 2)
        plate.cornerCurve = .continuous
        plate.borderWidth = 1.5
        plate.borderColor = NotchPalette.current.rim.withAlphaComponent(0.85).cgColor
        plate.shadowColor = NSColor.black.cgColor
        plate.shadowRadius = 14
        plate.shadowOffset = CGSize(width: 0, height: -9)
        plate.shadowOpacity = 0.5
        tile.frame = body
        tile.contents = image
        tile.contentsGravity = .resizeAspect
        if var module {
            module.hovered = false
            module.pressed = false
            module.lit = nil
            module.selected = false
            module.lifted = true
            let view = NotchGlassView(module)
            // A widget with controls of its own, such as the Dock, is a picture of them on glass.
            if module.content == .plain, let image {
                let cover = NSView()
                cover.wantsLayer = true
                cover.layer?.contents = image
                cover.layer?.contentsGravity = .resizeAspect
                cover.autoresizingMask = [.width, .height]
                view.addSubview(cover)
            }
            shadow.shadowColor = NSColor.black.cgColor
            shadow.shadowRadius = 16
            shadow.shadowOffset = CGSize(width: 0, height: -10)
            shadow.zPosition = -1
            host.layer?.addSublayer(shadow)
            // As under the row, so that what it covers shows, blurred and bent, through its glass.
            blur = NotchGlassBlur(reach: 0, radius: 1.5)
            if let blur { host.addSubview(blur) }
            host.addSubview(view)
            glass = view
        } else {
            host.layer?.addSublayer(plate)
            host.layer?.addSublayer(tile)
        }
        ticker = NotchTicker { [weak self] in self?.step($0) }
        show()
        panel.orderFrontRegardless()
        ticker.start(for: host)
    }

    deinit {
        ticker.stop()
        panel.orderOut(nil)
    }

    private var center: NSPoint {
        switch goal {
        case .pointer: return NSPoint(x: pointer.x + grip.width, y: pointer.y + grip.height)
        case let .place(rect): return NSPoint(x: rect.midX, y: rect.midY)
        }
    }
    /// A crowded piece has less room than the widget would like.
    private var placedScale: CGFloat? {
        guard case let .place(rect) = goal else { return nil }
        return max(0.4, min(1, rect.width / size.width, rect.height / size.height))
    }
    var isPlaced: Bool { if case .place = goal { return true }; return false }

    /// Changing goals keeps the ghost where it is and lets the spring carry it over.
    private func aim(at next: Goal) {
        let before = center
        goal = next
        guard !reducesMotion else { slack = .zero; return }
        slack.width += before.x - center.x
        slack.height += before.y - center.y
    }

    func follow(_ mouse: NSPoint) {
        if isPlaced { aim(at: .pointer) }
        pointer = mouse
        // Between events the ghost stays under the pointer, not a frame behind it.
        show()
    }

    func snap(to rect: NSRect) {
        if case let .place(current) = goal, current == rect { return }
        aim(at: .place(rect))
        ticker.start(for: host)
    }

    /// Flies to a place, then hands over to the real tile.
    func land(on rect: NSRect, then: @escaping () -> Void) {
        isSeeThrough = false
        snap(to: rect)
        onLanded = then
    }

    /// Shrinks away, into something when it was dropped on it.
    func leave(into rect: NSRect? = nil) {
        if let rect { snap(to: rect) }
        isLeaving = true
        depart()
    }

    /// The real tile is drawn now, so there is nothing left to do but fade.
    func fade() {
        isFading = true
        depart()
    }

    private func depart() {
        onLanded = nil
        Self.departing.append(self)
        ticker.start(for: host)
    }
    /// Ghosts nobody holds any more, until they are out of sight.
    private static var departing: [NotchGhost] = []

    private func step(_ time: CFTimeInterval) {
        let steps = max(1, Int((time * 480).rounded(.up)))
        let part = CGFloat(time) / CGFloat(steps)
        for _ in 0..<steps {
            speed.width += (-540 * slack.width - 35 * speed.width) * part
            speed.height += (-540 * slack.height - 35 * speed.height) * part
            slack.width += speed.width * part
            slack.height += speed.height * part
        }
        func ease(_ value: inout CGFloat, to target: CGFloat, _ rate: CGFloat) { value += (target - value) * (1 - exp(-rate * CGFloat(time))) }
        ease(&lift, to: isPlaced || isLeaving ? 0 : 1, 16)
        ease(&alpha, to: isLeaving || isFading ? 0 : isSeeThrough && glass == nil ? 0.66 : 1, 24)
        if reducesMotion {
            // No movement and no growing or shrinking, only a fade.
            speed = .zero
            scale = placedScale ?? (isSmall ? 0.62 : 1)
        } else {
            ease(&scale, to: isLeaving ? 0.45 : placedScale ?? (isSmall ? 0.62 : glass != nil ? 1.1 : size.height < 40 ? 1.2 : 1.05), 18)
        }
        show()
        if isLeaving || isFading, alpha < 0.03 {
            ticker.stop()
            panel.orderOut(nil)
            Self.departing.removeAll { $0 === self }
        } else if isPlaced, let landed = onLanded, hypot(slack.width, slack.height) < 1.2, hypot(speed.width, speed.height) < 60 {
            onLanded = nil
            landed()
        }
    }

    private func show() {
        let point = center
        panel.setFrameOrigin(NSPoint(x: point.x + slack.width - host.bounds.midX, y: point.y + slack.height - host.bounds.midY))
        if let glass {
            host.alphaValue = alpha
            let grown = NSRect(x: host.bounds.midX - size.width * scale / 2, y: host.bounds.midY - size.height * scale / 2,
                               width: size.width * scale, height: size.height * scale)
            glass.frame = NotchGlass.aligned(grown, in: host)
            blur?.cover(glass.frame, below: host.bounds.maxY)
            castShadow(of: glass)
            onMoved?(alpha > 0.3 ? panel.convertToScreen(glass.frame) : nil)
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.layer?.opacity = Float(alpha)
        // Over its spot the outline is the only rim, so the two are not mistaken for each other.
        plate.opacity = Float(lift) * (isSeeThrough ? 0.4 : 1)
        plate.borderWidth = isSeeThrough ? 0 : 1.5
        let transform = CATransform3DMakeScale(scale, scale, 1)
        plate.transform = transform
        tile.transform = transform
        CATransaction.commit()
    }

    private func castShadow(of glass: NotchGlassView) {
        let radius = min(glass.module.radius ?? NotchGlass.radius, glass.frame.height / 2, glass.frame.width / 2)
        let shape = CGPath(roundedRect: glass.frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let outside = CGMutablePath()
        outside.addRect(host.bounds)
        outside.addPath(shape)
        let mask = CAShapeLayer()
        mask.path = outside
        mask.fillRule = .evenOdd
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadow.frame = host.bounds
        shadow.shadowPath = shape
        shadow.shadowOpacity = 0.4 + 0.3 * Float(lift)
        shadow.mask = mask
        CATransaction.commit()
    }

#if STUDIO_SELF_TEST
    var window: NSWindow { panel }
    /// For pictures of a carry, which is in a window of its own.
    func draw(in context: CGContext, over window: NSWindow) {
        context.saveGState()
        context.translateBy(x: panel.frame.minX - window.frame.minX, y: panel.frame.minY - window.frame.minY)
        context.setAlpha(alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        host.layer?.render(in: context)
        context.endTransparencyLayer()
        context.restoreGState()
    }
#endif

    // MARK: What it looks like

    static func image(size: NSSize, scale: CGFloat, draw: (NSRect) -> Void) -> CGImage? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * scale)), pixelsHigh: Int(ceil(size.height * scale)),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        // The context takes its scale from this, so it has to come first.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let rect = NSRect(origin: .zero, size: size)
        NotchTile.flipped(in: rect) { draw(rect) }
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    /// The widget as its tile would be drawn, or as it looks now when it draws itself. Liquid
    /// Glass is carried as a module, which cannot be pictured.
    static func picture(of view: NSView, scale: CGFloat) -> (image: CGImage?, size: NSSize, module: NotchGlassModule?)? {
        let fitted = { NSSize(width: NotchPiecesView.size(of: view, look: look).ideal, height: NotchGlass.isOn ? NotchTile.height : 30) }
        if NotchGlass.isOn, let module = NotchGlass.module(of: view) {
            return (nil, view.window == nil ? fitted() : view.bounds.size, module)
        }
        var readout: NotchReadout?
        if let button = view as? CustomHeightButton, let item = (button.cell as? CustomButtonCell)?.parentItem, item.drawsAsTile { readout = item.notchReadout }
        if let shelf = view as? NotchFileShelfView { readout = shelf.notchReadout }
        if let airDrop = view as? NotchAirDropView { readout = airDrop.notchReadout }
        if let readout { return picture(of: readout, size: view.window == nil ? nil : view.bounds.size, scale: scale) }
        if view.window == nil {
            view.frame.size = fitted()
            view.layoutSubtreeIfNeeded()
        }
        let behind = NotchGlass.glass(in: view)
        behind?.isHidden = true
        defer { behind?.isHidden = false }
        guard let image = snapshot(of: view) else { return nil }
        return (image, view.bounds.size, NotchGlass.isOn ? NotchGlassModule(.plain) : nil)
    }

    static func picture(of readout: NotchReadout, size: NSSize?, scale: CGFloat) -> (image: CGImage?, size: NSSize, module: NotchGlassModule?) {
        let ideal = NotchTile.size(of: readout, look: look)
        let size = size ?? NSSize(width: ideal.ideal, height: ideal.isMini ? NotchTile.miniHeight : NotchTile.height)
        if NotchGlass.isOn { return (nil, size, NotchGlass.module(for: readout)) }
        return (image(size: size, scale: scale) { NotchTile.draw(readout, in: $0, look: look, state: .init()) }, size, nil)
    }
    /// Classic has no tiles of its own, so what it carries looks like a dial.
    private static var look: NotchLook { NotchLook.current.isPieces ? .current : .dials }

    static func snapshot(of view: NSView) -> CGImage? {
        guard view.bounds.width > 0, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.cgImage
    }
}
