import Cocoa
import QuartzCore

/// One floating piece of the notch. Its content can be wider than it is, in which
/// case it scrolls sideways and fades at the edge that has more.
final class NotchPieceView: NSView {
    private let shadowLayer = CALayer()
    private let fillLayer = CAGradientLayer()
    private let clip = NSView()
    private let fade = CAGradientLayer()
    private(set) weak var content: NSView?
    private var contentWidth: CGFloat = 0
    private(set) var offset: CGFloat = 0
    /// How far it can scroll once the tiles have finished sliding.
    var scrollRoom: CGFloat = 0
    var showsDropHint = false { didSet { if showsDropHint != oldValue { needsLayout = true } } }
    /// The section a widget from Studio would snap into.
    var isWelcoming = false {
        didSet {
            guard isWelcoming != oldValue else { return }
            fillLayer.borderColor = isWelcoming ? NotchPalette.current.rim.cgColor : rim
            fillLayer.borderWidth = isWelcoming ? 2 : 1
        }
    }
    private var rim: CGColor?

    var isScrollable: Bool { contentWidth > clip.bounds.width + 0.5 }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        shadowLayer.backgroundColor = NSColor.black.cgColor
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.34
        shadowLayer.shadowRadius = 11
        shadowLayer.shadowOffset = CGSize(width: 0, height: -9)
        fillLayer.masksToBounds = true
        fillLayer.borderWidth = 1
        fillLayer.startPoint = CGPoint(x: 0, y: 0.62)
        fillLayer.endPoint = CGPoint(x: 1, y: 0.38)
        for item in [shadowLayer, fillLayer] {
            item.cornerRadius = NotchPieceLayout.radius
            item.cornerCurve = .continuous
            layer?.addSublayer(item)
        }
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        clip.layer?.cornerCurve = .continuous
        clip.layer?.cornerRadius = NotchPieceLayout.radius - NotchPieceLayout.padding
        addSubview(clip)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setColors(_ colors: [NSColor], rim: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillLayer.colors = colors.map(\.cgColor)
        self.rim = rim.cgColor
        fillLayer.borderColor = isWelcoming ? NotchPalette.current.rim.cgColor : rim.cgColor
        CATransaction.commit()
    }

    func setContent(_ view: NSView?) {
        guard content !== view || view?.superview !== clip else { return }
        clip.subviews.filter { $0 !== view }.forEach { $0.removeFromSuperview() }
        content = view
        offset = 0
        guard let view else { return }
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = []
        clip.addSubview(view)
    }

    func layoutPiece(frame: NSRect, contentWidth: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.frame = frame
        shadowLayer.frame = bounds
        shadowLayer.shadowPath = CGPath(roundedRect: bounds, cornerWidth: NotchPieceLayout.radius, cornerHeight: NotchPieceLayout.radius, transform: nil)
        fillLayer.frame = bounds
        clip.frame = bounds.insetBy(dx: NotchPieceLayout.padding, dy: NotchPieceLayout.padding)
        self.contentWidth = max(contentWidth, clip.bounds.width)
        scroll(to: offset)
        CATransaction.commit()
        needsDisplay = true
    }

    private func scroll(to target: CGFloat) {
        offset = min(max(0, target), max(0, contentWidth - clip.bounds.width, scrollRoom))
        content?.frame = NSRect(x: -offset, y: 0, width: contentWidth, height: clip.bounds.height)
        guard isScrollable, clip.bounds.width > 0 else {
            clip.layer?.mask = nil
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let edge = min(0.4, 26 / clip.bounds.width)
        let clear = NSColor(white: 0, alpha: 0.08).cgColor, solid = NSColor.black.cgColor
        fade.frame = clip.bounds
        fade.colors = [offset > 1 ? clear : solid, solid, solid, offset < contentWidth - clip.bounds.width - 1 ? clear : solid]
        fade.locations = [0, NSNumber(value: Double(edge)), NSNumber(value: Double(1 - edge)), 1]
        clip.layer?.mask = fade
        CATransaction.commit()
    }

    /// Brings a tile into view, for keyboard-free access from Studio and VoiceOver.
    func reveal(_ view: NSView) {
        guard isScrollable, let content, view.isDescendant(of: content) else { return }
        reveal(content.convert(view.bounds, from: view), in: clip.bounds.width)
    }

    /// The same for a place in the contents, in a piece that is on its way to another width.
    func reveal(_ frame: NSRect, in width: CGFloat) {
        if frame.minX < offset { scroll(to: frame.minX - 12) }
        else if frame.maxX > offset + width { scroll(to: frame.maxX - width + 12) }
    }

    /// Keeps going while a widget is held near one end.
    func nudge(by distance: CGFloat) -> Bool {
        let before = offset
        if isScrollable { scroll(to: offset + distance) }
        return offset != before
    }

    override func scrollWheel(with event: NSEvent) {
        guard isScrollable else { return super.scrollWheel(with: event) }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        scroll(to: offset - sideways * (event.hasPreciseScrollingDeltas ? 1 : 12))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Sits above the fill, so an empty piece in Studio can say what it is for.
    override func draw(_ dirtyRect: NSRect) {}

    override func layout() {
        super.layout()
        hint.isHidden = !showsDropHint
        hint.frame = bounds
    }
    private lazy var hint: NotchDropHint = {
        let view = NotchDropHint(frame: bounds)
        addSubview(view)
        return view
    }()
}

private final class NotchDropHint: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 8), xRadius: 14, yRadius: 14)
        outline.setLineDash([5, 4], count: 2, phase: 0)
        outline.lineWidth = 1.5
        NSColor(white: 1, alpha: 0.4).setStroke()
        outline.stroke()
        NotchTile.logo("plus", in: NSRect(x: bounds.midX - 8, y: bounds.midY - 8, width: 16, height: 16), color: NSColor(white: 1, alpha: 0.75))
    }
}

/// The strip beside the camera: contour lines, and whatever is live right now.
final class NotchWingsView: NSView {
    enum Side: Int { case left, right }

    var cameraWidth: CGFloat = 0
    /// How far each wing reaches from the camera. Zero hides it.
    var reach: (left: CGFloat, right: CGFloat) = (0, 0) { didSet { if reach != oldValue { needsDisplay = true; layoutWave() } } }
    var live: (left: NotchReadout?, right: NotchReadout?) = (nil, nil) { didSet { needsDisplay = true; layoutWave() } }
    /// One live thing, shown half on each side: its picture on the left, how it is going on the right.
    var isShared = false { didSet { if isShared != oldValue { needsDisplay = true; layoutWave() } } }
    private let wave = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for _ in 0..<7 {
            let bar = CALayer()
            bar.cornerRadius = 1.5
            wave.addSublayer(bar)
        }
        wave.isHidden = true
        layer?.addSublayer(wave)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    func rect(_ side: Side) -> NSRect {
        let width = side == .left ? reach.left : reach.right
        let x = side == .left ? bounds.midX - cameraWidth / 2 - width : bounds.midX + cameraWidth / 2
        return NSRect(x: x, y: 0, width: width, height: bounds.height)
    }

    /// The least a live reading needs. Below this it is not worth squeezing in.
    static func leastWidth(for readout: NotchReadout) -> CGFloat {
        if case .media = readout.kind { return 46 }
        return 55 + NotchTile.width(liveText(readout), liveFont) + 1
    }
    private static let liveFont = NotchTile.valueFont(13.5)
    private static func liveText(_ readout: NotchReadout) -> String {
        switch readout.kind {
        case let .gauge(text, _), let .value(text): return text
        default: return readout.name
        }
    }
    /// The narrowest a side can be and still hold a picture.
    static let leastReach: CGFloat = 22
    /// How far the outer edge curves in from the top corner.
    static func flare(_ width: CGFloat) -> CGFloat { width >= 44 ? min(14, width * 0.1) : 1 }
    /// Space at the outer end of a wing.
    private static func inset(_ width: CGFloat) -> CGFloat { flare(width) + (width >= 44 ? 7 : 3) }
    private static func pictureSize(_ width: CGFloat) -> CGFloat { width >= 44 ? 23 : min(20, width - 7) }

