import Cocoa
import QuartzCore

private var standsAloneKey: UInt8 = 0
private var keepsPlaceKey: UInt8 = 0
extension NSView {
    /// Studio's own mark: a whole place for now, so that the pairs around it stay as they were.
    var notchKeepsPlace: Bool {
        get { objc_getAssociatedObject(self, &keepsPlaceKey) as? Bool ?? false }
        set { objc_setAssociatedObject(self, &keepsPlaceKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
    /// A half-height widget that was given a whole place to itself.
    var notchStandsAlone: Bool {
        get { objc_getAssociatedObject(self, &standsAloneKey) as? Bool ?? false }
        set { objc_setAssociatedObject(self, &standsAloneKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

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
            style()
        }
    }
    private var colors: [CGColor] = []
    private var rim: CGColor?
    /// In Liquid Glass a piece only holds modules, and cannot be seen.
    var isGlass = false {
        didSet {
            guard isGlass != oldValue else { return }
            NotchGlass.remove(from: self)
            style()
        }
    }
    var radius = NotchPieceLayout.radius(attached: true) {
        didSet {
            guard radius != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shadowLayer.cornerRadius = radius
            fillLayer.cornerRadius = radius
            CATransaction.commit()
            style()
        }
    }

    var isScrollable: Bool { contentWidth > clip.bounds.width + 0.5 }

    /// In Liquid Glass, the modules of a section too full for its room, and where each is in its
    /// contents. It rests where one begins, and shows only those that are whole.
    private var modules: [(view: NSView?, frame: NSRect)] = []
    private var out: [NSView] = []
    /// How far it has been scrolled, before it settles on a module.
    private var travel: CGFloat = 0

    func setModules(_ modules: [(view: NSView?, frame: NSRect)]) {
        self.modules = modules
        if modules.isEmpty { show(all: []) }
    }
    func isOut(_ view: NSView) -> Bool { out.contains { $0 === view } }

    private var room: CGFloat { max(0, contentWidth - clip.bounds.width, scrollRoom) }

    /// Never past the first place from which the last module is whole.
    private var stops: [CGFloat] {
        let starts = modules.map(\.frame.minX).sorted()
        guard room > 0.5, !starts.isEmpty else { return [0] }
        let last = starts.first { $0 >= room - 0.5 } ?? room
        return [0] + starts.filter { $0 > 0.5 && $0 < last } + [last]
    }

    private func show(all but: [NSView]) {
        for view in out where !but.contains(where: { $0 === view }) { view.alphaValue = 1 }
        but.forEach { $0.alphaValue = 0 }
        out = but
    }

    private func showWholeModules() {
        let width = clip.bounds.width
        var hidden: [NSView] = [], isCut = false
        for (view, frame) in modules {
            guard let view, frame.minX - offset < -0.5 || frame.maxX - offset > width + 0.5 else { continue }
            // One wider than the whole section, such as a long Dock, can only be cut.
            if frame.width > width + 0.5, frame.maxX > offset, frame.minX < offset + width { isCut = true }
            else { hidden.append(view) }
        }
        show(all: hidden)
        clip.layer?.masksToBounds = isCut
        clip.layer?.mask = nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if let hit, out.contains(where: { hit.isDescendant(of: $0) }) { return self }
        return hit
    }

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
            item.cornerRadius = radius
            item.cornerCurve = .continuous
            layer?.addSublayer(item)
        }
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        clip.layer?.cornerCurve = .continuous
        clip.layer?.cornerRadius = radius - NotchPieceLayout.padding
        addSubview(clip)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setColors(_ colors: [NSColor], rim: NSColor) {
        self.colors = colors.map(\.cgColor)
        self.rim = rim.cgColor
        style()
    }

    private func style() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadowLayer.isHidden = isGlass
        fillLayer.colors = isGlass ? nil : colors
        fillLayer.borderColor = isGlass ? NSColor(white: 1, alpha: 0.5).cgColor : isWelcoming ? NotchPalette.current.rim.cgColor : rim
        fillLayer.borderWidth = isGlass ? (isWelcoming ? 1.5 : 0) : isWelcoming ? 2 : 1
        fillLayer.cornerRadius = isGlass ? NotchPieceLayout.height / 2 : radius
        // A corner on a layer around glass would cut off the glass's own edge.
        clip.layer?.cornerRadius = isGlass ? 0 : radius - NotchPieceLayout.padding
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
        shadowLayer.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        fillLayer.frame = bounds
        // Glass lifts under the pointer, so the clip leaves it room above and below.
        clip.frame = bounds.insetBy(dx: NotchPieceLayout.padding, dy: isGlass ? 0 : NotchPieceLayout.padding)
        self.contentWidth = max(contentWidth, clip.bounds.width)
        scroll(to: offset)
        CATransaction.commit()
        needsDisplay = true
    }

    private func scroll(to target: CGFloat) {
        travel = min(max(0, target), room)
        offset = travel
        if isGlass { offset = NotchGlass.aligned(stops.min { abs($0 - travel) < abs($1 - travel) } ?? 0, in: self) }
        content?.frame = NSRect(x: -offset, y: isGlass ? NotchPieceLayout.padding : 0, width: contentWidth,
                                height: clip.bounds.height - (isGlass ? NotchPieceLayout.padding * 2 : 0))
        guard !isGlass else { return showWholeModules() }
        clip.layer?.masksToBounds = true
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
        if frame.minX < offset { scroll(to: isGlass ? frame.minX : frame.minX - 12) }
        else if frame.maxX > offset + width {
            scroll(to: isGlass ? stops.first { $0 >= frame.maxX - width - 0.5 } ?? frame.minX : frame.maxX - width + 12)
        }
    }

    /// Keeps going while a widget is held near one end.
    func nudge(by distance: CGFloat) -> Bool {
        let before = travel
        if isScrollable { scroll(to: travel + distance) }
        return travel != before
    }

    override func scrollWheel(with event: NSEvent) {
        guard isScrollable else { return super.scrollWheel(with: event) }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        // A wheel that moves in notches goes a module at a time.
        if isGlass, !event.hasPreciseScrollingDeltas, sideways != 0 {
            let next = sideways < 0 ? stops.first { $0 > offset + 0.5 } : stops.last { $0 < offset - 0.5 }
            return scroll(to: next ?? offset)
        }
        scroll(to: travel - sideways * (event.hasPreciseScrollingDeltas ? 1 : 12))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Sits above the fill, so an empty piece in Studio can say what it is for.
    override func draw(_ dirtyRect: NSRect) {}

    override func layout() {
        super.layout()
        hint.isHidden = !showsDropHint
        hint.frame = bounds
        hint.show(isGlass && showsDropHint)
    }
    private lazy var hint: NotchDropHint = {
        let view = NotchDropHint(frame: bounds)
        addSubview(view)
        return view
    }()
}

private final class NotchDropHint: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private let circle = NSView()
    /// The empty section's place in Liquid Glass: a circle with a plus.
    func show(_ glass: Bool) {
        guard glass else { return circle.removeFromSuperview() }
        needsDisplay = true
        let side = NotchGlass.unit
        circle.frame = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        if circle.superview == nil { addSubview(circle) }
        NotchGlass.show(NotchGlassModule(.button(.init(symbol: "plus"))), in: circle)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !NotchGlass.isOn else { return }
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 8), xRadius: 14, yRadius: 14)
        outline.setLineDash([5, 4], count: 2, phase: 0)
        outline.lineWidth = 1.5
        NSColor(white: 1, alpha: 0.4).setStroke()
        outline.stroke()
        NotchTile.logo("plus", in: NSRect(x: bounds.midX - 8, y: bounds.midY - 8, width: 16, height: 16), color: NSColor(white: 1, alpha: 0.75))
    }
}