    /// The reading in as few letters as it takes, for when the menu bar leaves little room.
    static func shortText(_ text: String) -> String? {
        let clock = text.split(separator: ":").compactMap { Int($0) }
        if clock.count == 3 { return "\(clock[0])h" }
        if clock.count == 2 { return clock[0] > 0 ? "\(clock[0])m" : "\(clock[1])s" }
        if let minutes = text.split(separator: " ").compactMap({ Int($0) }).first, text.contains("min") { return "\(minutes)m" }
        return text.count <= 4 ? text : nil
    }

    /// Room a side needs for what it shows, without its contour lines.
    private func contentWidth(_ side: Side) -> CGFloat {
        let width = side == .left ? reach.left : reach.right
        guard let readout = side == .left ? live.left : live.right else { return 12 }
        let inset = Self.inset(width)
        if isShared, side == .right {
            if case .media = readout.kind { return inset + waveSize(width).width + 4 }
            return inset + min(width, NotchTile.width(Self.liveText(readout), Self.liveFont)) + 6
        }
        if isShared || width < Self.leastWidth(for: readout) { return inset + Self.pictureSize(width) + 4 }
        return Self.leastWidth(for: readout)
    }

    private func waveSize(_ width: CGFloat) -> (bars: Int, step: CGFloat, width: CGFloat) { width >= 60 ? (7, 5.5, 36) : (4, 4.5, 16.5) }

    private static let waveHeights: [CGFloat] = [0.5, 0.9, 0.6, 1, 0.45, 0.75, 0.55]

    /// The bars move on the display server, so the app itself does no work for them.
    private func layoutWave() {
        guard case let .media(_, _, _, _, isPlaying)? = live.left?.kind, isShared ? reach.right > 0 : reach.left > 104 else {
            wave.isHidden = true
            wave.sublayers?.forEach { $0.removeAllAnimations() }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wave.isHidden = false
        let height: CGFloat = 15
        let size = waveSize(isShared ? reach.right : reach.left)
        wave.frame = NSRect(x: isShared ? rect(.right).maxX - Self.inset(reach.right) - size.width : rect(.left).minX + Self.inset(reach.left) + 31,
                            y: (bounds.height - height) / 2, width: size.width, height: height)
        let moves = isPlaying && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        for (index, bar) in (wave.sublayers ?? []).enumerated() {
            let full = height * Self.waveHeights[index]
            bar.isHidden = index >= size.bars
            bar.backgroundColor = NotchPalette.current.rim.cgColor
            bar.bounds = CGRect(x: 0, y: 0, width: 3, height: isPlaying ? full : 3)
            bar.position = CGPoint(x: CGFloat(index) * size.step + 1.5, y: height / 2)
            if !moves { bar.removeAllAnimations() } else if bar.animation(forKey: "sound") == nil {
                let beat = CABasicAnimation(keyPath: "transform.scale.y")
                beat.fromValue = 0.42
                beat.toValue = 1
                beat.duration = 0.46 + Double(index % 4) * 0.11
                beat.autoreverses = true
                beat.repeatCount = .infinity
                beat.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                if #available(macOS 12.0, *) { beat.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 15) }
                bar.add(beat, forKey: "sound")
            }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layoutWave()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard cameraWidth > 0 else { return }
        let rim = NotchPalette.current.rim
        // The bright contour lines that sweep around the camera, as many as there is room for. The same on both sides.
        let spare = [(reach.left, Side.left), (reach.right, .right)].filter { $0.0 > 0 }.map { $0.0 - contentWidth($0.1) }.min() ?? 0
        let count = min(7, max(1, Int(spare / 5)))
        for (side, direction) in [(Side.left, CGFloat(-1)), (.right, 1)] {
            let width = side == .left ? reach.left : reach.right
            guard width > 0 else { continue }
            let readout = side == .left ? live.left : live.right
            for i in 0..<count {
                let distance = CGFloat(i) * 5
                let edge = bounds.midX + direction * (cameraWidth / 2 + distance)
                let path = NSBezierPath()
                path.move(to: NSPoint(x: edge, y: bounds.maxY))
                path.line(to: NSPoint(x: edge, y: 13))
                path.curve(to: NSPoint(x: edge - direction * (13 + distance * 0.5), y: 0.6),
                           controlPoint1: NSPoint(x: edge, y: 5), controlPoint2: NSPoint(x: edge - direction * 5, y: 0.6))
                path.lineWidth = 1.5
                rim.withAlphaComponent(pow(1 - CGFloat(i) / CGFloat(count), 1.25)).setStroke()
                path.stroke()
            }
            if let readout { drawLive(readout, side: side) }
        }
    }

    private func drawLive(_ readout: NotchReadout, side: Side) {
        let area = rect(side)
        let inset = Self.inset(area.width)
        NotchTile.flipped(in: bounds) {
            let middle = bounds.height / 2
            let ink = NotchTile.Ink(tint: NotchPieceColors.color(readout.tint), text: NotchPieceColors.text,
                                    secondary: NotchPieceColors.secondaryText, track: NSColor(white: 1, alpha: 0.24))
            let showsText = isShared ? side == .right : area.width >= Self.leastWidth(for: readout)
            let showsPicture = !isShared || side == .left
            let size = Self.pictureSize(area.width)
            if case let .media(_, _, artwork, _, _) = readout.kind {
                guard showsPicture else { return }
                NotchTile.drawArtwork(artwork, in: NSRect(x: side == .left ? area.minX + inset : area.maxX - inset - size, y: middle - size / 2, width: size, height: size), radius: size / 4 + 0.25, ink: ink)
                return
            }
            var value = Self.liveText(readout)
            var progress: Double?
            if case let .gauge(_, amount) = readout.kind { progress = amount }
            var font = Self.liveFont
            if !showsPicture {
                let room = area.width - inset - 4
                if NotchTile.width(value, font) + 1 > room {
                    guard let short = Self.shortText(value) else {
                        // Only that it is on.
                        ink.tint.setFill()
                        NSBezierPath(ovalIn: NSRect(x: area.maxX - inset - size / 2 - 3.5, y: middle - 3.5, width: 7, height: 7)).fill()
                        return
                    }
                    value = short
                    font = [CGFloat(11), 10, 9].map { NotchTile.valueFont($0) }.first { NotchTile.width(short, $0) + 1 <= area.width - 4 } ?? NotchTile.valueFont(8.5)
                }
                let words = NotchTile.width(value, font) + 1
                let x = area.width >= 44 ? area.maxX - inset - words : area.midX - words / 2 + 1
                let height = ceil(font.ascender - font.descender)
                NotchTile.text(value, font, ink.text, in: NSRect(x: x, y: middle - height / 2, width: words + 2, height: height + 2))
                return
            }
            let words = showsText ? min(area.width - inset * 2 - 25, NotchTile.width(value, font) + 1) : 0
            let x = side == .left ? area.minX + inset : area.maxX - inset - (showsText ? words + 27 : 20)
            let logo = showsText || area.width >= 44 ? NSRect(x: x, y: middle - 10, width: 20, height: 20)
                : NSRect(x: side == .left ? area.minX + inset : area.maxX - inset - size, y: middle - size / 2, width: size, height: size)
            if let progress {
                let ring = NSBezierPath()
                ring.appendArc(withCenter: NSPoint(x: logo.midX, y: logo.midY), radius: logo.width * 0.41, startAngle: 0, endAngle: 360)
                ring.lineWidth = 3.4
                ink.track.setStroke()
                ring.stroke()
                let filled = NSBezierPath()
                filled.appendArc(withCenter: NSPoint(x: logo.midX, y: logo.midY), radius: logo.width * 0.41, startAngle: -90, endAngle: -90 + 360 * CGFloat(min(1, max(0.01, progress))))
                filled.lineWidth = 3.4
                filled.lineCapStyle = .round
                ink.tint.setStroke()
                filled.stroke()
            } else {
                NotchTile.logo(readout.symbol, in: logo.insetBy(dx: 1.5, dy: 1.5), color: ink.tint)
            }
            if showsText { NotchTile.text(value, font, ink.text, in: NSRect(x: x + 27, y: middle - 8.5, width: words, height: 18)) }
        }
    }
}

/// Outline around a Dock or slider that is selected in Studio.
final class NotchSelectionRing: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        shape.lineWidth = 2
        NotchPalette.current.rim.setStroke()
        shape.stroke()
    }
}