/// Outline around a Dock or slider that is selected in Studio, and around the spot a carried
/// widget will take.
final class NotchSelectionRing: NSView {
    /// That spot is filled lightly too, and rounded the way the tile in it will be.
    var isSpot = false
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        if NotchGlass.isOn {
            // In the module's own shape: the empty spot is a soft fill, gray enough to show over
            // a white page too, and a selected Dock or slider has a ring of the accent, outside it.
            let corner = min(isSpot ? 33 : NotchGlass.radius + 3, bounds.height / 2 - 1)
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: corner, yRadius: corner)
            if isSpot {
                NSColor(white: 0.55, alpha: 0.3).setFill()
                shape.fill()
                return
            }
            // The light edge outside, then the ring of the accent within it.
            for (inset, width, ink) in [(CGFloat(0.25), CGFloat(0.5), NotchGlass.selectionEdge), (1.5, 2, NotchGlass.selection)] {
                let line = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: corner + 1 - inset, yRadius: corner + 1 - inset)
                line.lineWidth = width
                ink.setStroke()
                line.stroke()
            }
            return
        }
        let tile = bounds.height < 44 ? NotchTile.miniRadius : NotchTile.radius
        let radius: CGFloat = isSpot ? min(tile + 1, bounds.height / 2) : 10
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
        if isSpot {
            NotchPalette.current.rim.withAlphaComponent(0.24).setFill()
            shape.fill()
        }
        shape.lineWidth = 2
        NotchPalette.current.rim.setStroke()
        shape.stroke()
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
        if NotchGlass.isOn {
            let words = (name.isEmpty ? 0 : NotchTile.width(name, NotchGlass.titleFont) + 1) + (self.detail.isEmpty ? 0 : min(300, NotchTile.width(self.detail, NotchGlass.statusFont) + 1))
            NotchGlass.show(NotchGlassModule(.tag(name: name, detail: self.detail)), in: self)
            return NSSize(width: words + (name.isEmpty || self.detail.isEmpty ? 24 : 30), height: 28)
        }
        NotchGlass.remove(from: self)
        let gap: CGFloat = name.isEmpty || self.detail.isEmpty ? 0 : 7
        let words = (name.isEmpty ? 0 : NotchTile.width(name, Self.font)) + gap + (self.detail.isEmpty ? 0 : min(300, NotchTile.width(self.detail, Self.detailFont) + 1))
        return NSSize(width: words + 20, height: 25)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !NotchGlass.isOn else { return }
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

/// The notch in pieces: lays out the three zones and the file tray below the camera,
/// inside the notch window.
final class NotchPiecesView: NSView {
    enum Mode: Equatable { case closed, open, tray }

    struct Metrics {
        var cameraWidth: CGFloat = 0
        var menuHeight: CGFloat = 0
        var hasCamera = false
        var limit: CGFloat = StudioLayout.width
    }

    let left = NotchPieceView()
    let middle = NotchPieceView()
    let right = NotchPieceView()
    let trayShelf = NotchFileShelfView(frame: .zero, store: .shared)
    private let trayAirDrop = NotchAirDropView(frame: .zero)
    private let trayPiece = NotchPieceView()
    private let airDropPiece = NotchPieceView()
    private let label = NotchTileLabel()
    /// The blur under the row of modules, and under the name below one of them.
    private var blur: NotchGlassBlur?
    private var labelBlur: NotchGlassBlur?
    private var labelTimer: Timer?

    private(set) var mode = Mode.closed { didSet { if (mode == .closed) != (oldValue == .closed) { updateTrackingAreas() } } }
    var metrics = Metrics() {
        didSet { for piece in pieces { piece.radius = NotchPieceLayout.radius(attached: metrics.hasCamera) } }
    }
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
        trayShelf.onItemsDidChange = { [weak self] _ in self?.fitTray() }
        // Once the drag has finished with both: it may only be passing from one to the other.
        let dragGone = { [weak self] in DispatchQueue.main.async { self?.fitTray() } }
        trayShelf.onDragGone = dragGone
        trayAirDrop.onDragGone = dragGone
        for piece in [left, middle, right, trayPiece, airDropPiece] {
            piece.isHidden = true
            addSubview(piece)
        }
        label.isHidden = true
        label.wantsLayer = true
        addSubview(label)
        left.setAccessibilityLabel("Left piece")
        middle.setAccessibilityLabel("Middle piece")
        right.setAccessibilityLabel("Right piece")
        refreshColors()
        // Liquid Glass takes the accent from macOS, and follows it when it changes.
        accent = NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            if NotchGlass.isOn { self?.refreshColors() }
        }
    }
    private var accent: NSObjectProtocol?
    deinit { if let accent { NotificationCenter.default.removeObserver(accent) } }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    private var movement: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let movement { removeTrackingArea(movement) }
        movement = nil
        // A closed notch takes no click, so it has no use for the pointer either.
        guard mode != .closed else { return }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        movement = area
    }
    override func mouseMoved(with event: NSEvent) { onPointerMoved?() }
    override func mouseExited(with event: NSEvent) { onPointerMoved?() }

    func refreshColors() {
        for piece in pieces { piece.isGlass = NotchGlass.isOn }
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
        // A module's glass reaches a little past it, so nothing is cut at its bounds.
        for container in [leftContainer, rightContainer] { container.layer?.masksToBounds = !NotchGlass.isOn }
        self.left.setContent(leftContainer)
        self.right.setContent(rightContainer)
        middle.setContent(row)
        for item in left + right { prepare(item.view) }
        (row as? StudioPositionedView)?.subviews.forEach(prepare)
    }

    /// Hands every widget back, for the looks that lay them out themselves.
    func unmount() {
        for (items, container) in [(leftItems, leftContainer), (rightItems, rightContainer)] {
            for item in items {
                if let view = item.view, let container { container.addSubview(view) }
            }
        }
        for view in (leftItems + rightItems).compactMap(\.view) + (row?.subviews ?? []) {
            (view as? NotchFileShelfView)?.presentation = .bar
            (view as? NotchAirDropView)?.presentation = .bar
            NotchGlass.remove(from: view)
            (((view as? CustomHeightButton)?.cell as? CustomButtonCell)?.parentItem as? MusicBarItem)?.tileModeDidChange()
        }
        for container in [leftContainer, rightContainer] { container?.layer?.masksToBounds = true }
        for piece in [left, middle, right] {
            piece.setModules([])
            piece.setContent(nil)
        }
        leftItems = []
        rightItems = []
        tiles = [[], [], []]
        lastSizes = []
        remembered = nil
        keeping = nil
        outlinesGap = false
        spotOutline?.removeFromSuperview()
        spotOutline = nil
        plan = Plan()
        shown = Shown()
        slide = nil
        ticker.stop()
        row = nil
        hideBlur()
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

    private func place(_ items: [NSTouchBarItem], in container: NSView) -> [NSView] {
        let views = items.compactMap(\.view)
        for view in views where view.superview !== container {
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = []
            container.addSubview(view)
        }
        return views
    }

    /// Every tile in a zone, in the order the user sees it.
    private(set) var tiles: [[NSView]] = [[], [], []]

    static func size(of view: NSView, natural: CGFloat? = nil, look: NotchLook) -> NotchTile.Size {
        if look == .glass, let slider = view as? CustomSlider, let kind = slider.glassKind {
            var size = NotchTile.Size(ideal: NotchGlass.span(3), minimum: NotchGlass.span(3))
            // Sound is as wide as Control Center's, the first thing to give up when full.
            if kind.title == CustomSlider.GlassKind.volume.title {
                size.ideal = NotchGlass.span(4)
                size.steps = [.init(width: NotchGlass.span(3), rank: -1)]
            }
            return size
        }
        if let button = view as? CustomHeightButton, let item = (button.cell as? CustomButtonCell)?.parentItem, item.drawsAsTile {
            return NotchTile.size(of: item.notchReadout, look: look)
        }
        if let shelf = view as? NotchFileShelfView { return NotchTile.size(of: shelf.notchReadout, look: look) }
        if let airDrop = view as? NotchAirDropView { return NotchTile.size(of: airDrop.notchReadout, look: look) }
        if let stack = view as? NSStackView, !stack.arrangedSubviews.isEmpty, stack.arrangedSubviews.allSatisfy({ $0 is CustomHeightButton }) {
            var width = CGFloat(stack.arrangedSubviews.count) * 34
            if look == .glass { width = NotchGlass.snap(width) }
            return NotchTile.Size(ideal: width, minimum: width)
        }
        // A Dock, slider or dial keeps its own controls and sits in the middle of its place.
        var width = natural ?? view.fittingSize.width
        // A Dock or a strip of events is as wide as what is in it.
        if look == .glass, let content = (view as? NSScrollView)?.documentView { width = content.fittingSize.width }
        if !width.isFinite || width <= 1 { width = max(view.intrinsicContentSize.width, view.frame.width, 40) }
        if look == .glass {
            // A Dock keeps the width of its icons, and gives it up only after every capsule has.
            guard view is NSScrollView else { let grid = NotchGlass.snap(width); return NotchTile.Size(ideal: grid, minimum: grid) }
            let free = min(ceil(width), 520)
            var size = NotchTile.Size(ideal: free, minimum: min(free, NotchGlass.span(2)))
            if free > NotchGlass.span(3) { size.steps = [.init(width: NotchGlass.span(3), rank: 8)] }
            return size
        }
        return NotchTile.Size(ideal: min(ceil(width), 520), minimum: min(ceil(width), 150))
    }

    static func fillsTile(_ view: NSView) -> Bool {
        if let button = view as? CustomHeightButton { return (button.cell as? CustomButtonCell)?.parentItem?.drawsAsTile ?? false }
        return NotchGlass.isOn || view is NotchFileShelfView || view is NotchAirDropView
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
        /// The widget it is about to share a place with.
        var partner: String? = nil
        /// The one it takes the top half from, which moves on past `partner`.
        var out: String? = nil
    }
    var gap: Gap?
    /// While a widget is carried, the widgets that keep a whole place, instead of their own marks.
    var keeping: Set<String>?
    /// Which tiles are half height by nature, whatever place they have been given.
    private(set) var shortTiles: [String: Bool] = [:]
    /// The pairs on screen, so one tile changing height does not reshuffle the others.
    private var remembered: (key: [[String]], pairs: [[String]])?
    /// Whether the spot of the carried widget is outlined.
    var outlinesGap = false
    private(set) var spotOutline: NotchSelectionRing?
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
    /// The open shelf has taken a new width.
    var onTrayFitted: (() -> Void)?
    var reducesMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Where everything goes. Tile frames are inside their piece's contents.
    private struct Plan: Equatable {
        var pieces = [NSRect](repeating: .zero, count: 3)
        var contents = [CGFloat](repeating: 0, count: 3)
        var tiles: [[NSRect]] = [[], [], []]
        var ids: [[String]] = [[], [], []]
        var pairs: [[String]] = []
        var gap: NSRect?
    }
    private struct Shown {
        var pieces = [NSRect](repeating: .zero, count: 3)
        var contents = [CGFloat](repeating: 0, count: 3)
        var tiles: [String: (zone: Int, frame: NSRect)] = [:]
        var spot: NSRect?
    }
    private var plan = Plan()
    private var shown = Shown()
    private var slide: (from: Shown, time: CFTimeInterval)?
    private lazy var ticker = NotchTicker { [weak self] time in self?.continueSlide(time) }
    /// The shelf on its way to a new width.
    private var traySlide: (from: CGFloat, to: CGFloat, time: CFTimeInterval)?
    private(set) lazy var trayTicker = NotchTicker { [weak self] time in self?.continueTraySlide(time) }
    /// Where a shelf that has since become narrower was.
    private var roomGivenUp: NSRect?

    private func id(of view: NSView) -> String { identify?(view) ?? "\(ObjectIdentifier(view).hashValue)" }

    private func measure() -> [[NotchTile.Size]] {
        let look = NotchLook.current
        guard let leftContainer, let rightContainer else { return [[], [], []] }
        let leftViews = place(leftItems, in: leftContainer)
        let rightViews = place(rightItems, in: rightContainer)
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
        shortTiles = [:]
        for zone in tiles.indices {
            for (view, size) in zip(tiles[zone], sizes[zone]) { shortTiles[id(of: view)] = size.isMini }
        }
        if let liftedID {
            for zone in tiles.indices {
                guard let index = tiles[zone].firstIndex(where: { id(of: $0) == liftedID }) else { continue }
                tiles[zone].remove(at: index)
                sizes[zone].remove(at: index)
            }
        }
        for zone in tiles.indices {
            for (index, view) in tiles[zone].enumerated() {
                let name = id(of: view)
                if view.notchStandsAlone && name != gap?.partner || (keeping?.contains(name) ?? view.notchKeepsPlace) {
                    sizes[zone][index].isMini = false
                }
            }
        }
        if keeping == nil, let remembered, remembered.key == rememberKey {
            for zone in tiles.indices {
                let names = tiles[zone].map(id)
                for index in names.indices.dropLast() where remembered.pairs.contains([names[index], names[index + 1]])
                    && sizes[zone][index].isMini && sizes[zone][index + 1].isMini {
                    sizes[zone][index].startsPair = true
                }
            }
        }
        return sizes
    }

    /// The same widgets in the same order with the same chosen heights: the layout has not changed.
    private var rememberKey: [[String]] {
        tiles.map { zone in zone.map { "\(id(of: $0))|\($0.notchStandsAlone)|\($0.notchKeepsPlace)" } }
    }

    /// Who shares a place with whom, as shown now.
    var pairs: [[String]] { plan.pairs }

    /// What a carried widget marks: the widgets that must keep a whole place when it is put here,
    /// or taken away when `spot` is nil, so that every pair it does not touch stays.
    func marks(carrying name: String, isShort: Bool, to spot: NotchPieceLayout.Spot?, keeping pairs: [[String]]) -> [String] {
        let (rows, kept) = NotchPieceLayout.arrange(tiles.map { $0.map(id) }, carrying: name, to: spot, keeping: pairs)
        let tall = Set(tiles.joined().filter(\.notchStandsAlone).map(id))
        return NotchPieceLayout.standAlone(rows, pairs: kept) { other in
            if other == name { return isShort }
            return shortTiles[other] == true && (other == spot?.partner || !tall.contains(other))
        }
    }

    /// Repositions tiles only when a readout needs a different width.
    func relayoutIfNeeded() {
        guard mode == .open else { return }
        if measure() != lastSizes { layoutPieces() }
    }

    private func makePlan(_ sizes: [[NotchTile.Size]]) -> Plan {
        var sizes = sizes
        let ids = tiles.map { $0.map(id) }
        // The order the pieces are drawn in, which differs from the tiles' own only while a widget
        // moves on to make room for the carried one.
        var order = sizes.map { Array($0.indices) }
        var gapIndex = 0
        if let gap {
            gapIndex = min(gap.index, sizes[gap.zone].count)
            if let out = gap.out, let partner = gap.partner, let from = ids[gap.zone].firstIndex(of: out),
               let other = ids[gap.zone].firstIndex(of: partner), from < order[gap.zone].count {
                order[gap.zone].remove(at: from)
                order[gap.zone].insert(from, at: order[gap.zone].firstIndex(of: other)! + 1)
                gapIndex = order[gap.zone].firstIndex(of: other)!
            }
            sizes[gap.zone] = order[gap.zone].map { sizes[gap.zone][$0] }
            sizes[gap.zone].insert(gap.size, at: gapIndex)
        }
        var next = Plan()
        next.ids = ids
        // Modules have only a few widths, so the glass look may use the whole screen for them.
        let limit = NotchGlass.isOn ? bounds.width - NotchPieceLayout.sideMargin * 2 : min(metrics.limit, bounds.width - NotchPieceLayout.sideMargin * 2)
        let empty: CGFloat = emptyPieces.isEmpty ? 0 : NotchGlass.isOn ? NotchGlass.unit : 54
        if NotchGlass.isOn { sizes = NotchPieceLayout.collapse(sizes, available: limit, emptyWidth: empty) }
        let fit = NotchPieceLayout.fit(sizes, available: limit, emptyWidth: empty)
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
            var names: [String?] = order[zone].map { ids[zone][$0] }
            if let gap, gap.zone == zone { names.insert(nil, at: gapIndex) }
            for column in NotchPieceLayout.columns(sizes[zone]) where column.count == 2 {
                if let first = names[column[0]], let second = names[column[1]] { next.pairs.append([first, second]) }
            }
            if let gap, gap.zone == zone { next.gap = frames.remove(at: gapIndex) }
            var own = frames
            for (position, index) in order[zone].enumerated() where position < frames.count { own[index] = frames[position] }
            next.tiles[zone] = zip(own, tiles[zone]).map { Self.frame($0, for: $1) }
            next.pieces[zone] = NSRect(x: x, y: y, width: widths[zone] + NotchPieceLayout.padding * 2, height: NotchPieceLayout.height)
            next.contents[zone] = inner
            x += widths[zone] + NotchPieceLayout.padding * 2 + NotchPieceLayout.pieceGap
        }
        return next
    }

    func layoutPieces() {
        guard !isRebuilding else { return }
        for piece in pieces {
            piece.isGlass = NotchGlass.isOn
        }
        let sizes = measure()
        lastSizes = sizes
        let next = makePlan(sizes)
        let reduces = reducesMotion()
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
        if keeping == nil, gap == nil, liftedID == nil { remembered = (rememberKey, next.pairs) }
        for (zone, piece) in [left, middle, right].enumerated() { piece.scrollRoom = max(0, next.contents[zone] - innerWidth(zone)) }
        place(slide.map { NotchSpring.progress($0.time) } ?? 1)
        if slide != nil { ticker.start(for: self) }
        layoutTray()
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
            if NotchGlass.isOn { frame = NotchGlass.aligned(frame, in: self) }
            next.pieces[zone] = frame
            next.contents[zone] = width
            piece.showsDropHint = tiles[zone].isEmpty && gap?.zone != zone && emptyPieces.contains(zone)
            guard frame.width > 0 else {
                piece.frame = frame
                continue
            }
            var modules: [(view: NSView?, frame: NSRect)] = []
            if NotchGlass.isOn, plan.contents[zone] > innerWidth(zone) + 0.5 {
                modules = zip(tiles[zone], plan.tiles[zone]).map { (view: $0, frame: $1) }
                if let gap, gap.zone == zone, let frame = plan.gap { modules.append((nil, frame)) }
            }
            piece.setModules(modules)
            piece.layoutPiece(frame: frame, contentWidth: width)
            var frames = plan.tiles[zone]
            for (index, id) in plan.ids[zone].enumerated() {
                if amount != 1, let from = slide?.from.tiles[id], from.zone == zone { frames[index] = NotchSpring.mix(from.frame, frames[index], amount) }
                if NotchGlass.isOn { frames[index] = NotchGlass.aligned(frames[index], in: self) }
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
        showGlass()
        showOnlyWhatIsHere()
        showOutline()
    }

    /// Puts the glass behind every widget of an open notch. There is none while it is closed.
    private func showGlass() {
        guard NotchGlass.isOn, mode != .closed else { return hideBlur() }
        showBlur()
        tiles.joined().forEach(NotchGlass.attach)
        if mode == .tray {
            for piece in [trayPiece, airDropPiece] { NotchGlass.show(NotchGlassModule(.plain), in: piece) }
        }
    }

    /// `leaving` are pieces still on their way out, which stay blurred behind until they are gone.
    private func showBlur(leaving: [NSRect] = []) {
        let frames = mode == .tray ? [trayPiece.frame, airDropPiece.frame] : plan.pieces.filter { $0.width > 0 }
        guard let first = frames.first else { return hideBlur() }
        if blur == nil, let made = NotchGlassBlur() {
            addSubview(made, positioned: .below, relativeTo: nil)
            blur = made
        }
        // Full up to the modules' own edges, and gone a little past them.
        let union = (frames.dropFirst() + leaving).reduce(first) { $0.union($1) }
        // The tray's panels fill their pieces, and a stand-in's panel has less room above them.
        let tray = mode == .tray && blur?.isPanel == true
        blur?.margin = tray ? 6 : 12
        let inset = tray ? 0 : NotchPieceLayout.padding
        blur?.cover(union.insetBy(dx: inset, dy: inset), below: bounds.height - metrics.menuHeight)
    }

    private func hideBlur(after delay: CFTimeInterval = 0) {
        blur?.leave(after: delay)
        blur = nil
    }

    /// Where a carried module is, in this view. What it covers of the outline is left out, so the
    /// outline never shows through its glass.
    var carried: NSRect? { didSet { if carried != oldValue { maskOutline() } } }

    private func maskOutline() {
        guard let ring = spotOutline else { return }
        guard NotchGlass.isOn, let carried else { ring.layer?.mask = nil; return }
        let hole = ring.convert(carried, from: self)
        let radius = min(NotchGlass.radius, hole.height / 2, hole.width / 2)
        let path = CGMutablePath()
        path.addRect(ring.bounds)
        if hole.intersects(ring.bounds) { path.addPath(CGPath(roundedRect: hole, cornerWidth: radius, cornerHeight: radius, transform: nil)) }
        let mask = CAShapeLayer()
        mask.path = path
        mask.fillRule = .evenOdd
        ring.layer?.mask = mask
    }

    /// Outlines where the carried widget will go, moving with the others on the way there. There
    /// is nothing left of it once no widget is carried.
    func showOutline() {
        guard outlinesGap, var spot = gapFrame else {
            guard let ring = spotOutline else { return }
            spotOutline = nil
            CATransaction.begin()
            CATransaction.setCompletionBlock { ring.removeFromSuperview() }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.duration = 0.18
            ring.layer?.opacity = 0
            ring.layer?.add(fade, forKey: "fade")
            CATransaction.commit()
            return
        }
        if let slide, let from = slide.from.spot { spot = NotchSpring.mix(from, spot, NotchSpring.progress(slide.time)) }
        shown.spot = spot
        let ring = spotOutline ?? NotchSelectionRing(frame: .zero)
        if ring.superview == nil {
            ring.isSpot = true
            ring.wantsLayer = true
            ring.setAccessibilityElement(false)
            addSubview(ring)
            spotOutline = ring
        }
        // On glass the empty spot is the shape of the module that will fill it.
        let frame = NotchGlass.isOn ? NotchGlass.aligned(spot, in: self) : spot.insetBy(dx: -2, dy: -2)
        if ring.frame != frame {
            ring.frame = frame
            ring.needsDisplay = true
        }
        maskOutline()
    }

    private func showOnlyWhatIsHere() {
        let absent = [liftedID, arrivingID].compactMap { $0 }
        for view in (leftItems + rightItems).compactMap(\.view) + ((row as? StudioPositionedView)?.subviews ?? []) {
            let alpha: CGFloat = !absent.isEmpty && absent.contains(id(of: view)) || pieces.contains { $0.isOut(view) } ? 0 : 1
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
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !NotchGlass.isOn else { return }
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
    private func planned(_ frame: NSRect, in zone: Int, of other: Plan? = nil) -> NSRect {
        let piece = [left, middle, right][zone]
        let plan = other ?? self.plan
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
        return nil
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

    private var piecesTop: CGFloat { bounds.height - metrics.menuHeight - NotchPieceLayout.topGap(attached: metrics.hasCamera) }

    private var trayWidth: CGFloat { NotchFileShelfView.trayWidth(count: trayShelf.items.count) + NotchPieceLayout.padding * 2 }

    func layoutTray() {
        traySlide = nil
        trayTicker.stop()
        placeTray(trayWidth)
    }

    private func placeTray(_ shelf: CGFloat) {
        let total = shelf + NotchPieceLayout.pieceGap + 92
        let x = floor((bounds.width - total) / 2)
        let y = piecesTop - NotchPieceLayout.trayHeight
        trayPiece.layoutPiece(frame: NSRect(x: x, y: y, width: shelf, height: NotchPieceLayout.trayHeight), contentWidth: 0)
        airDropPiece.layoutPiece(frame: NSRect(x: x + shelf + NotchPieceLayout.pieceGap, y: y, width: 92, height: NotchPieceLayout.trayHeight), contentWidth: 0)
        trayShelf.needsLayout = true
    }

    /// Gives an open shelf the width its files need now, with the spring the row uses when a
    /// widget changes width. A file held over it keeps it still until it is dropped or taken away.
    func fitTray() {
        guard mode == .tray, !trayShelf.hasDragOver, !trayAirDrop.hasDragOver else { return }
        let wanted = trayWidth
        let from = trayPiece.frame.width
        guard wanted != (traySlide?.to ?? from) else { return }
        if wanted < from {
            var whole = trayPiece.frame.union(airDropPiece.frame)
            whole.size.height += NotchPieceLayout.topGap(attached: metrics.hasCamera)
            roomGivenUp = roomGivenUp.map { whole.union($0) } ?? whole
        }
        // The files are somewhere else now than the pointer last saw them.
        trayShelf.forgetHover()
        guard window?.isVisible == true, !reducesMotion() else { return settleTray() }
        traySlide = (from, wanted, 0)
        placeTray(max(leastTrayWidth, from))
        showGlass()
        trayTicker.start(for: self)
    }

    /// The box to drop on and the buttons never leave the shelf, even on the way to a new width.
    private var leastTrayWidth: CGFloat {
        NotchFileShelfView.trayLeastWidth(hasFiles: !trayShelf.items.isEmpty) + NotchPieceLayout.padding * 2
    }

    private func continueTraySlide(_ time: CFTimeInterval) {
        guard mode == .tray, let current = traySlide else { return trayTicker.stop() }
        let elapsed = current.time + time
        guard elapsed < NotchSpring.duration else { return settleTray() }
        traySlide = (current.from, current.to, elapsed)
        placeTray(max(leastTrayWidth, NotchSpring.mix(current.from, current.to, NotchSpring.progress(elapsed)).rounded()))
        showGlass()
    }

    private func settleTray() {
        layoutTray()
        showGlass()
        onTrayFitted?()
    }

    /// The shelf does not close on a pointer just because it became narrower: where it was still
    /// holds the notch open until the pointer comes back onto the shelf or leaves that room.
    /// Clicks there already go to what is behind.
    func isInRoomGivenUp(_ point: NSPoint, margin: CGFloat = 12) -> Bool {
        guard mode == .tray, let room = roomGivenUp else { return false }
        if !contains(point, margin: margin), room.insetBy(dx: -margin, dy: -margin).contains(point) { return true }
        roomGivenUp = nil
        return false
    }

    // MARK: Showing and hiding

    private var pieces: [NotchPieceView] { [left, middle, right, trayPiece, airDropPiece] }

    private func shown(in mode: Mode) -> [NotchPieceView] {
        switch mode {
        case .closed: return []
        case .open: return [left, middle, right].filter { $0.frame.width > 0 }
        case .tray: return [trayPiece, airDropPiece]
        }
    }

    func setMode(_ next: Mode, animated: Bool) {
        let previous = mode
        mode = next
        roomGivenUp = nil
        // A shelf going away keeps the width it had reached, and nothing goes on moving it.
        if next != .tray {
            traySlide = nil
            trayTicker.stop()
        }
        // Tiles slide between two arrangements of an open notch, never from one long gone.
        if previous != .open { shown = Shown() }
        hideLabel()
        grower.stop()
        growthRun += 1
        setGrowth(1)
        // What is leaving keeps the blur behind it until it has gone.
        let before = shown(in: previous).map(\.frame)
        switch next {
        case .closed:
            // The blur goes last, so no sharp text ever shows through a fading module.
            hideBlur(after: animated && NotchGlass.isOn ? NotchGlassArrival.blurLeaves : 0)
        case .open, .tray:
            layoutPieces()
            showGlass()
            if NotchGlass.isOn, animated, previous != next { showBlur(leaving: before) }
            // The tray arrives as the row does.
            if previous != next, animated { growIntoPlace() }
        }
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
            if NotchGlass.isOn, self.mode != .closed { self.showBlur() }
            for piece in leaving {
                piece.isHidden = true
                piece.layer?.removeAllAnimations()
                piece.layer?.transform = CATransform3DIdentity
                piece.layer?.opacity = 1
                NotchGlass.remove(from: piece)
            }
        }
        for piece in leaving { animate(piece, showing: false, delay: 0, animated: animated) }
        CATransaction.commit()
        if !animated {
            for piece in leaving {
                piece.isHidden = true
                NotchGlass.remove(from: piece)
            }
        }
    }

    /// As Control Center's, each module's glass grows a little around its own middle while it
    /// fades in. Nothing moves and no word is laid out twice. A transform would break the glass,
    /// so it is its frame that grows.
    private func growIntoPlace() {
        guard NotchGlass.isOn, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        grown = 0
        setGrowth(Self.growth(at: 0))
        grower.start(for: self)
        // A display that stops refreshing (asleep, locked) stops the ticks. Once, when it
        // should be over, the glass is given its full size whatever happened.
        growthRun += 1
        let run = growthRun
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchGlassArrival.end + 0.05) { [weak self] in
            guard let self, self.growthRun == run else { return }
            self.grower.stop()
            self.setGrowth(1)
        }
    }

    private var grown: CFTimeInterval = 0
    private var growthRun = 0
    private lazy var grower: NotchTicker = NotchTicker { [weak self] time in
        guard let self else { return }
        self.grown += time
        self.setGrowth(Self.growth(at: self.grown))
        if self.grown >= NotchGlassArrival.end { self.grower.stop() }
    }

    private static func growth(at time: CFTimeInterval) -> CGFloat {
        let done = time / NotchGlassArrival.end
        return 1 - 0.08 * CGFloat(pow(1 - min(1, max(0, done)), 3))
    }

    private func setGrowth(_ growth: CGFloat) {
        func walk(_ view: NSView) {
            if let glass = view as? NotchGlassView { glass.growth = growth }
            else { view.subviews.forEach(walk) }
        }
        // Only what is arriving grows; all of it is put back.
        (growth < 1 ? shown(in: mode) : pieces).forEach(walk)
    }

    /// Pieces drop out of the camera and are drawn back up into it.
    private func animate(_ piece: NotchPieceView, showing: Bool, delay: CFTimeInterval, animated: Bool) {
        guard let layer = piece.layer else { return }
        // Glass arrives in layers of its own, and leaves in one quick fade over the blur.
        let isGlass = NotchGlass.isOn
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
        if isGlass, showing { return NotchGlassArrival.run(in: piece) }

        let away = tucked(piece)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = showing ? (isMoving ? startOpacity : 0) : startOpacity
        fade.toValue = showing ? 1 : 0
        fade.duration = showing ? 0.14 : isGlass ? NotchGlassArrival.leaves : 0.17
        fade.beginTime = CACurrentMediaTime() + (isGlass ? 0 : delay)
        fade.fillMode = .both
        if !showing { fade.isRemovedOnCompletion = false }
        layer.add(fade, forKey: "pieceFade")
        // Glass only fades. See `growIntoPlace`.
        guard !reduces, !isGlass else { return }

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

#if STUDIO_SELF_TEST
    var isSliding: Bool { slide != nil }

    /// As a display that stops refreshing just after the opening began.
    func stallOpening() { grower.stop() }

    /// Holds the opening just begun at one moment of it, for a picture: the real animations,
    /// stopped. Nil lets them run.
    func holdOpening(at time: CFTimeInterval?, since start: CFTimeInterval) {
        grower.stop()
        growthRun += 1
        guard let layer else { return }
        layer.speed = time == nil ? 1 : 0
        layer.timeOffset = time.map { start + $0 } ?? 0
        setGrowth(time.map(Self.growth) ?? 1)
    }
#endif

    // MARK: Pointer

    /// Where the pointer counts as being on the notch, in this view's coordinates.
    func contains(_ point: NSPoint, margin: CGFloat = 0) -> Bool {
        if isCamera(point, margin: margin) { return true }
        let frames = shown(in: mode).map(\.frame)
        guard let first = frames.first else { return false }
        // The slim gaps between pieces, and up to the menu bar, are part of the notch.
        var whole = frames.dropFirst().reduce(first) { $0.union($1) }
        whole.size.height += NotchPieceLayout.topGap(attached: metrics.hasCamera)
        return whole.insetBy(dx: -margin, dy: -margin).contains(point)
    }

    /// Reaches above the screen, so a pointer pushed against the top edge still counts.
    func isCamera(_ point: NSPoint, margin: CGFloat = 0) -> Bool {
        guard metrics.hasCamera else { return false }
        return NSRect(x: bounds.midX - metrics.cameraWidth / 2 - margin, y: bounds.height - metrics.menuHeight,
                      width: metrics.cameraWidth + margin * 2, height: metrics.menuHeight + 4).contains(point)
    }

    func reveal(_ view: NSView) { piece(containing: view)?.reveal(view) }

    /// The part of the notch that covers the screen below the menu bar.
    var coveredFrames: [NSRect] { shown(in: mode).map(\.frame) }

    // MARK: Tile label

    func showLabel(for readout: NotchReadout, under view: NSView) {
        labelTimer?.invalidate()
        let detail = readout.detail ?? ""
        // Buttons that are only a picture still say what they do.
        let name = readout.name.isEmpty ? view.accessibilityLabel() ?? "" : readout.name
        guard mode == .open, !(name.isEmpty && detail.isEmpty) else { return hideLabel() }
        labelTimer = Timer.scheduledTimer(withTimeInterval: label.isHidden ? 0.4 : 0.05, repeats: false) { [weak self, weak view] _ in
            guard let self, let view, view.window === self.window, self.mode == .open else { return }
            let size = self.label.show(name: name, detail: detail == name ? "" : detail)
            let tile = self.convert(view.bounds, from: view)
            let x = min(max(8, tile.midX - size.width / 2), self.bounds.width - size.width - 8)
            let frame = NSRect(x: round(x), y: self.piecesTop - NotchPieceLayout.height - 6 - size.height, width: size.width, height: size.height)
            self.label.frame = NotchGlass.isOn ? NotchGlass.aligned(frame, in: self) : frame
            self.label.isHidden = false
            self.showLabelBlur()
            if NotchGlass.isOn, size.width > 0 { NotchGlassArrival.run(in: self.label) }
        }
    }

    func hideLabel() {
        labelTimer?.invalidate()
        labelTimer = nil
        label.isHidden = true
        NotchGlass.remove(from: label)
        labelBlur?.leave()
        labelBlur = nil
    }

    private func showLabelBlur() {
        guard NotchGlass.isOn else { return }
        if labelBlur == nil, let made = NotchGlassBlur() {
            // Under the modules, which it must not soften.
            addSubview(made, positioned: blur == nil ? .below : .above, relativeTo: blur)
            // A stand-in's panel is the label's own shape, clear of the row's.
            made.margin = 0
            labelBlur = made
        }
        labelBlur?.cover(label.frame, below: bounds.height - metrics.menuHeight)
    }

    // MARK: Dropping widgets from Studio

    static let zoneNames = ["leftWing", "bar", "rightWing"]

    /// Which piece a carried tile is over, and which tile it would go in front of. The gap
    /// moves tiles aside, which is what keeps it from flickering between two places.
    func insertion(at point: NSPoint) -> (zone: Int, index: Int, before: String?)? {
        guard let zone = nearestZone(to: point, in: plan, within: 40) else { return nil }
        var count = 0
        for frame in plan.tiles[zone].map({ planned($0, in: zone) }) {
            guard point.x > frame.midX else { break }
            count += 1
        }
        return (zone, count, count < plan.ids[zone].count ? plan.ids[zone][count] : nil)
    }

    /// Whether a carried widget's middle is above (1), in (0) or below (-1) the middle of the pieces.
    func band(of level: CGFloat) -> Int {
        let height = level - (piecesTop - NotchPieceLayout.height + NotchPieceLayout.padding + NotchTile.height / 2)
        return abs(height) <= NotchTile.height / 6 ? 0 : height > 0 ? 1 : -1
    }

    /// Whether a point is over the pieces themselves, not just on its way to them.
    func isOver(_ point: NSPoint, margin: CGFloat) -> Bool {
        let frames = plan.pieces.filter { $0.width > 0 }
        guard let first = frames.first else { return false }
        return frames.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -margin * 2, dy: -margin).contains(point)
    }

    /// Whether the pointer is still over the place held open.
    func isOverGap(_ point: NSPoint) -> Bool {
        guard let frame = gapFrame else { return false }
        return point.x >= frame.minX - 6 && point.x <= frame.maxX + 6
    }

    /// The same for a half-height tile. In the middle of a place it takes the whole height
    /// there, and above or below it shares with what is there. `partner` is who it shares with,
    /// and `out` one that had the top of a pair and moves on. `pairs` are the ones to leave alone.
    func shortInsertion(at point: NSPoint, band: Int, keeping pairs: [[String]]) -> (zone: Int, before: String?, partner: String?, out: String?)? {
        guard let zone = nearestZone(to: point, in: plan, within: 40) else { return nil }
        // Who shares a place is read from how it was, and where they are from what is on screen.
        let names = tiles[zone].map(id).filter { $0 != liftedID }
        var places: [(first: Int, count: Int, frame: NSRect, isShort: Bool)] = []
        var at = 0
        while at < names.count {
            let count = at + 1 < names.count && pairs.contains([names[at], names[at + 1]]) ? 2 : 1
            let frame = names[at..<at + count].compactMap(plannedFrame(of:)).reduce(NSRect.null) { $0.union($1) }
            places.append((at, count, frame, shortTiles[names[at]] == true))
            at += count
        }
        func name(_ index: Int) -> String? { index < names.count ? names[index] : nil }
        let next = places.firstIndex { point.x <= $0.frame.maxX }
        let isOver = next.map { point.x >= places[$0].frame.minX } ?? false
        var index = next.map { places[$0].first } ?? names.count
        var shared: Int?
        if band != 0 {
            let previous = (next ?? places.count) - 1
            if !isOver, previous >= 0, places[previous].isShort, places[previous].count == 1 { shared = previous }
            else if let next, places[next].isShort { shared = next }
        }
        if let shared {
            let place = places[shared], top = names[place.first]
            if place.count == 1 { return (zone, band > 0 ? top : name(place.first + 1), top, nil) }
            let bottom = names[place.first + 1]
            return (zone, bottom, band > 0 ? bottom : top, band > 0 ? top : nil)
        }
        if let next, isOver, point.x > places[next].frame.midX { index += places[next].count }
        return (zone, name(index), nil, nil)
    }

    private func nearestZone(to point: NSPoint, in plan: Plan, within reach: CGFloat) -> Int? {
        func distance(_ frame: NSRect) -> CGFloat { max(0, frame.minX - point.x, point.x - frame.maxX) }
        guard let zone = (0..<3).filter({ plan.pieces[$0].width > 0 }).min(by: { distance(plan.pieces[$0]) < distance(plan.pieces[$1]) }),
              distance(plan.pieces[zone]) < reach else { return nil }
        return zone
    }

    func piece(containing view: NSView) -> NotchPieceView? { [left, middle, right].first { view.isDescendant(of: $0) } }
}