/// How much of the menu bar is free beside the camera. App menus and menu bar
/// icons always win over the wings.
final class MenuBarRoom {
    /// Self-tests turn this off so other apps' menus cannot change the result.
    static var isMeasuring = true
    static var assumed: (left: CGFloat, right: CGFloat) = (.greatestFiniteMagnitude, .greatestFiniteMagnitude)
    var onChange: (() -> Void)?
    /// Nothing is known until the first look, so both sides wait for it.
    private var measured: (left: CGFloat, right: CGFloat) = (0, 0)
    /// When macOS will not say where the menus end, only the smallest wing is safe on the left.
    private static let unknownMenus: CGFloat = 90
    private var request = 0
    private static let clearance: CGFloat = 4

    var free: (left: CGFloat, right: CGFloat) {
        Self.isMeasuring ? measured : Self.assumed
    }
    func fits(_ width: CGFloat) -> (left: Bool, right: Bool) { (free.left >= width, free.right >= width) }

    /// The screens are different now, so nothing measured on the old ones holds.
    func forget() {
        request += 1
        measured = (0, 0)
    }

    /// Accessibility counts down from the top of the main screen, AppKit up from its bottom.
    static func fromTop(_ frames: [NSRect]) -> [NSRect] {
        guard let main = frames.first else { return [] }
        return frames.map { NSRect(x: $0.minX, y: main.maxY - $0.maxY, width: $0.width, height: $0.height) }
    }

    func update(for geometry: NotchGeometry) {
        guard Self.isMeasuring else { return }
        request += 1
        let current = request
        let frames = NSScreen.screens.map(\.frame)
        let screens = Self.fromTop(frames)
        guard let index = frames.firstIndex(of: geometry.screenFrame) else { return forget() }
        let screen = screens[index]
        // Without separate Spaces, only the main screen has menus.
        let hasMenus = NSScreen.screensHaveSeparateSpaces || screens.first == screen
        let camera = (left: screen.midX - geometry.notchWidth / 2, right: screen.midX + geometry.notchWidth / 2)
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        // Asking other apps about their menus can be slow, so never wait for it here.
        Self.queue.async { [weak self] in
            var next = (left: CGFloat.greatestFiniteMagnitude, right: CGFloat.greatestFiniteMagnitude)
            if hasMenus {
                if let menus = app.flatMap(Self.menuFrames), !menus.isEmpty { next = Self.beside(camera, menus: menus, screen: screen, screens: screens) }
                else { next.left = Self.unknownMenus + Self.clearance }
            }
            // Without a way to see the icons, assume they are there.
            let icons = Self.iconFrames(apps: apps).map { Self.iconsWidth($0, screens: screens) }
            next.right = min(next.right, icons.map { screen.maxX - $0 - camera.right } ?? 0)
            next = (next.left - Self.clearance, max(0, next.right - Self.clearance))
            DispatchQueue.main.async {
                guard let self, self.request == current else { return }
                guard next != self.measured else { return }
                self.measured = next
                self.onChange?()
            }
        }
    }

    private static let queue = DispatchQueue(label: "nz.caylum.brim.menubar", qos: .utility)

    /// How far the icons reach in from the right edge. Every screen shows the same ones,
    /// but macOS only reports where they are on the screen in use.
    static func iconsWidth(_ icons: [CGRect], screens: [NSRect]) -> CGFloat {
        icons.compactMap { icon -> CGFloat? in
            guard let screen = screens.first(where: { $0.contains(CGPoint(x: icon.midX, y: icon.midY)) }), icon.midX > screen.midX else { return nil }
            return screen.maxX - icon.minX
        }.max() ?? 0
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func children(of bar: String, pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let bar = attribute(bar, of: app), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        return attribute(kAXChildrenAttribute, of: bar as! AXUIElement) as? [AXUIElement]
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, of: element), let size = attribute(kAXSizeAttribute, of: element),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }

    /// The room the front app's menus leave on each side of the camera. Long menu bars carry on
    /// past it. Every screen shows the same menus, but macOS only reports them on one of them.
    static func beside(_ camera: (left: CGFloat, right: CGFloat), menus: [CGRect], screen: NSRect, screens: [NSRect]) -> (left: CGFloat, right: CGFloat) {
        var free = (left: CGFloat.greatestFiniteMagnitude, right: CGFloat.greatestFiniteMagnitude)
        for menu in menus where menu.width > 0 {
            guard let home = screens.first(where: { $0.contains(CGPoint(x: menu.midX, y: menu.midY)) }) else { continue }
            let start = menu.minX - home.minX + screen.minX, end = start + menu.width
            if end <= camera.left + 1 { free.left = min(free.left, camera.left - end) }
            else if home == screen, start >= camera.right - 1 { free.right = min(free.right, start - camera.right) }
            else {
                // Seen on a screen with no camera in the way. Here it goes on the other side.
                free.right = 0
            }
        }
        return free
    }

    /// Where the front app's menus are. Needs Accessibility access, and is nil without it.
    private static func menuFrames(of pid: pid_t) -> [CGRect]? {
        guard AXIsProcessTrusted() else { return nil }
        return children(of: kAXMenuBarAttribute, pid: pid)?.compactMap(frame)
    }

    /// Which apps have icons. Only asked again when apps open or close, or after a while.
    private static var owners: (apps: Set<pid_t>, icons: [pid_t], at: CFAbsoluteTime) = ([], [], 0)

    /// Where every menu bar icon is, or nil when macOS will not say. Newer systems draw them
    /// all in one window, so only Accessibility can tell them apart there.
    private static func iconFrames(apps: Set<pid_t>) -> [CGRect]? {
        var frames: [CGRect] = []
        var seesAll = false
        if let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            let status = Int(CGWindowLevelForKey(.statusWindow))
            for info in windows {
                guard info[kCGWindowLayer as String] as? Int == status,
                      let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                      bounds.height < 50, bounds.width < 400 else { continue }
                frames.append(bounds)
                // The clock is always there, so when it has a window every icon does.
                if let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                   NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.controlcenter" { seesAll = true }
            }
        }
        guard AXIsProcessTrusted() else { return seesAll ? frames : nil }
        let now = CFAbsoluteTimeGetCurrent()
        let isStale = owners.apps != apps || now - owners.at > 15
        var icons: [pid_t] = []
        for pid in isStale ? Array(apps) : owners.icons {
            guard let items = children(of: "AXExtrasMenuBar", pid: pid), !items.isEmpty else { continue }
            icons.append(pid)
            frames += items.compactMap(frame).filter { $0.width > 0 && $0.width < 400 && $0.height < 60 }
        }
        if isStale { owners = (apps, icons, now) }
        return frames.isEmpty ? nil : frames
    }
}
/// A widget whose music the notch can control.
@objc protocol NotchTransport {
    func previousTrack()
    func playPause()
    func nextTrack()
}

/// One live thing, dropped down on its own.
final class NotchPeekView: NSView {
    private(set) var readout: NotchReadout?
    private weak var item: CustomButtonTouchBarItem?
    private var buttons: [FirstMouseButton] = []
    var onOpen: (() -> Void)?

    static func width(for readout: NotchReadout) -> CGFloat {
        if case let .media(title, _, _, _, _) = readout.kind {
            return 50 + 11 + min(150, max(100, NotchTile.width(title, NotchTile.titleFont))) + 14
        }
        return 50 + 11 + min(170, max(76, NotchTile.width(readout.detail ?? "", NotchTile.nameFont))) + 14
    }

    func show(_ readout: NotchReadout, item: CustomButtonTouchBarItem) {
        self.readout = readout
        if self.item !== item || buttons.isEmpty != !isMedia(readout) {
            self.item = item
            buttons.forEach { $0.removeFromSuperview() }
            buttons = []
            if isMedia(readout), let music = item as? NotchTransport {
                buttons = [
                    makeButton("Previous", #selector(NotchTransport.previousTrack), music),
                    makeButton("Play or Pause", #selector(NotchTransport.playPause), music),
                    makeButton("Next", #selector(NotchTransport.nextTrack), music),
                ]
            }
        }
        if buttons.count == 3, case let .media(_, _, _, _, isPlaying) = readout.kind {
            for (button, symbol) in zip(buttons, ["backward.end.fill", isPlaying ? "pause.fill" : "play.fill", "forward.end.fill"]) {
                let configuration = NSImage.SymbolConfiguration(pointSize: symbol.hasPrefix("p") ? 17 : 14, weight: .semibold)
                button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: button.accessibilityLabel())?.withSymbolConfiguration(configuration)
            }
            buttons[1].setAccessibilityLabel(isPlaying ? "Pause" : "Play")
        }
        needsLayout = true
        needsDisplay = true
    }

    private func isMedia(_ readout: NotchReadout) -> Bool { if case .media = readout.kind { return true }; return false }

    private func makeButton(_ label: String, _ action: Selector, _ target: AnyObject) -> FirstMouseButton {
        let button = FirstMouseButton()
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.contentTintColor = .white
        button.wantsLayer = true
        button.layer?.cornerRadius = 8
        button.hoverBackgroundColor = NSColor(white: 1, alpha: 0.14)
        button.restingBackgroundColor = .clear
        button.pressedBackgroundColor = NSColor(white: 1, alpha: 0.24)
        button.setAccessibilityLabel(label)
        button.target = target
        button.action = action
        addSubview(button)
        return button
    }

    override func layout() {
        super.layout()
        let x: CGFloat = 57
        let room = bounds.width - x - 6
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: x + (room / 3) * CGFloat(index) + (room / 3 - 34) / 2, y: 3, width: 34, height: 28)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let readout else { return }
        NotchTile.flipped(in: bounds) {
            let ink = NotchTile.Ink(tint: NotchPieceColors.color(readout.tint), text: NotchPieceColors.text,
                                    secondary: NotchPieceColors.secondaryText, track: NotchPieceColors.track)
            let box = NSRect(x: 4, y: bounds.midY - 25, width: 50, height: 50)
            var title = readout.name
            var top: CGFloat = 12
            switch readout.kind {
            case let .media(song, _, artwork, _, _):
                NotchTile.drawArtwork(artwork, in: box, radius: 12, ink: ink)
                title = song
                top = 7
            case let .gauge(value, progress):
                NotchTile.drawDial(symbol: readout.symbol, value: value, progress: progress, ink: ink, in: box)
            default:
                NotchTile.logo(readout.symbol, in: box.insetBy(dx: 12, dy: 12), color: ink.tint)
            }
            let room = bounds.width - 65 - 8
            NotchTile.text(title, NotchTile.titleFont, ink.text, in: NSRect(x: 65, y: top, width: room, height: 18))
            var detail = readout.detail
            if case let .media(_, artist, _, _, _) = readout.kind { detail = artist }
            if buttons.isEmpty, let detail {
                NotchTile.text(detail, NotchTile.nameFont, ink.secondary, in: NSRect(x: 65, y: top + 20, width: room, height: 15))
            }
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen?() }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        readout.map { [$0.name, $0.spokenValue ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") }
    }
}

/// A widget's name and a little more, under the tile being pointed at.
private final class NotchTileLabel: NSView {
    private var name = ""
    private var detail = ""
    private static let font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    private static let detailFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    func show(name: String, detail: String) -> NSSize {
        self.name = name
        self.detail = String(detail.split(separator: "\n").first ?? "")
        needsDisplay = true
        let gap: CGFloat = name.isEmpty || self.detail.isEmpty ? 0 : 7
        let words = (name.isEmpty ? 0 : NotchTile.width(name, Self.font)) + gap + (self.detail.isEmpty ? 0 : min(300, NotchTile.width(self.detail, Self.detailFont) + 1))
        return NSSize(width: words + 20, height: 25)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor(srgbRed: 0.03, green: 0.05, blue: 0.06, alpha: 0.96).setFill()
        shape.fill()
        NSColor(white: 1, alpha: 0.22).setStroke()
        shape.stroke()
        NotchTile.flipped(in: bounds) {
            var x: CGFloat = 10
            if !name.isEmpty {
                let width = NotchTile.width(name, Self.font) + 1
                NotchTile.text(name, Self.font, .white, in: NSRect(x: x, y: 5, width: width, height: 16))
                x += width + 6
            }
            NotchTile.text(detail, Self.detailFont, NSColor(white: 1, alpha: 0.75), in: NSRect(x: x, y: 5, width: bounds.width - x - 8, height: 16))
        }
    }
}

/// The notch in pieces: lays out the three zones, the file tray, the single live
/// piece, and the strip beside the camera, inside the notch window.
final class NotchPiecesView: NSView {
    enum Mode: Equatable { case closed, peek(NotchWingsView.Side), open, tray }

    struct Metrics {
        var cameraWidth: CGFloat = 0
        var menuHeight: CGFloat = 0
        var hasCamera = false
        var limit: CGFloat = StudioLayout.width
    }
    /// Whether the menu bar leaves space for each wing.
    private var room = (left: true, right: true)
    /// Returns true when that changed.
    func setRoom(left: Bool, right: Bool) -> Bool {
        guard room != (left, right) else { return false }
        room = (left, right)
        return true
    }

    let wings = NotchWingsView()
    let left = NotchPieceView()
    let middle = NotchPieceView()
    let right = NotchPieceView()
    let trayShelf = NotchFileShelfView(frame: .zero, store: .shared)
    private let trayAirDrop = NotchAirDropView(frame: .zero)
    private let trayPiece = NotchPieceView()
    private let airDropPiece = NotchPieceView()
    private let peekPiece = NotchPieceView()
    let peek = NotchPeekView()
    private let label = NotchTileLabel()
    private var labelTimer: Timer?
    private let leftSlot = NSView()
    private let rightSlot = NSView()

    private(set) var mode = Mode.closed
    var metrics = Metrics()
    /// Studio shows empty zones as places to drop a widget: left, middle and right.
    var emptyPieces: Set<Int> = []
    private var generation = 0
    var onPointerMoved: (() -> Void)?

    private var leftItems: [NSTouchBarItem] = []
    private var rightItems: [NSTouchBarItem] = []
    private weak var leftContainer: NSView?
    private weak var rightContainer: NSView?
    private weak var row: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        trayShelf.presentation = .tray
        trayAirDrop.presentation = .tray
        trayPiece.setContent(trayShelf)
        airDropPiece.setContent(trayAirDrop)
        peekPiece.setContent(peek)
        for piece in [left, middle, right, trayPiece, airDropPiece, peekPiece] {
            piece.isHidden = true
            addSubview(piece)
        }
        addSubview(wings)
        wings.addSubview(leftSlot)
        wings.addSubview(rightSlot)
        label.isHidden = true
        label.wantsLayer = true
        addSubview(label)
        left.setAccessibilityLabel("Left piece")
        middle.setAccessibilityLabel("Middle piece")
        right.setAccessibilityLabel("Right piece")
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    private var movement: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let movement { removeTrackingArea(movement) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        movement = area
    }
    override func mouseMoved(with event: NSEvent) { onPointerMoved?() }
    override func mouseExited(with event: NSEvent) { onPointerMoved?() }

    func refreshColors() {
        let colors = NotchPieceColors.current
        left.setColors(colors.left, rim: colors.leftRim)
        middle.setColors(colors.middle, rim: colors.middleRim)
        right.setColors(colors.right, rim: colors.rightRim)
        trayPiece.setColors(colors.middle, rim: colors.middleRim)
        airDropPiece.setColors(colors.left, rim: colors.leftRim)
        func redraw(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(redraw)
        }
        redraw(self)
    }

    // MARK: Content

    func mount(left: [NSTouchBarItem], in leftContainer: NSView, right: [NSTouchBarItem], in rightContainer: NSView, row: NSView?) {
        leftItems = left
        rightItems = right
        self.leftContainer = leftContainer
        self.rightContainer = rightContainer
        self.row = row
        leftContainer.isHidden = false
        rightContainer.isHidden = false
        self.left.setContent(leftContainer)
        self.right.setContent(rightContainer)
        middle.setContent(row)
        for item in left + right { prepare(item.view) }
        (row as? StudioPositionedView)?.subviews.forEach(prepare)
        // Widgets from the previous layout.
        for (slot, items) in [(leftSlot, left), (rightSlot, right)] {
            slot.subviews.filter { view in !items.contains { $0.view === view } }.forEach { $0.removeFromSuperview() }
        }
    }

    /// Hands every widget back, for the looks that lay them out themselves.
    func unmount() {
        for (items, container) in [(leftItems, leftContainer), (rightItems, rightContainer)] {
            for item in items {
                (item as? CustomButtonTouchBarItem)?.isBesideCamera = false
                if let view = item.view, let container { container.addSubview(view) }
            }
        }
        for view in (leftItems + rightItems).compactMap(\.view) + (row?.subviews ?? []) {
            (view as? NotchFileShelfView)?.presentation = .bar
            (view as? NotchAirDropView)?.presentation = .bar
            (((view as? CustomHeightButton)?.cell as? CustomButtonCell)?.parentItem as? MusicBarItem)?.tileModeDidChange()
        }
        for piece in [left, middle, right] { piece.setContent(nil) }
        leftItems = []
        rightItems = []
        tiles = [[], [], []]
        lastSizes = []
        plan = Plan()
        shown = Shown()
        slide = nil
        ticker.stop()
        row = nil
    }

    private func prepare(_ view: NSView?) {
        guard let view else { return }
        NSLayoutConstraint.deactivate(view.constraints.filter { $0.firstAttribute == .width && $0.secondItem == nil && !(view is NSStackView) })
        if let shelf = view as? NotchFileShelfView {
            shelf.presentation = .tile
            shelf.onOpenTray = { [weak self] in (self?.window as? StudioSimulator)?.openShelfTray() }
        }
        (view as? NotchAirDropView)?.presentation = .tile
        (((view as? CustomHeightButton)?.cell as? CustomButtonCell)?.parentItem as? MusicBarItem)?.tileModeDidChange()
    }

    /// The setup's name and the clock read best on the strip beside the camera,
    /// where they cover nothing.
    private func slotItem(_ side: NotchWingsView.Side) -> CustomButtonTouchBarItem? {
        guard metrics.hasCamera, side == .left ? room.left : room.right else { return nil }
        return side == .left ? leftItems.first { $0 is NotchProfileBarItem } as? CustomButtonTouchBarItem
            : rightItems.first { $0 is TimeTouchBarItem } as? CustomButtonTouchBarItem
    }

    func hasSlot(_ side: NotchWingsView.Side) -> Bool { slotItem(side) != nil }

    private func place(_ items: [NSTouchBarItem], in container: NSView, slot: NSView, side: NotchWingsView.Side) -> [NSView] {
        let slotted = slotItem(side)
        for item in items {
            guard let view = item.view else { continue }
            (item as? CustomButtonTouchBarItem)?.isBesideCamera = item === slotted
            let home = item === slotted ? slot : container
            if view.superview !== home {
                view.removeFromSuperview()
                view.translatesAutoresizingMaskIntoConstraints = true
                view.autoresizingMask = []
                home.addSubview(view)
            }
        }
        return items.filter { $0 !== slotted }.compactMap(\.view)
    }

    /// Every tile in a zone, in the order the user sees it.
    private(set) var tiles: [[NSView]] = [[], [], []]

    static func size(of view: NSView, natural: CGFloat? = nil, look: NotchLook) -> NotchTile.Size {
        if let button = view as? CustomHeightButton, let item = (button.cell as? CustomButtonCell)?.parentItem, item.drawsAsTile {
            return NotchTile.size(of: item.notchReadout, look: look)
        }
        if let shelf = view as? NotchFileShelfView { return NotchTile.size(of: shelf.notchReadout, look: look) }
        if let airDrop = view as? NotchAirDropView { return NotchTile.size(of: airDrop.notchReadout, look: look) }
        if let stack = view as? NSStackView, !stack.arrangedSubviews.isEmpty, stack.arrangedSubviews.allSatisfy({ $0 is CustomHeightButton }) {
            let width = CGFloat(stack.arrangedSubviews.count) * 34
            return NotchTile.Size(ideal: width, minimum: width)
        }
        // A Dock, slider or dial keeps its own controls and sits in the middle of its place.
        var width = natural ?? view.fittingSize.width
        if !width.isFinite || width <= 1 { width = max(view.intrinsicContentSize.width, view.frame.width, 40) }
        return NotchTile.Size(ideal: min(ceil(width), 520), minimum: min(ceil(width), 150))
    }

    static func fillsTile(_ view: NSView) -> Bool {
        if let button = view as? CustomHeightButton { return (button.cell as? CustomButtonCell)?.parentItem?.drawsAsTile ?? false }
        return view is NotchFileShelfView || view is NotchAirDropView
    }

    private static func frame(_ frame: NSRect, for view: NSView) -> NSRect {
        fillsTile(view) ? frame : NSRect(x: frame.minX, y: frame.midY - 15, width: frame.width, height: 30)
    }

    private var lastSizes: [[NotchTile.Size]] = []

    // MARK: Editing from Studio

    /// Room held open for a widget that is on its way in.
    struct Gap: Equatable {
        var zone: Int
        /// Counts the tiles in the zone, without the one being carried.
        var index: Int
        var size: NotchTile.Size
    }
    var gap: Gap?
    /// The tile being carried. It keeps no room of its own.
    var liftedID: String?
    /// The tile a ghost is about to land on. It has its room, but is not drawn yet.
    var arrivingID: String?
    /// Which widget in Studio a tile is.
    var identify: ((NSView) -> String?)?
    /// Tiles slide to a new arrangement instead of jumping.
    var slides = false
    /// The layout is being swapped out underneath, so wait for all of it.
    var isRebuilding = false
    var onSettled: (() -> Void)?

    /// Where everything goes. Tile frames are inside their piece's contents.
    private struct Plan: Equatable {
        var pieces = [NSRect](repeating: .zero, count: 3)
        var contents = [CGFloat](repeating: 0, count: 3)
        var tiles: [[NSRect]] = [[], [], []]
        var ids: [[String]] = [[], [], []]
        var gap: NSRect?
    }
    private struct Shown {
        var pieces = [NSRect](repeating: .zero, count: 3)
        var contents = [CGFloat](repeating: 0, count: 3)
        var tiles: [String: (zone: Int, frame: NSRect)] = [:]
    }
    private var plan = Plan()
    private var shown = Shown()
    private var slide: (from: Shown, time: CFTimeInterval)?
    private lazy var ticker = NotchTicker { [weak self] time in self?.continueSlide(time) }

    private func id(of view: NSView) -> String { identify?(view) ?? "\(ObjectIdentifier(view).hashValue)" }

    private func measure() -> [[NotchTile.Size]] {
        let look = NotchLook.current
        guard let leftContainer, let rightContainer else { return [[], [], []] }
        let leftViews = place(leftItems, in: leftContainer, slot: leftSlot, side: .left)
        let rightViews = place(rightItems, in: rightContainer, slot: rightSlot, side: .right)
        var rowViews: [NSView] = []
        var rowSizes: [NotchTile.Size] = []
        if let positioned = row as? StudioPositionedView {
            for index in positioned.visualOrder {
                let view = positioned.subviews[index]
                rowViews.append(view)
                rowSizes.append(Self.size(of: view, natural: positioned.naturalWidth(at: index), look: look))
            }
        } else if let row {
            rowViews = [row]
            rowSizes = [NotchTile.Size(ideal: 460, minimum: 300)]
        }
        tiles = [leftViews, rowViews, rightViews]
        var sizes = [leftViews.map { Self.size(of: $0, look: look) }, rowSizes, rightViews.map { Self.size(of: $0, look: look) }]
        if let liftedID {
            for zone in tiles.indices {
                guard let index = tiles[zone].firstIndex(where: { id(of: $0) == liftedID }) else { continue }
                tiles[zone].remove(at: index)
                sizes[zone].remove(at: index)
            }
        }
        return sizes
    }

    /// Repositions tiles only when a readout needs a different width.
    func relayoutIfNeeded() {
        guard mode == .open else { return }
        if measure() != lastSizes { layoutPieces() }
    }

    private func makePlan(_ sizes: [[NotchTile.Size]]) -> Plan {
        var sizes = sizes
        let ids = tiles.map { $0.map(id) }
        if let gap { sizes[gap.zone].insert(gap.size, at: min(gap.index, sizes[gap.zone].count)) }
        var next = Plan()
        next.ids = ids
        let limit = min(metrics.limit, bounds.width - NotchPieceLayout.sideMargin * 2)
        let fit = NotchPieceLayout.fit(sizes, available: limit, emptyWidth: emptyPieces.isEmpty ? 0 : 54)
        // Only the zones that can take a widget are worth showing empty.
        let widths = fit.widths.indices.map { sizes[$0].isEmpty && !emptyPieces.contains($0) ? 0 : fit.widths[$0] }
        let count = widths.filter { $0 > 0 }.count
        let total = widths.reduce(0) { $0 + ($1 > 0 ? $1 + NotchPieceLayout.padding * 2 : 0) } + CGFloat(max(0, count - 1)) * NotchPieceLayout.pieceGap
        var x = floor((bounds.width - total) / 2)
        let y = piecesTop - NotchPieceLayout.height
        for zone in 0..<3 {
            guard widths[zone] > 0 else {
                next.pieces[zone] = NSRect(x: bounds.midX, y: y, width: 0, height: NotchPieceLayout.height)
                continue
            }
            var frames = NotchPieceLayout.frames(sizes[zone], shrink: fit.shrink)
            let inner = NotchPieceLayout.width(sizes[zone], shrink: fit.shrink)
            // A lone short piece keeps its tiles in the middle of the room it has.
            let shift = max(0, floor((widths[zone] - inner) / 2))
            frames = frames.map { $0.offsetBy(dx: shift, dy: 0) }
            if let gap, gap.zone == zone { next.gap = frames.remove(at: min(gap.index, frames.count - 1)) }
            next.tiles[zone] = zip(frames, tiles[zone]).map { Self.frame($0, for: $1) }
            next.pieces[zone] = NSRect(x: x, y: y, width: widths[zone] + NotchPieceLayout.padding * 2, height: NotchPieceLayout.height)
            next.contents[zone] = inner
            x += widths[zone] + NotchPieceLayout.padding * 2 + NotchPieceLayout.pieceGap
        }
        return next
    }

    func layoutPieces() {
        guard !isRebuilding else { return }
        layoutWings()
        let sizes = measure()
        lastSizes = sizes
        let next = makePlan(sizes)
        let reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let moves = slides && mode == .open && window?.isVisible == true && !shown.tiles.isEmpty
        if next != plan {
            slide = moves && !reduces ? (shown, 0) : nil
            // A tile nobody has seen yet springs up where it belongs.
            if moves {
                for zone in 0..<3 {
                    for (id, view) in zip(next.ids[zone], tiles[zone]) where shown.tiles[id] == nil && id != arrivingID { pop(view, from: 0.6, fades: true) }
                }
            }
        }
        plan = next
        for (zone, piece) in [left, middle, right].enumerated() { piece.scrollRoom = max(0, next.contents[zone] - innerWidth(zone)) }
        place(slide.map { NotchSpring.progress($0.time) } ?? 1)
        if slide != nil { ticker.start(for: self) }
        layoutTray()
        layoutSlots()
        if mode == .open {
            for (zone, piece) in [left, middle, right].enumerated() {
                let hides = plan.pieces[zone].width <= 0
                if moves, !hides, piece.isHidden {
                    piece.isHidden = false
                    animate(piece, showing: true, delay: 0, animated: true)
                } else { piece.isHidden = hides }
            }
        }
    }

    private func continueSlide(_ time: CFTimeInterval) {
        guard let current = slide else { return ticker.stop() }
        let elapsed = current.time + time
        slide = elapsed < NotchSpring.duration ? (current.from, elapsed) : nil
        place(slide.map { NotchSpring.progress($0.time) } ?? 1)
        if slide == nil {
            ticker.stop()
            onSettled?()
        }
    }

    /// Puts every piece and tile this far along the way to the plan.
    private func place(_ amount: CGFloat) {
        var next = Shown()
        for (zone, piece) in [left, middle, right].enumerated() {
            var frame = plan.pieces[zone]
            var width = plan.contents[zone]
            if amount != 1, let from = slide?.from, from.pieces[zone].width > 0, frame.width > 0 {
                frame = NotchSpring.mix(from.pieces[zone], frame, amount)
                width = NotchSpring.mix(from.contents[zone], width, amount)
            }
            next.pieces[zone] = frame
            next.contents[zone] = width
            piece.showsDropHint = tiles[zone].isEmpty && gap?.zone != zone && emptyPieces.contains(zone)
            guard frame.width > 0 else {
                piece.frame = frame
                continue
            }
            piece.layoutPiece(frame: frame, contentWidth: width)
            var frames = plan.tiles[zone]
            for (index, id) in plan.ids[zone].enumerated() {
                if amount != 1, let from = slide?.from.tiles[id], from.zone == zone { frames[index] = NotchSpring.mix(from.frame, frames[index], amount) }
                next.tiles[id] = (zone, frames[index])
            }
            if zone == 1, let positioned = row as? StudioPositionedView {
                var ordered = positioned.subviews.map(\.frame)
                for (view, frame) in zip(tiles[1], frames) {
                    if let original = positioned.subviews.firstIndex(where: { $0 === view }) { ordered[original] = frame }
                }
                positioned.tileFrames = ordered
                positioned.layoutSubtreeIfNeeded()
            } else if zone == 1 {
                if let first = frames.first { row?.frame = first }
            } else {
                for (view, frame) in zip(tiles[zone], frames) where view.frame != frame { view.frame = frame }
            }
        }
        shown = next
        showOnlyWhatIsHere()
    }

    private func showOnlyWhatIsHere() {
        let absent = [liftedID, arrivingID].compactMap { $0 }
        for view in (leftItems + rightItems).compactMap(\.view) + ((row as? StudioPositionedView)?.subviews ?? []) {
            let alpha: CGFloat = !absent.isEmpty && absent.contains(id(of: view)) ? 0 : 1
            if view.alphaValue != alpha { view.alphaValue = alpha }
        }
    }

    /// The ghost has landed: draw the real tile, with a small settle.
    func arrive() {
        guard let id = arrivingID else { return }
        arrivingID = nil
        showOnlyWhatIsHere()
        if let view = (tiles.joined().first { self.id(of: $0) == id }) { pop(view, from: 1.07, fades: false) }
    }

    private func pop(_ view: NSView, from start: CGFloat, fades: Bool) {
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        if fades {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = 0.16
            layer.add(fade, forKey: "popFade")
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let pivot = CGPoint(x: (0.5 - layer.anchorPoint.x) * view.bounds.width, y: (0.5 - layer.anchorPoint.y) * view.bounds.height)
        var transform = CATransform3DMakeTranslation(pivot.x, pivot.y, 0)
        transform = CATransform3DScale(transform, start, start, 1)
        transform = CATransform3DTranslate(transform, -pivot.x, -pivot.y, 0)
        let spring = CASpringAnimation(keyPath: "transform")
        spring.stiffness = 420
        spring.damping = 24
        spring.mass = 0.8
        spring.duration = spring.settlingDuration
        spring.fromValue = NSValue(caTransform3D: transform)
        layer.add(spring, forKey: "pop")
    }

    /// Where a tile, or the gap, is heading, in this view.
    private func planned(_ frame: NSRect, in zone: Int) -> NSRect {
        let piece = [left, middle, right][zone]
        return frame.offsetBy(dx: plan.pieces[zone].minX + NotchPieceLayout.padding - piece.offset, dy: plan.pieces[zone].minY + NotchPieceLayout.padding)
    }
    private func innerWidth(_ zone: Int) -> CGFloat { max(0, plan.pieces[zone].width - NotchPieceLayout.padding * 2) }

    /// Scrolls a crowded piece to where a new widget is going, so it lands in sight.
    func revealGap() {
        guard let gap, let frame = plan.gap else { return }
        [left, middle, right][gap.zone].reveal(frame, in: innerWidth(gap.zone))
    }
    func revealTile(_ id: String) {
        for zone in 0..<3 {
            if let index = plan.ids[zone].firstIndex(of: id) { [left, middle, right][zone].reveal(plan.tiles[zone][index], in: innerWidth(zone)) }
        }
    }

    var gapFrame: NSRect? { plan.gap.flatMap { frame in gap.map { planned(frame, in: $0.zone) } } }

    func plannedFrame(of target: String) -> NSRect? {
        for zone in 0..<3 {
            if let index = plan.ids[zone].firstIndex(of: target) { return planned(plan.tiles[zone][index], in: zone) }
        }
        return [NotchWingsView.Side.left, .right].first { slotItem($0).flatMap(\.view).map(id) == target }.flatMap(slotFrame)
    }

    /// The place beside the camera, when it is free and there is room for it.
    func slotFrame(_ side: NotchWingsView.Side) -> NSRect? {
        guard metrics.hasCamera, side == .left ? room.left : room.right else { return nil }
        let area = convert(wings.rect(side), from: wings)
        guard area.width > 40 else { return nil }
        if slotItem(side) != nil { return convert((side == .left ? leftSlot : rightSlot).frame, from: wings) }
        return area.insetBy(dx: 30, dy: 3)
    }

    func welcome(_ zone: Int?) {
        for (index, piece) in [left, middle, right].enumerated() { piece.isWelcoming = index == zone }
    }

    /// The row's own index of a tile, or the end when `before` is not there.
    func index(before id: String?, in zone: Int) -> Int {
        let ids = tiles[zone].map(self.id).filter { $0 != liftedID }
        return id.flatMap(ids.firstIndex) ?? ids.count
    }

    private var targetRing: NotchSelectionRing?
    /// Outlines a group while a widget is held over it.
    func outline(_ id: String?) {
        guard let id, let frame = plannedFrame(of: id) else {
            targetRing?.removeFromSuperview()
            targetRing = nil
            return
        }
        let ring = targetRing ?? NotchSelectionRing(frame: .zero)
        if ring.superview == nil { addSubview(ring) }
        ring.frame = frame.insetBy(dx: -2, dy: -2)
        targetRing = ring
    }

    /// Which tile comes after this one, and where that is.
    func place(of target: String) -> (zone: Int, before: String?)? {
        for zone in 0..<3 {
            if let index = plan.ids[zone].firstIndex(of: target) { return (zone, plan.ids[zone].dropFirst(index + 1).first) }
        }
        return nil
    }

    /// The group under the pointer, away from its edges so there is still a way past it.
    func group(at point: NSPoint, among groups: Set<String>) -> String? {
        groups.first { id in
            guard var frame = plannedFrame(of: id), let zone = plan.ids.firstIndex(where: { $0.contains(id) }) else { return false }
            // Only the part that has not scrolled out of sight.
            frame = frame.intersection(plan.pieces[zone].insetBy(dx: NotchPieceLayout.padding, dy: 0))
            return !frame.isEmpty && frame.insetBy(dx: min(12, frame.width * 0.2), dy: 0).contains(point)
        }
    }

    func scrollAlong(_ point: NSPoint) -> Bool {
        for piece in [left, middle, right] where piece.isScrollable && piece.frame.insetBy(dx: 0, dy: -20).contains(point) {
            if point.x < piece.frame.minX + 34 { return piece.nudge(by: -5) }
            if point.x > piece.frame.maxX - 34 { return piece.nudge(by: 5) }
        }
        return false
    }

    /// How much wider the widgets are than the room for them, for Studio's advice.
    var excess: CGFloat {
        [left, middle, right].enumerated().reduce(0) { $1.element.isScrollable ? $0 + plan.contents[$1.offset] - plan.pieces[$1.offset].width + NotchPieceLayout.padding * 2 : $0 }
    }

    private var piecesTop: CGFloat { bounds.height - metrics.menuHeight - NotchPieceLayout.topGap }

    private func layoutWings() {
        wings.frame = NSRect(x: 0, y: bounds.height - metrics.menuHeight, width: bounds.width, height: metrics.menuHeight)
        wings.cameraWidth = metrics.hasCamera ? metrics.cameraWidth : 0
    }

    private func layoutSlots() {
        for (side, slot) in [(NotchWingsView.Side.left, leftSlot), (.right, rightSlot)] {
            let area = wings.rect(side)
            let showsSlot = (mode == .open || mode == .tray) && slotItem(side) != nil && area.width > 40
            slot.isHidden = !showsSlot
            guard showsSlot, let item = slotItem(side) else { continue }
            let width = min(area.width - 48, NotchTile.size(of: item.notchReadout, look: .dials).ideal + 6)
            slot.frame = NSRect(x: side == .left ? area.minX + 16 : area.maxX - 16 - width, y: 3, width: width, height: area.height - 6)
            item.view.frame = slot.bounds
        }
    }

    func layoutTray() {
        let shelf = NotchFileShelfView.trayWidth(count: trayShelf.items.count) + NotchPieceLayout.padding * 2
        let total = shelf + NotchPieceLayout.pieceGap + 92
        let x = floor((bounds.width - total) / 2)
        let y = piecesTop - NotchPieceLayout.trayHeight
        trayPiece.layoutPiece(frame: NSRect(x: x, y: y, width: shelf, height: NotchPieceLayout.trayHeight), contentWidth: 0)
        airDropPiece.layoutPiece(frame: NSRect(x: x + shelf + NotchPieceLayout.pieceGap, y: y, width: 92, height: NotchPieceLayout.trayHeight), contentWidth: 0)
        trayShelf.needsLayout = true
    }

    /// The strip's contents fade in once the strip has slid out from the camera.
    func setReach(_ reach: (left: CGFloat, right: CGFloat), animated: Bool) {
        let grew = reach.left > wings.reach.left || reach.right > wings.reach.right
        wings.reach = reach
        layoutSlots()
        guard animated, grew else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.24
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.8, 1)
        wings.layer?.add(fade, forKey: "wingsIn")
    }

    func updatePeek(_ readout: NotchReadout, item: CustomButtonTouchBarItem, side: NotchWingsView.Side) {
        peek.show(readout, item: item)
        if mode == .peek(side) { layoutPeek(side) }
    }

    private func layoutPeek(_ side: NotchWingsView.Side) {
        guard let readout = peek.readout else { return }
        let width = NotchPeekView.width(for: readout) + NotchPieceLayout.padding * 2
        let area = wings.rect(side)
        // What both sides show together drops down between them.
        let x = wings.isShared ? floor(bounds.midX - width / 2) : side == .left ? area.minX + 6 : area.maxX - 6 - width
        peekPiece.setColors(side == .left ? NotchPieceColors.current.left : NotchPieceColors.current.right,
                            rim: side == .left ? NotchPieceColors.current.leftRim : NotchPieceColors.current.rightRim)
        peekPiece.layoutPiece(frame: NSRect(x: x, y: piecesTop - NotchPieceLayout.height, width: width, height: NotchPieceLayout.height), contentWidth: 0)
    }

    // MARK: Showing and hiding

    private var pieces: [NotchPieceView] { [left, middle, right, trayPiece, airDropPiece, peekPiece] }

    private func shown(in mode: Mode) -> [NotchPieceView] {
        switch mode {
        case .closed: return []
        case .peek: return [peekPiece]
        case .open: return [left, middle, right].filter { $0.frame.width > 0 }
        case .tray: return [trayPiece, airDropPiece]
        }
    }

    func setMode(_ next: Mode, animated: Bool) {
        let previous = mode
        mode = next
        // Tiles slide between two arrangements of an open notch, never from one long gone.
        if previous != .open { shown = Shown() }
        hideLabel()
        switch next {
        case .closed: break
        case let .peek(side): layoutPeek(side)
        case .open, .tray: layoutPieces()
        }
        layoutSlots()
        generation += 1
        let current = generation
        let target = shown(in: next)
        for (index, piece) in target.enumerated() {
            let wasShown = !piece.isHidden && shown(in: previous).contains(piece)
            piece.isHidden = false
            if wasShown && previous == next { continue }
            animate(piece, showing: true, delay: Double(abs(CGFloat(index) - CGFloat(target.count - 1) / 2)) * 0.028, animated: animated)
        }
        let leaving = pieces.filter { !$0.isHidden && !target.contains($0) }
        guard !leaving.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.generation == current else { return }
            for piece in leaving {
                piece.isHidden = true
                piece.layer?.removeAllAnimations()
                piece.layer?.transform = CATransform3DIdentity
                piece.layer?.opacity = 1
            }
        }
        for piece in leaving { animate(piece, showing: false, delay: 0, animated: animated) }
        CATransaction.commit()
        if !animated { leaving.forEach { $0.isHidden = true } }
    }

    /// Pieces drop out of the camera and are drawn back up into it.
    private func animate(_ piece: NotchPieceView, showing: Bool, delay: CFTimeInterval, animated: Bool) {
        guard let layer = piece.layer else { return }
        let reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let startOpacity = layer.presentation()?.opacity ?? (showing ? 0 : 1)
        let startTransform = layer.presentation()?.transform
        let isMoving = layer.animation(forKey: "pieceMove") != nil
        layer.removeAnimation(forKey: "pieceMove")
        layer.removeAnimation(forKey: "pieceFade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DIdentity
        layer.opacity = showing || !animated ? 1 : 0
        CATransaction.commit()
        guard animated else { return }

        let away = tucked(piece)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = showing ? (isMoving ? startOpacity : 0) : startOpacity
        fade.toValue = showing ? 1 : 0
        fade.duration = showing ? 0.14 : 0.17
        fade.beginTime = CACurrentMediaTime() + delay
        fade.fillMode = .both
        if !showing { fade.isRemovedOnCompletion = false }
        layer.add(fade, forKey: "pieceFade")
        guard !reduces else { return }

        let move: CABasicAnimation
        if showing {
            let spring = CASpringAnimation(keyPath: "transform")
            spring.stiffness = 360
            spring.damping = 27
            spring.mass = 0.85
            spring.duration = spring.settlingDuration
            spring.fromValue = NSValue(caTransform3D: isMoving ? (startTransform ?? away) : away)
            spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            move = spring
        } else {
            move = CABasicAnimation(keyPath: "transform")
            move.duration = 0.2
            move.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.7, 0.4)
            move.fromValue = NSValue(caTransform3D: startTransform ?? CATransform3DIdentity)
            move.toValue = NSValue(caTransform3D: away)
            move.isRemovedOnCompletion = false
        }
        move.beginTime = CACurrentMediaTime() + delay
        move.fillMode = .both
        layer.add(move, forKey: "pieceMove")
    }

    private func tucked(_ piece: NotchPieceView) -> CATransform3D {
        let anchor = piece.layer?.anchorPoint ?? .zero
        let pivot = CGPoint(x: (0.5 - anchor.x) * piece.bounds.width, y: (1 - anchor.y) * piece.bounds.height)
        let toCamera = (bounds.midX - piece.frame.midX) * 0.34
        var transform = CATransform3DMakeTranslation(pivot.x + toCamera, pivot.y + 30, 0)
        transform = CATransform3DScale(transform, 0.62, 0.5, 1)
        return CATransform3DTranslate(transform, -pivot.x, -pivot.y, 0)
    }

    // MARK: Pointer

    /// Where the pointer counts as being on the notch, in this view's coordinates.
    func contains(_ point: NSPoint, margin: CGFloat = 0, includesCamera: Bool = true) -> Bool {
        if isStrip(point, margin: margin, includesCamera: includesCamera) { return true }
        let frames = shown(in: mode).map(\.frame)
        guard let first = frames.first else { return false }
        // The slim gaps between pieces, and up to the menu bar, are part of the notch.
        var whole = frames.dropFirst().reduce(first) { $0.union($1) }
        whole.size.height += NotchPieceLayout.topGap
        return whole.insetBy(dx: -margin, dy: -margin).contains(point)
    }

    /// The camera and the wings beside it. Reaches above the screen, so a pointer
    /// pushed against the top edge still counts.
    func isStrip(_ point: NSPoint, margin: CGFloat = 0, includesCamera: Bool = true) -> Bool {
        var parts = [NotchWingsView.Side.left, .right].map { convert(wings.rect($0), from: wings) }.filter { $0.width > 0 }
        if includesCamera, metrics.hasCamera {
            parts.append(NSRect(x: bounds.midX - metrics.cameraWidth / 2, y: wings.frame.minY, width: metrics.cameraWidth, height: metrics.menuHeight))
        }
        return parts.contains { rect in
            var rect = rect.insetBy(dx: -margin, dy: 0)
            rect.size.height += 4
            return rect.contains(point)
        }
    }

    func reveal(_ view: NSView) { piece(containing: view)?.reveal(view) }

    func wingSide(at point: NSPoint) -> NotchWingsView.Side? {
        let local = wings.convert(point, from: self)
        return [NotchWingsView.Side.left, .right].first {
            var rect = wings.rect($0)
            rect.size.height += 4
            return rect.width > 0 && rect.contains(local)
        }
    }

    /// The part of the notch that covers the screen below the menu bar.
    var coveredFrames: [NSRect] { shown(in: mode).map(\.frame) }

    // MARK: Tile label

    func showLabel(for readout: NotchReadout, under view: NSView) {
        labelTimer?.invalidate()
        let detail = readout.detail ?? ""
        guard mode == .open, !(readout.name.isEmpty && detail.isEmpty) else { return hideLabel() }
        labelTimer = Timer.scheduledTimer(withTimeInterval: label.isHidden ? 0.4 : 0.05, repeats: false) { [weak self, weak view] _ in
            guard let self, let view, view.window === self.window, self.mode == .open else { return }
            let size = self.label.show(name: readout.name, detail: detail == readout.name ? "" : detail)
            let tile = self.convert(view.bounds, from: view)
            let x = min(max(8, tile.midX - size.width / 2), self.bounds.width - size.width - 8)
            self.label.frame = NSRect(x: round(x), y: self.piecesTop - NotchPieceLayout.height - 6 - size.height, width: size.width, height: size.height)
            self.label.isHidden = false
        }
    }

    func hideLabel() {
        labelTimer?.invalidate()
        labelTimer = nil
        label.isHidden = true
    }

    // MARK: Dropping widgets from Studio

    static let zoneNames = ["leftWing", "bar", "rightWing"]

    /// Which piece a carried tile is over, and which tile it would go in front of. The gap
    /// moves tiles aside, which is what keeps it from flickering between two places.
    /// Only another short tile goes between two that are stacked.
    func insertion(at point: NSPoint, splitsStacks: Bool = false) -> (zone: Int, index: Int, before: String?)? {
        func distance(_ frame: NSRect) -> CGFloat { max(0, frame.minX - point.x, point.x - frame.maxX) }
        guard let zone = (0..<3).filter({ plan.pieces[$0].width > 0 }).min(by: { distance(plan.pieces[$0]) < distance(plan.pieces[$1]) }),
              distance(plan.pieces[zone]) < 40 else { return nil }
        let frames = plan.tiles[zone].map { planned($0, in: zone) }
        var count = 0
        for frame in frames {
            let isShort = splitsStacks && frame.height < 44 && (frames + [gap?.zone == zone ? gapFrame : nil].compactMap { $0 }).contains { $0 != frame && abs($0.minX - frame.minX) < 1 }
            let isBefore = point.x > frame.maxX || (point.x >= frame.minX && (isShort ? point.y < frame.midY : point.x > frame.midX))
            if isBefore { count += 1 } else { break }
        }
        return (zone, count, count < plan.ids[zone].count ? plan.ids[zone][count] : nil)
    }

    func piece(containing view: NSView) -> NotchPieceView? { [left, middle, right].first { view.isDescendant(of: $0) } }
}
