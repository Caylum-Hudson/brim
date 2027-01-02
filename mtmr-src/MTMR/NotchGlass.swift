import Cocoa
import CoreText

/// The Liquid Glass look: every widget is a module of its own, as in Control Center.
/// Every number was measured from macOS Control Center.
enum NotchGlass {
    static let unit: CGFloat = 64
    static let gap: CGFloat = 12
    static let sectionGap: CGFloat = 24
    static let radius: CGFloat = 32
    static let sliderRadius: CGFloat = 24
    /// The room a color's dot takes before a button's words.
    static let dot: CGFloat = 12
    /// Widths on Control Center's grid: a circle, then two, three or four columns.
    static func span(_ columns: Int) -> CGFloat { CGFloat(columns) * unit + CGFloat(columns - 1) * gap }

    /// The narrowest width on the grid that holds this much.
    static func snap(_ width: CGFloat) -> CGFloat { (1...4).map(span).first { width <= $0 + 0.5 } ?? ceil(width) }

    static var isOn: Bool { NotchLook.current == .glass }
    /// Whether widgets built now are for a Liquid Glass notch.
    static var isBuilding: Bool { isOn && AppSettings.simulatorEnabled && AppSettings.simulatorMode != "bottom" }

    /// The user's accent, exactly as macOS fills its own prominent buttons with it.
    static var accent: NSColor { resolved(.controlAccentColor, .darkAqua) }
    /// Studio's ring round the selected module: the accent itself, with a fine light edge outside
    /// it for a dark background or one of its own color.
    static var selection: NSColor { accent }
    static var selectionEdge: NSColor { NSColor(white: 1, alpha: 0.6) }
    /// Words on a button filled with the accent.
    static var onAccent: NSColor { luminance(accent) < 0.4 ? .white : NSColor(white: 0.05, alpha: 1) }
    static func luminance(_ color: NSColor) -> CGFloat {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ value: CGFloat) -> CGFloat { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
    /// The same inside a white circle, where macOS uses the light appearance's color.
    static var accentOnWhite: NSColor { resolved(.controlAccentColor, .aqua) }
    /// The accent inside a white circle, as the editor's page takes it: "#RRGGBB".
    static var accentHex: String {
        let color = accentOnWhite
        return String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()), Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
    }
    /// A color the user picked, light enough to read on the glass.
    static func onGlass(_ color: NSColor) -> NSColor {
        var color = color.usingColorSpace(.sRGB) ?? color
        while luminance(color) < 0.4, let lighter = color.blended(withFraction: 0.1, of: .white) { color = lighter }
        return color
    }
    static let indigo = NSColor(srgbRed: 109 / 255, green: 124 / 255, blue: 1, alpha: 1)

    private static func resolved(_ color: NSColor, _ appearance: NSAppearance.Name) -> NSColor {
        var out = color
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
        return out
    }

    static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let statusFont = NSFont.systemFont(ofSize: 11, weight: .regular)
    static let mediaFont = NSFont.systemFont(ofSize: 12, weight: .bold)
    static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
    /// A time inside its own ring.
    static let ringFont = NSFont.monospacedDigitSystemFont(ofSize: 11.7, weight: .semibold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)

    // MARK: The slider

    static let amountChanged = Notification.Name("NotchGlassAmountChanged")

    /// The slider's value from the editor: a number from 0 to 1, or null for macOS's own.
    static func amount(from raw: Any) -> (valid: Bool, value: Double?) {
        if raw is NSNull { return (true, nil) }
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              (0...1).contains(number.doubleValue) else { return (false, nil) }
        return (true, number.doubleValue)
    }

    /// What macOS's own Liquid Glass slider is set to.
    static var systemAmount: Double {
        let value = CFPreferencesCopyValue("NSGlassTintAmount" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (value as? NSNumber)?.doubleValue ?? 0
    }
    static var amount: Double { AppSettings.glassAmount ?? systemAmount }
    /// The dark that the slider lays over glass, on top of what macOS does with the setting.
    static var smoke: NSColor { NSColor(white: 0.09, alpha: 0.75 * amount) }

    /// Glass reads this app's own copy of the system setting, and takes a change at once when told.
    static func applyAmount() {
        if let amount = AppSettings.glassAmount { UserDefaults.standard.set(amount, forKey: "NSGlassTintAmount") }
        else { UserDefaults.standard.removeObject(forKey: "NSGlassTintAmount") }
        NotificationCenter.default.post(name: Notification.Name("NSGlassEffectDiffusionDidChangeNotification"), object: nil)
        NotificationCenter.default.post(name: amountChanged, object: nil)
    }

#if STUDIO_SELF_TEST
    /// Pictures of what macOS 13 to 25 show.
    static var forcesFallback = false
#endif

    // MARK: Which module

    struct Glyph: Equatable {
        var symbol = ""
        var image: NSImage?
        /// How full a battery is. It is drawn to this level.
        var level: Double?
        var isEmpty: Bool { symbol.isEmpty && image == nil }
    }

    /// What a widget's module shows. A capsule becomes a circle when it is given only a circle's room.
    static func module(for readout: NotchReadout) -> NotchGlassModule {
        var glyph = Glyph(symbol: readout.symbol, image: readout.image)
        glyph.symbol = controlCenterSymbol(glyph.symbol)
        let red = NSColor.systemRed
        func module(_ content: NotchGlassModule.Content, on: Bool = false, tint: NSColor? = nil, fill: NSColor? = nil) -> NotchGlassModule {
            NotchGlassModule(content, on: on, tint: tint, fill: fill)
        }
        func capsule(_ title: String, _ status: String, progress: Double? = nil, on: Bool = false, tint: NSColor? = nil) -> NotchGlassModule {
            module(.capsule(glyph, title: title, status: status, progress: progress), on: on, tint: tint)
        }
        switch readout.kind {
        case let .media(title, artist, artwork, _, isPlaying):
            guard !title.isEmpty else { return module(.button(Glyph(symbol: "music.note"))) }
            return module(.media(art: artwork, title: title, artist: artist, playing: isPlaying))
        case let .toggle(isOn):
            if readout.glass == .focus { return capsule("Do Not Disturb", isOn ? "On" : "Off", on: isOn, tint: isOn ? indigo : nil) }
            return module(.button(glyph), on: isOn, tint: readout.tint == .red ? red : nil)
        case let .gauge(value, progress):
            let title = unit(value, symbol: readout.symbol)
            switch readout.glass {
            case .battery:
                let charging = readout.symbol.contains("bolt")
                glyph.level = progress
                let low = readout.tint == .red || readout.tint == .amber
                // The level is in the sign itself, so it needs no ring. Color only says trouble.
                return capsule(title, readout.note ?? (charging ? "Charging" : "Battery"), tint: !charging && low ? red : nil)
            case .timer:
                var timer = capsule(title, readout.name, progress: progress, on: progress > 0)
                timer.countdown = progress > 0
                return timer
            default:
                return capsule(title, readout.name, progress: progress)
            }
        case let .gauges(list):
            return module(.gauges(list.prefix(3).map {
                NotchReadout.Gauge(symbol: $0.symbol, name: $0.name, value: unit($0.value, symbol: $0.symbol), progress: $0.progress)
            }))
        case let .value(value):
            switch readout.glass {
            case .button: return module(.button(glyph))
            case .clock: return module(.label(title: value, status: readout.name == "Date" ? "" : readout.name))
            case .output: return capsule(value, "Sound Output")
            case .alert:
                if value == "Calm" || value == "Checking" { return module(.button(glyph)) }
                return capsule(value, readout.name, on: true, tint: red)
            default:
                let muted = value == "Muted"
                let call = muted || value == "Mic on"
                // Muted is never said with color alone.
                if muted { glyph.symbol = "mic.slash.fill" }
                return capsule(value, readout.note ?? readout.name, on: call, tint: muted ? red : nil)
            }
        case let .rows(rows):
            func line(_ index: Int) -> String {
                guard rows.indices.contains(index) else { return "" }
                return (rows[index].symbol == "arrow.up" ? "↑ " : rows[index].symbol == "arrow.down" ? "↓ " : "") + rows[index].text
            }
            return module(.capsule(Glyph(symbol: "arrow.up.arrow.down"), title: line(0), status: line(1), progress: nil))
        case let .files(count, thumbnails):
            guard count > 0 else { return module(.button(glyph)) }
            return module(.files(thumbnails, title: count == 1 ? "1 file" : "\(count) files", status: readout.name))
        case .action:
            if readout.glass == .focus { return capsule("Focus", "Settings", tint: indigo) }
            guard glyph.isEmpty else { return module(.button(glyph), fill: readout.fill) }
            return module(.label(title: readout.name, status: ""), fill: readout.fill)
        }
    }

    /// A bare number says what it counts: degrees for a temperature, percent for the rest.
    private static func unit(_ value: String, symbol: String) -> String {
        guard !value.isEmpty, value.allSatisfy(\.isNumber) else { return value }
        return value + (symbol.hasPrefix("thermometer") ? "\u{00B0}" : "%")
    }

    // MARK: How wide

    static func size(of readout: NotchReadout) -> NotchTile.Size {
        func fixed(_ width: CGFloat) -> NotchTile.Size { NotchTile.Size(ideal: width, minimum: width) }
        // The lowest rank gives up its room first.
        func capsule(_ rank: Int, width: CGFloat = span(2)) -> NotchTile.Size {
            NotchTile.Size(ideal: width, minimum: unit, steps: [.init(width: unit, rank: rank)])
        }
        switch module(for: readout).content {
        case .button, .tag, .plain: return fixed(unit)
        case .media:
            return NotchTile.Size(ideal: span(4), minimum: unit, steps: [.init(width: span(3), rank: 5), .init(width: span(2), rank: 6), .init(width: unit, rank: 7)])
        case .capsule:
            switch readout.kind {
            case .rows: return capsule(0)
            case .gauge: return capsule(1)
            default: return capsule(readout.glass == .output ? 4 : 2)
            }
        case let .gauges(list): return capsule(1, width: span(list.count > 2 ? 3 : 2))
        case .files: return capsule(3)
        case let .label(title, status):
            if !status.isEmpty { return capsule(2) }
            guard module(for: readout).fill != nil else { return fixed(title.count <= 3 ? unit : span(2)) }
            // A short word fits a circle, which takes the color in place of the dot.
            return fixed((title as NSString).size(withAttributes: [.font: titleFont]).width <= unit - 14 ? unit : span(2))
        case .slider: return fixed(span(3))
        }
    }

    /// Control Center's own symbols for a few widgets are not public ones.
    static func controlCenterSymbol(_ symbol: String) -> String {
        if let own = ownSymbols[symbol], privateSymbols?.image(forResource: own) != nil { return own }
        // A filled web camera on its stand reads as a lollipop.
        return symbol == "web.camera.fill" ? "web.camera" : symbol
    }
    static let privateSymbols = Bundle(path: "/System/Library/CoreServices/CoreGlyphsPrivate.bundle")
    private static let ownSymbols = ["circle.lefthalf.filled": "appearance.darkmode.inverse", "dot.radiowaves.left.and.right": "airdrop"]

    // MARK: Glass behind the widgets

    /// The same place on whole pixels. Between them the dimming layer behind a module's words drops
    /// out, so whatever moves or scrolls glass goes from pixel to pixel.
    static func aligned(_ value: CGFloat, in view: NSView) -> CGFloat {
        let scale = view.window?.backingScaleFactor ?? 2
        return (value * scale).rounded() / scale
    }
    static func aligned(_ rect: NSRect, in view: NSView) -> NSRect {
        NSRect(x: aligned(rect.minX, in: view), y: aligned(rect.minY, in: view), width: aligned(rect.width, in: view), height: aligned(rect.height, in: view))
    }

    static func glass(in host: NSView) -> NotchGlassView? {
        for case let view as NotchGlassView in host.subviews { return view }
        return nil
    }

    /// Gives a view its module, or changes the one it has. Events go to the view itself.
    @discardableResult
    static func show(_ module: NotchGlassModule, in host: NSView) -> NotchGlassView {
        if let existing = glass(in: host) {
            existing.module = module
            if existing.frame != host.bounds { existing.frame = host.bounds }
            return existing
        }
        let view = NotchGlassView(module)
        view.frame = host.bounds
        view.autoresizingMask = [.width, .height]
        // Under whatever the view draws with views of its own, such as icons and badges.
        host.addSubview(view, positioned: .below, relativeTo: nil)
        return view
    }

    static func remove(from host: NSView) {
        for view in host.subviews {
            if view is NotchGlassView { view.removeFromSuperview() } else { remove(from: view) }
        }
    }

    /// The module of a widget on the notch, and its state right now.
    static func module(of view: NSView) -> NotchGlassModule? {
        if let button = view as? CustomHeightButton {
            guard let item = button.tileItem, !isGrouped(button) else { return nil }
            var module = module(for: item.notchReadout)
            module.hovered = button.isSimulatorHovered
            module.pressed = button.isHighlighted
            if case .media = module.content { module.lit = button.litControl }
            module.selected = item.isNotchSelected
            return module
        }
        if let shelf = view as? NotchFileShelfView {
            guard shelf.presentation == .tile else { return nil }
            var module = module(for: shelf.notchReadout)
            module.hovered = shelf.isGlassHovered
            module.selected = shelf.isGlassTargeted
            return module
        }
        if let airDrop = view as? NotchAirDropView {
            guard airDrop.presentation == .tile else { return nil }
            var module = module(for: airDrop.notchReadout)
            module.hovered = airDrop.isGlassHovered
            module.pressed = airDrop.isGlassPressed
            module.selected = airDrop.isGlassTargeted
            return module
        }
        if let slider = view as? CustomSlider, let kind = slider.glassKind {
            let span = slider.maxValue - slider.minValue
            let value = span > 0 ? (slider.doubleValue - slider.minValue) / span : 0
            var module = NotchGlassModule(.slider(title: kind.title, value: value, low: kind.low, high: kind.high))
            module.disabled = !slider.isEnabled
            return module
        }
        return nil
    }

    /// A button that shares one module with others, unlike those in a strip that scrolls.
    static func isGrouped(_ view: NSView) -> Bool {
        guard let stack = view.superview as? NSStackView else { return false }
        return stack.enclosingScrollView?.documentView !== stack
    }

    /// Puts glass behind one widget. A Dock and other controls of their own get a plain capsule.
    static func attach(_ view: NSView) {
        if let module = module(of: view) {
            show(module, in: view)
        } else if view is NotchFileShelfView || view is NotchAirDropView || (view as? CustomHeightButton)?.tileItem != nil {
            return
        } else {
            // Up Next is a strip of buttons, and each is a module of its own.
            let strip = (view as? NSScrollView)?.documentView as? NSStackView
            let tiles = strip?.arrangedSubviews.filter { ($0 as? CustomHeightButton)?.tileItem != nil } ?? []
            if tiles.isEmpty { show(NotchGlassModule(.plain), in: view) }
            else { tiles.forEach(attach) }
        }
    }

    /// For a view about to draw. AppKit asks hidden views too, and a closed notch gets no glass.
    static func attachIfShown(_ view: NSView) {
        if !view.isHiddenOrHasHiddenAncestor { attach(view) }
    }

    /// The widget changed. Does nothing unless its glass is up.
    static func refresh(_ view: NSView) {
        guard let glass = glass(in: view), let module = module(of: view) else { return }
        glass.module = module
    }
}

/// A widget whose module has previous, play and next of its own.
protocol NotchTransport: AnyObject {
    func perform(_ control: NotchGlassModule.Control)
}

/// A plain value: what a module shows and in which state.
struct NotchGlassModule: Equatable {
    enum Content: Equatable {
        /// A circle with only a glyph.
        case button(NotchGlass.Glyph)
        /// A glyph in a circle, then the value and what it is.
        case capsule(NotchGlass.Glyph, title: String, status: String, progress: Double?)
        /// Words alone, or a time and a date.
        case label(title: String, status: String)
        case media(art: NSImage?, title: String, artist: String, playing: Bool)
        case slider(title: String, value: Double, low: String, high: String)
        case gauges([NotchReadout.Gauge])
        case files([NSImage], title: String, status: String)
        /// A widget's name, under it.
        case tag(name: String, detail: String)
        /// Glass only, behind controls of their own.
        case plain
    }

    var content: Content
    /// On or in use: a white circle.
    var on: Bool
    var tint: NSColor?
    /// A color the user picked for a button of their own.
    var fill: NSColor?
    var hovered = false
    var pressed = false
    /// The control of a song under the pointer. It takes the light in place of the whole module,
    /// stronger while `pressed`.
    var lit: Control?
    var selected = false
    var disabled = false
    /// Carried in the hand, over other modules.
    var lifted = false
    /// A timer that is running: as a circle, a ring with the time left inside it.
    var countdown = false
    var radius: CGFloat?
    /// A pop-up, which holds small words, lets less light through than a module on the bar.
    var dense = false

    init(_ content: Content, on: Bool = false, tint: NSColor? = nil, fill: NSColor? = nil) {
        self.content = content
        self.on = on
        self.tint = tint
        self.fill = fill
        if case .slider = content { radius = NotchGlass.sliderRadius }
    }

    enum Control {
        case previous, playPause, next
        /// What a click on it does, for the label under the module.
        func name(playing: Bool) -> String {
            switch self {
            case .previous: return "Previous Track"
            case .playPause: return playing ? "Pause" : "Play"
            case .next: return "Next Track"
            }
        }
    }
}

/// The panel never becomes key, and glass in such a window draws flat and dim unless told otherwise.
final class NotchGlassPanel: NSPanel {
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func looksActive() -> Bool { true }
}

/// Control Center blurs all that is behind it before its glass bends it, so text is never read
/// through a module or between two. This is that blur under a group of modules: full where they
/// are, gone softly a little beyond them, and with no color of its own. Without the private
/// layer that can do it, as before macOS 26, one panel of the system's own material stands
/// behind the whole row, as Control Center's did there.
final class NotchGlassBlur: NSView {
    private let radius: Double
    private let reach: CGFloat
    /// At the sides it takes longer to go: there a shorter fall turns letters to smear inside a word.
    private let side: CGFloat
    private let rounding: CGFloat
    private var backdrop: CALayer?
    private var panel: NotchStandInPanel?
    private var core = NSRect.zero
    /// Its frame for a row of full size, and how many points of the mask lie on one of the screen.
    private var planned = NSRect.zero
    private var detail: CGFloat = 0
    /// How far the stand-in's panel reaches past the modules.
    var margin: CGFloat = 12
    var isPanel: Bool { panel != nil }

    /// The radius of 3 is measured from the smear in Control Center. It falls to nothing over
    /// `reach` below and `side` to either hand; a fall shorter than the blur's own spread cuts
    /// words along a scalloped line. With no reach it stops at the edge, for a blur that ends under a module's rim. There the
    /// stand-in's modules have material of their own, and need none.
    init?(reach: CGFloat = 48, radius: Double = 3, rounding: CGFloat = NotchGlass.radius) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else { return nil }
        var type: CALayer.Type?
        if #available(macOS 26.0, *), Self.filter(radius, mask: nil) != nil { type = NSClassFromString("CABackdropLayer") as? CALayer.Type }
#if STUDIO_SELF_TEST
        if NotchGlass.forcesFallback { type = nil }
#endif
        guard type != nil || reach > 0 else { return nil }
        self.reach = reach
        side = reach > 0 ? 120 : 0
        self.radius = radius
        self.rounding = rounding
        super.init(frame: .zero)
        wantsLayer = true
        if let type {
            let made = type.init()
            // As the system's own materials ask, so that it sees the windows behind this one.
            if made.responds(to: NSSelectorFromString("setWindowServerAware:")) { made.setValue(true, forKey: "windowServerAware") }
            layer?.addSublayer(made)
            backdrop = made
        } else {
            let made = NotchStandInPanel()
            addSubview(made)
            panel = made
            // Its shadow stops at the menu bar, as it does.
            layer?.masksToBounds = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    private static func filter(_ radius: Double, mask: CGImage?) -> NSObject? {
        let factory = NSSelectorFromString("filterWithType:")
        guard let filters = NSClassFromString("CAFilter") as? NSObject.Type, filters.responds(to: factory),
              let blur = filters.perform(factory, with: "variableBlur")?.takeUnretainedValue() as? NSObject else { return nil }
        blur.setValue(radius, forKey: "inputRadius")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        if let mask { blur.setValue(mask, forKey: "inputMaskImage") }
        return blur
    }

    /// Full over `rect`, gone `reach` below it and `side` beside it, and nothing above `ceiling`.
    /// Working the mask out is slow. A row that only grows or shrinks keeps the one of its full
    /// size, and one on its way to another shape has a coarse one, which nobody can see in so soft an edge.
    func cover(_ rect: NSRect, below ceiling: CGFloat, zoom: NotchRowZoom? = nil, isChanging: Bool = false) {
        if let panel {
            let rect = zoom?(rect) ?? rect
            var body = rect.insetBy(dx: -margin, dy: -margin)
            body.size.height = max(1, min(body.maxY, ceiling) - body.minY)
            var outer = body.insetBy(dx: -NotchStandInPanel.shadowRoom, dy: -NotchStandInPanel.shadowRoom)
            outer.size.height = max(1, min(outer.maxY, ceiling) - outer.minY)
            frame = outer
            panel.frame = bounds
            panel.show(body.offsetBy(dx: -outer.minX, dy: -outer.minY), radius: min(rounding + margin, body.height / 2, body.width / 2))
            return
        }
        var outer = rect.insetBy(dx: -side, dy: -reach)
        outer.size.height = max(1, min(outer.maxY, ceiling) - outer.minY)
        let inner = rect.offsetBy(dx: -outer.minX, dy: -outer.minY)
        let place = zoom?(outer) ?? outer
        let detail: CGFloat = isChanging ? 0.5 : 2
        let isSame = outer.size == planned.size && inner == core && detail == self.detail
        guard place != frame || !isSame else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        frame = place
        backdrop?.frame = bounds
        guard !isSame else { return }
        planned = outer
        core = inner
        self.detail = detail
        // Only the radius falls. A fading blur would leave sharp letters lying over their own
        // blurred copy, which reads as a doubled line.
        if let mask = mask(), let backdrop, let blur = Self.filter(radius, mask: mask) { backdrop.filters = [blur] }
    }

    private static var masks: [String: CGImage] = [:]

    /// How much of the blur each point gets, by how far it is from `core`: a smootherstep, so
    /// that nobody can point to where it ends. The menu bar is close above, so at the top it
    /// starts to fall inside the row.
    private func mask() -> CGImage? {
        let scale = detail, low: CGFloat = 10, above: CGFloat = 16
        let width = Int(ceil(planned.width * scale)), height = Int(ceil(planned.height * scale))
        let corner = min(rounding, core.width / 2, core.height / 2)
        let key = "\(width) \(height) \(core) \(reach) \(side) \(rounding)"
        if let made = Self.masks[key] { return made }
        var alpha = [UInt8](repeating: 0, count: width * height * 4)
        // Only what is beside the two corners differs along a row, so only that is worked out.
        let left = min(width, max(0, Int(ceil((core.minX + corner) * scale))))
        let right = max(left, min(width, Int((core.maxX - corner) * scale)))
        for row in 0..<height {
            let y = planned.height - (CGFloat(row) + 0.5) / scale
            let dy = max(core.minY + corner - y, 0, y - (core.maxY - corner))
            let over = max(0, y - (core.maxY - low)) / above
            func share(_ dx: CGFloat) -> UInt8 {
                let away = hypot(dx, dy), distance = max(0, away - corner)
                guard reach > 0 else { return distance > 0 ? 0 : 255 }
                let t = min(1, hypot(distance > 0 ? distance / away * hypot(dx / side, dy / reach) : 0, over))
                return UInt8((255 * (1 - t * t * t * (t * (t * 6 - 15) + 10))).rounded())
            }
            var between: [UInt8] = [0, 0, 0, share(0)]
            alpha.withUnsafeMutableBytes { bytes in
                memset_pattern4(bytes.baseAddress! + (row * width + left) * 4, &between, (right - left) * 4)
            }
            for column in [0..<left, right..<width].joined() {
                let x = (CGFloat(column) + 0.5) / scale
                alpha[(row * width + column) * 4 + 3] = share(max(core.minX + corner - x, 0, x - (core.maxX - corner)))
            }
        }
        guard let data = CGDataProvider(data: Data(alpha) as CFData) else { return nil }
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        if Self.masks.count > 8 { Self.masks = [:] }
        Self.masks[key] = image
        return image
    }


}

/// The stand-in's one panel: the system's material with round corners, darkened so that white
/// words read over a white page, then what the slider adds, a hairline rim and a soft shadow.
private final class NotchStandInPanel: NSView {
    static let shadowRoom: CGFloat = 20
    private let material = NSVisualEffectView()
    private let shadowed = CALayer()
    private let outside = CAShapeLayer()
    private let over = NotchGlassHolder()
    private let wash = CALayer()
    private let smoke = CALayer()
    private var observer: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        material.material = .hudWindow
        material.state = .active
        material.blendingMode = .behindWindow
#if STUDIO_SELF_TEST
        if NotchGlass.forcesFallback { material.blendingMode = .withinWindow }
#endif
        shadowed.shadowColor = NSColor.black.cgColor
        shadowed.shadowOpacity = 0.35
        shadowed.shadowRadius = 8
        shadowed.shadowOffset = CGSize(width: 0, height: -3)
        outside.fillRule = .evenOdd
        shadowed.mask = outside
        layer?.addSublayer(shadowed)
        addSubview(material)
        over.wantsLayer = true
        wash.backgroundColor = NSColor(white: 0, alpha: 0.35).cgColor
        over.layer?.addSublayer(wash)
        smoke.borderWidth = 0.5
        smoke.borderColor = NSColor(white: 1, alpha: 0.2).cgColor
        over.layer?.addSublayer(smoke)
        addSubview(over)
        observer = NotificationCenter.default.addObserver(forName: NotchGlass.amountChanged, object: nil, queue: .main) { [weak self] _ in self?.tint() }
        tint()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func tint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        smoke.backgroundColor = NotchGlass.smoke.cgColor
        // The rim gives way with the tint.
        smoke.borderColor = NSColor(white: 1, alpha: 0.2 * (1 - 0.5 * NotchGlass.amount)).cgColor
        CATransaction.commit()
    }

    func show(_ body: NSRect, radius: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
        shadowed.frame = bounds
        shadowed.shadowPath = path
        // The shadow falls around the panel, never under its material.
        let ring = CGMutablePath()
        ring.addRect(bounds.insetBy(dx: -Self.shadowRoom, dy: -Self.shadowRoom))
        ring.addPath(path)
        outside.path = ring
        material.frame = body
        material.maskImage = NotchGlassView.mask(radius: radius)
        over.frame = body
        for layer in [wash, smoke] {
            layer.frame = over.bounds
            layer.cornerRadius = radius
        }
        CATransaction.commit()
    }
}

private final class NotchGlassPass: NSView {
    var draws: ((CGContext) -> Void)?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        if let context = NSGraphicsContext.current?.cgContext { draws?(context) }
    }
}

private final class NotchGlassHolder: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The glass and what is on it. It takes no clicks and is nothing to VoiceOver:
/// the widget's own view does both.
final class NotchGlassView: NSView {
    var module: NotchGlassModule {
        didSet {
            guard module != oldValue else { return }
            update(from: oldValue)
        }
    }

    /// How much of its size the glass has, while the notch opens. What is on it stays put.
    var growth: CGFloat = 1 { didSet { if growth != oldValue { arrange() } } }
#if STUDIO_SELF_TEST
    var isFullSize: Bool { growth == 1 && backing.frame == bounds }
    /// Anywhere else the system's glass turns white.
    var isOnWholePoints: Bool {
        let frame = convert(backing.frame, to: nil)
        return [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy { abs($0 - $0.rounded()) < 0.01 }
    }
#endif
    /// Where the whole module is while the notch opens and closes, in this view. The view itself,
    /// which takes the clicks, stays where it belongs.
    var zoomed: NSRect? { didSet { if zoomed != oldValue { arrange() } } }
    /// What is on the glass, which arrives a little after it.
    var contentViews: [NSView] { [primary, vibrant] }

    /// The piece reveals intact modules. Their material is established before the writing.
    func revealOnRow(material: CGFloat, ink: CGFloat) {
        layer?.opacity = Float(material)
        for view in [primary, vibrant, face] { view.layer?.opacity = Float(ink) }
    }

    private let backing: NSView
    private let reveal = CALayer()
    /// Under a pop-up's glass, the blur that the bar's modules share.
    private var popoverBlur: NotchGlassBlur?
    private let holder = NotchGlassHolder()
    private let shade: CALayer?
    /// The shade over the rim itself, which is only for what is all but white behind it.
    private let rimShade: CALayer?
    /// Drawn normally, and drawn plus-lighter, which is Control Center's vibrancy.
    private let primary = NotchGlassPass()
    private let vibrant = NotchGlassPass()
    private let ring = CALayer()
    private let ringEdge = CALayer()
    private let wash = CALayer()
    /// The stand-in's faint line of light along the top.
    private let shine = CALayer()
    private let shineFade = CAGradientLayer()
    /// What the slider adds: nothing at 0, nearly solid dark glass at 1, with a little of what
    /// is behind still in it.
    private let smoke = CALayer()
    /// Over the rim, which gives way as the tint grows: half as bright at 1.
    private let dimmer = CALayer()
    /// The light a module takes under the pointer.
    private let light = CALayer()
    /// A module that is one white disc is not glass: the disc and its shadow, with its glyph
    /// drawn over it.
    private let disc = CALayer()
    private let face = NotchGlassPass()
    /// A very faint shadow round a module on the bar, so that it keeps its size against a white
    /// page. Black that faint does not show over anything darker.
    private let lift = CALayer()
    private let around = CAShapeLayer()
    private let isFallback: Bool
    /// A stand-in on the notch stands on one panel, so it is only a lighter shape on that.
    private var onPanel = false
    private var observer: NSObjectProtocol?
    private var press = NotchRowSpring(value: 1)
    private var highlight = NotchRowSpring()
    private var selection = NotchRowSpring()
    private var controlLights: [NotchGlassModule.Control: NotchRowSpring] = [:]
    private var contentChange = NotchRowSpring()
    private var previousModule: NotchGlassModule?
    private var drawingModule: NotchGlassModule?
    private lazy var interactionTicker = NotchTicker { [weak self] in self?.continueInteraction($0) }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    init(_ module: NotchGlassModule) {
        self.module = module
        var usesFallback = true
        if #available(macOS 26.0, *) { usesFallback = false }
#if STUDIO_SELF_TEST
        if NotchGlass.forcesFallback { usesFallback = true }
#endif
        isFallback = usesFallback
        if #available(macOS 26.0, *), !usesFallback {
            let glass = NSGlassEffectView()
            // The material Control Center's modules use. The public style is the nearest without it.
            // Held over others, a module is thinner glass: what it covers shows through, bent.
            if glass.responds(to: NSSelectorFromString("set_variant:")) { glass.setValue(module.lifted ? 3 : 9, forKey: "_variant") }
            else { glass.style = module.lifted ? .clear : .regular }
            backing = glass
            shade = Self.makeShade(clear: module.lifted, dense: module.dense)
            rimShade = module.lifted ? nil : Self.makeRimShade()
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.state = .active
            effect.blendingMode = .behindWindow
#if STUDIO_SELF_TEST
            if NotchGlass.forcesFallback { effect.blendingMode = .withinWindow }
#endif
            backing = effect
            shade = nil
            rimShade = nil
        }
        super.init(frame: .zero)
        wantsLayer = true
        backing.wantsLayer = true
        addSubview(backing)
        holder.wantsLayer = true
        holder.layerUsesCoreImageFilters = true
        if #available(macOS 26.0, *), let glass = backing as? NSGlassEffectView {
            glass.contentView = holder
        } else {
            addSubview(holder)
            wash.borderWidth = 0.5
            wash.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
            wash.cornerCurve = .continuous
            holder.layer?.addSublayer(wash)
        }
        if let shade { holder.layer?.addSublayer(shade) }
        if let rimShade { holder.layer?.addSublayer(rimShade) }
        smoke.cornerCurve = .continuous
        holder.layer?.addSublayer(smoke)
        light.cornerCurve = .continuous
        holder.layer?.addSublayer(light)
        if isFallback {
            shine.borderWidth = 1
            shine.borderColor = NSColor(white: 1, alpha: 0.3).cgColor
            shine.cornerCurve = .continuous
            shineFade.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
            shine.mask = shineFade
            holder.layer?.addSublayer(shine)
        }
        disc.shadowColor = NSColor.black.cgColor
        disc.shadowOpacity = 0.34
        disc.shadowRadius = 6
        disc.shadowOffset = CGSize(width: 0, height: 2)
        disc.cornerCurve = .continuous
        let under = NotchGlassHolder()
        under.wantsLayer = true
        under.autoresizingMask = [.width, .height]
        addSubview(under, positioned: .below, relativeTo: backing)
        lift.shadowColor = NSColor.black.cgColor
        lift.shadowOpacity = 0.16
        lift.shadowRadius = 7
        lift.shadowOffset = CGSize(width: 0, height: 2)
        around.fillRule = .evenOdd
        lift.mask = around
        under.layer?.addSublayer(lift)
        under.layer?.addSublayer(disc)
        face.wantsLayer = true
        addSubview(face)
        face.draws = { [unowned self] in self.draw(in: $0, vibrant: false, discOnly: true) }
        for pass in [primary, vibrant] {
            pass.wantsLayer = true
            holder.addSubview(pass)
        }
        vibrant.layer?.compositingFilter = "plusL"
        primary.draws = { [unowned self] in self.draw(in: $0, vibrant: false) }
        vibrant.draws = { [unowned self] in self.draw(in: $0, vibrant: true) }
        dimmer.borderWidth = 1.5
        dimmer.cornerCurve = .continuous
        layer?.addSublayer(dimmer)
        ring.borderWidth = 2
        ring.cornerCurve = .continuous
        ring.zPosition = 1
        layer?.addSublayer(ring)
        ringEdge.borderWidth = 0.5
        ringEdge.borderColor = NotchGlass.selectionEdge.cgColor
        ringEdge.cornerCurve = .continuous
        ring.addSublayer(ringEdge)
        observer = NotificationCenter.default.addObserver(forName: NotchGlass.amountChanged, object: nil, queue: .main) { [weak self] _ in self?.apply() }
        update(from: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        interactionTicker.stop()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            interactionTicker.stop()
            return
        }
        if isFallback {
            var above = superview
            while let view = above, !(view is NotchPiecesView) { above = view.superview }
            // With less transparency there is no panel, and the material is solid by itself.
            onPanel = above != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            apply()
        }
        if replacePopoverGlass() { fadeInContent() }
        // A pop-up may make its own glass only as it opens.
        DispatchQueue.main.async { [weak self] in self?.replacePopoverGlass() }
    }

    /// The last word before anything is drawn, so that a pop-up's own glass never shows first.
    override func viewWillDraw() {
        super.viewWillDraw()
        replacePopoverGlass()
    }

    /// A pop-up is there at once, as finished glass, and only what is written on it fades in.
    private func fadeInContent() {
        NotchPopoverMotion.contentArrives(beside: self)
    }

    /// A pop-up brings flat glass of its own, over which a module would show only gray. There
    /// the module is the glass, as on the bar, and the system's is hidden.
    @discardableResult private func replacePopoverGlass() -> Bool {
        guard #available(macOS 26.0, *), !isFallback, let window else { return false }
        var above = superview
        while let view = above, NSStringFromClass(type(of: view)) != "NSPopoverFrame" { above = view.superview }
        guard let frame = above else { return false }
        if popoverBlur == nil, let blur = NotchGlassBlur(reach: 0, rounding: module.radius ?? NotchGlass.radius) {
            addSubview(blur, positioned: .below, relativeTo: backing)
            popoverBlur = blur
            arrange()
        }
        for case let system as NSGlassEffectView in frame.subviews where !isDescendant(of: system) { system.isHidden = true }
        Self.keepActive(window)
        return true
    }

    /// As NotchGlassPanel says of the bar, said of the windows pop-ups open in.
    private static var popoversLookActive = false
    private static func keepActive(_ window: NSWindow) {
        let selector = NSSelectorFromString("_hasActiveAppearanceIgnoringKeyFocus")
        guard !popoversLookActive, NSStringFromClass(type(of: window)) == "_NSPopoverWindow", window.responds(to: selector),
              let inherited = class_getMethodImplementation(type(of: window), selector) else { return }
        popoversLookActive = true
        typealias Answer = @convention(c) (AnyObject, Selector) -> Bool
        let ask = unsafeBitCast(inherited, to: Answer.self)
        let answer: @convention(block) (AnyObject) -> Bool = { NotchGlass.isOn || ask($0, selector) }
        class_addMethod(type(of: window), selector, imp_implementationWithBlock(answer), "B@:")
    }

    /// Glass is left as it is up to a gray of about 100. Above that it is compressed, never
    /// clamped: each step of what is behind still adds about a fifth of a step, up to about 130
    /// over pure white. White words hold up, lines of text behind show as soft darker bands, and
    /// a white page does not turn to gray plastic. Dark backgrounds look exactly as in Control
    /// Center. Less transparency or more contrast gets it darker and as solid as can be.
    /// A pop-up's knee comes sooner and ends at about 111 over a white page, where its small words
    /// still read. A transform on anything around it breaks it into a grey slab, so glass is only
    /// ever faded and moved by its frame.
    private static func makeShade(clear: Bool, dense: Bool) -> CALayer {
        let workspace = NSWorkspace.shared
        let solid = workspace.accessibilityDisplayShouldReduceTransparency || workspace.accessibilityDisplayShouldIncreaseContrast
        let factory = NSSelectorFromString("filterWithType:")
        if let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type,
           let filters = NSClassFromString("CAFilter") as? NSObject.Type, filters.responds(to: factory),
           let curve = filters.perform(factory, with: "luminanceCurveMap")?.takeUnretainedValue() as? NSObject {
            // How much of the light is let through, from black to white, as a curve with four points.
            // Hues stay as they are. What is over one lets all through, which keeps the dark half
            // untouched. When solid, clear glass passes on a pure white that the bar's glass never
            // does, so its curve must not fall as steeply or it would turn black.
            curve.setValue(!solid ? (dense ? [1.0, 1.58, 0.104, 0.84] : [1.0, 1.42, 0.3, 0.74]) : clear ? [1.0, 1.0, 0.55, 0.33] : [1.0, 1.0, 0.58, 0.06], forKey: "inputValues")
            curve.setValue(1.0, forKey: "inputAmount")
            let layer = backdrop.init()
            layer.filters = [curve]
            layer.compositingFilter = "multiplyBlendMode"
            layer.masksToBounds = true
            layer.cornerCurve = .continuous
            return layer
        }
        let layer = CALayer()
        layer.backgroundColor = NSColor(white: solid ? 0.41 : dense ? 0.44 : 0.57, alpha: 1).cgColor
        layer.compositingFilter = "darkenBlendMode"
        layer.cornerCurve = .continuous
        return layer
    }

    /// Over a white page the rim would be a solid white band, which reads as a drawn border.
    /// This quiets it there, the more the whiter, and leaves it as it is over darker things.
    private static func makeRimShade() -> CALayer? {
        let factory = NSSelectorFromString("filterWithType:")
        guard let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type,
              let filters = NSClassFromString("CAFilter") as? NSObject.Type, filters.responds(to: factory) else { return nil }
        // Leaves the rim alone over anything darker and pulls it down only over near white: the rim
        // light is added on top of this, so anything gentler does not show.
        guard let curve = filters.perform(factory, with: "luminanceCurveMap")?.takeUnretainedValue() as? NSObject else { return nil }
        curve.setValue([1.0, 1.2, 1.2, 0.3], forKey: "inputValues")
        curve.setValue(1.0, forKey: "inputAmount")
        let layer = backdrop.init()
        layer.filters = [curve]
        layer.compositingFilter = "multiplyBlendMode"
        let ring = CALayer()
        ring.borderWidth = 1
        ring.borderColor = NSColor.black.cgColor
        ring.cornerCurve = .continuous
        layer.mask = ring
        return layer
    }

    /// A module that is one white disc from edge to edge.
    private func isWhiteDisc(_ module: NotchGlassModule) -> Bool {
        guard module.on, !module.countdown, bounds.width == bounds.height else { return false }
        if case .button = module.content { return true }
        if case .capsule = module.content { return true }
        return false
    }

    private var radius: CGFloat { min(module.radius ?? NotchGlass.radius, bounds.height / 2, bounds.width / 2) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        arrange()
    }

    /// The system's glass turns white for as long as its size or place is not in whole points.
    private func wholePoints(_ rect: NSRect) -> NSRect {
        let inWindow = convert(rect, to: nil)
        let left = inWindow.minX.rounded(), foot = inWindow.minY.rounded()
        return convert(NSRect(x: left, y: foot, width: max(1, inWindow.maxX.rounded() - left), height: max(1, inWindow.maxY.rounded() - foot)), from: nil)
    }

    private func arrange() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        popoverBlur?.cover(bounds, below: bounds.maxY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // On whole pixels, or the shade behind the words drops out.
        let whole = zoomed.map(wholePoints) ?? bounds
        let scale = whole.width / bounds.width
        let shrink = 1 - growth * press.value
        let inset = NSSize(width: NotchGlass.aligned(whole.width * shrink / 2, in: self),
                           height: NotchGlass.aligned(whole.height * shrink / 2, in: self))
        let body = whole.insetBy(dx: inset.width, dy: inset.height)
        let radius = min(self.radius * scale, body.height / 2, body.width / 2)
        let own = NSRect(origin: .zero, size: body.size)
        // Keep the native filter at its established size. Resizing it under the pointer can
        // briefly replace the material with white. The reveal gives the module its smaller edge.
        let material = isFallback ? body : whole
        let materialBounds = NSRect(origin: .zero, size: material.size)
        backing.frame = material
        if !isFallback, body != whole {
            reveal.backgroundColor = NSColor.black.cgColor
            reveal.cornerCurve = .continuous
            reveal.cornerRadius = radius
            reveal.frame = body
            backing.layer?.mask = reveal
        } else { backing.layer?.mask = nil }
        // Real glass keeps its holder inside itself; the fallback has it beside.
        holder.frame = holder.superview === self ? material : materialBounds
        // What is written on it is drawn once, at its own size, and only shown smaller.
        for pass in [primary, vibrant] {
            pass.frame = NSRect(x: whole.minX - material.minX, y: whole.minY - material.minY, width: bounds.width, height: bounds.height)
            pass.layer?.transform = zoomed == nil ? CATransform3DIdentity : CATransform3DMakeScale(scale, whole.height / bounds.height, 1)
        }
        // Just inside the rim, which keeps its light.
        let materialRadius = min(self.radius * scale, material.height / 2, material.width / 2)
        shade?.frame = materialBounds.insetBy(dx: 1, dy: 1)
        shade?.cornerRadius = max(0, materialRadius - 1)
        rimShade?.frame = materialBounds
        rimShade?.mask?.frame = materialBounds
        rimShade?.mask?.cornerRadius = materialRadius
        dimmer.frame = body
        dimmer.cornerRadius = radius
        let discAmount = previousModule.map {
            NotchSpring.mix(isWhiteDisc($0) ? 1 : 0, isWhiteDisc(module) ? 1 : 0, contentBlend)
        } ?? (isWhiteDisc(module) ? 1 : 0)
        dimmer.isHidden = discAmount == 1 || onPanel
        ring.frame = body.insetBy(dx: -4, dy: -4)
        ring.cornerRadius = radius + 4
        ringEdge.frame = ring.bounds.insetBy(dx: -0.5, dy: -0.5)
        ringEdge.cornerRadius = radius + 4.5
        wash.frame = own
        wash.cornerRadius = radius
        shine.frame = own
        shine.cornerRadius = radius
        shineFade.frame = shine.bounds
        // Gone before the sides turn straight.
        shineFade.endPoint = CGPoint(x: 0.5, y: min(1, radius / max(1, own.height) * 0.7))
        shineFade.startPoint = CGPoint(x: 0.5, y: 0)
        smoke.frame = materialBounds.insetBy(dx: 1, dy: 1)
        smoke.cornerRadius = max(0, materialRadius - 1)
        light.frame = smoke.frame
        light.cornerRadius = smoke.cornerRadius
        let isDisc = discAmount == 1
        backing.isHidden = isDisc || onPanel
        // The panel has the slider's dark, and its modules stay lighter than it.
        smoke.isHidden = onPanel
        shine.isHidden = onPanel
        if holder.superview === self { holder.isHidden = isDisc }
        disc.isHidden = discAmount == 0
        disc.opacity = Float(discAmount)
        face.isHidden = discAmount == 0
        lift.isHidden = isDisc || onPanel || popoverBlur != nil || module.dense
        lift.frame = body
        let shape = CGPath(roundedRect: own, cornerWidth: radius, cornerHeight: radius, transform: nil)
        lift.shadowPath = shape
        // Only round the glass: under it the shadow would darken what the glass shows.
        let ringed = CGMutablePath()
        ringed.addRect(own.insetBy(dx: -24, dy: -24))
        ringed.addPath(shape)
        around.path = ringed
        disc.frame = body
        disc.cornerRadius = radius
        disc.shadowPath = CGPath(roundedRect: own, cornerWidth: radius, cornerHeight: radius, transform: nil)
        // Under the pointer a white circle can only get darker.
        disc.backgroundColor = NSColor(white: 1 - 0.12 * highlight.value, alpha: 1).cgColor
        // Drawn full size into the disc's frame, so the glyph grows with it.
        face.frame = body
        face.bounds = NSRect(origin: .zero, size: bounds.size)
        if #available(macOS 26.0, *), let glass = backing as? NSGlassEffectView {
            glass.cornerRadius = materialRadius
        } else if let effect = backing as? NSVisualEffectView {
            effect.maskImage = Self.mask(radius: radius)
        }
        CATransaction.commit()
        guard zoomed == nil else { return }
        primary.needsDisplay = true
        vibrant.needsDisplay = true
        face.needsDisplay = true
    }

    fileprivate static func mask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    private var contentBlend: CGFloat { NotchRowPath.phase(contentChange.value, from: 0, to: 1) }

    private func update(from old: NotchGlassModule?) {
        let animates = old != nil && window != nil
        let hover: CGFloat = module.lit == nil ? (module.pressed ? 1 : module.hovered ? 0.64 : 0) : 0
        let chosen: CGFloat = module.selected ? 1 : 0
        let reduced = NotchMotion.reduces
        let size: CGFloat = module.pressed && !reduced ? 0.96 : 1
        if animates {
            press.aim(at: size, spring: module.pressed ? NotchMotion.press : NotchMotion.release,
                      duration: module.pressed ? 0.13 : 0.30)
            highlight.aim(at: hover, spring: NotchMotion.hover, duration: 0.24)
            selection.aim(at: chosen, spring: NotchMotion.hover, duration: 0.24)
        } else {
            press.finish(at: size)
            highlight.finish(at: hover)
            selection.finish(at: chosen)
        }
        for control in [NotchGlassModule.Control.previous, .playPause, .next] {
            let target: CGFloat = module.lit == control ? (module.pressed ? 1 : 0.56) : 0
            var light = controlLights[control] ?? NotchRowSpring()
            if animates { light.aim(at: target, spring: NotchMotion.hover, duration: 0.24) }
            else { light.finish(at: target) }
            controlLights[control] = light
        }
        if animates, let old, shouldCrossfade(old) {
            if previousModule == module {
                contentChange.reverse()
            } else {
                contentChange.finish(at: 0)
                contentChange.aim(at: 1, spring: NotchMotion.change, duration: reduced ? NotchMotion.fade : 0.25)
            }
            previousModule = old
        }
        apply()
        if interactionIsMoving { interactionTicker.start(for: self) }
    }

    private func shouldCrossfade(_ old: NotchGlassModule) -> Bool {
        if old.on != module.on || old.disabled != module.disabled { return true }
        switch (old.content, module.content) {
        case (.slider, .slider), (.gauges, .gauges), (.files, .files), (.plain, .plain):
            return false
        case let (.capsule(a, at, ast, ap), .capsule(b, bt, bst, bp)):
            return a != b || at != bt || ast != bst || (ap == nil) != (bp == nil)
        default:
            return old.content != module.content
        }
    }

    private var interactionIsMoving: Bool {
        press.isMoving || highlight.isMoving || selection.isMoving || contentChange.isMoving
            || controlLights.values.contains(where: \.isMoving)
    }

    private func continueInteraction(_ time: CFTimeInterval) {
        let wasSize = press.value
        let wasChanging = contentChange.isMoving
        press.step(time)
        highlight.step(time)
        selection.step(time)
        contentChange.step(time)
        if !contentChange.isMoving { previousModule = nil }
        for key in Array(controlLights.keys) { controlLights[key]?.step(time) }
        updateLight()
        if wasSize != press.value || wasChanging { arrange() }
        else if !transport.isEmpty {
            primary.needsDisplay = true
            vibrant.needsDisplay = true
        }
        if !interactionIsMoving { interactionTicker.stop() }
    }

    private func updateLight() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.opacity = Float(selection.value)
        light.opacity = Float(highlight.value)
        disc.backgroundColor = NSColor(white: 1 - 0.12 * highlight.value, alpha: 1).cgColor
        CATransaction.commit()
    }

    private func apply() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.borderColor = NotchGlass.selection.cgColor
        // Never quite clear, so white words hold up over a white page.
        wash.backgroundColor = NSColor(white: onPanel ? 1 : 0, alpha: onPanel ? 0.09 : 0.4).cgColor
        smoke.backgroundColor = NotchGlass.smoke.cgColor
        dimmer.borderColor = NSColor(white: 0, alpha: 0.5 * NotchGlass.amount).cgColor
        light.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor
        CATransaction.commit()
        updateLight()
        arrange()
    }

    // MARK: Where the controls of a song are

    private static func endSizes(sun: Bool) -> (low: CGFloat, high: CGFloat) {
        sun ? (11.5 * 1.03, 11.5 * 1.03) : (11.5 * 1.04, 11.5 * 1.04)
    }

    /// Where the symbol at the far end is centered. A larger speaker grows toward the track, so
    /// that its right edge stays where it was.
    private static func highCenter(width: CGFloat, high: String, sun: Bool) -> CGFloat {
        guard !sun, let was = made(high, 11.5, .semibold, .white)?.1.width,
              let now = made(high, endSizes(sun: sun).high, .semibold, .white)?.1.width else { return width - 24 }
        return width - 24 + (was + 0.5 - now) / 2
    }

    /// From where to where a slider's track runs: as far from its symbols as Control Center's.
    static func track(width: CGFloat, low: String, high: String) -> (from: CGFloat, to: CGFloat) {
        func ink(_ name: String) -> CGFloat { made(name, 11.5, .semibold, .white)?.1.width ?? 13 }
        let sun = low.hasPrefix("sun")
        let highCenter = highCenter(width: width, high: high, sun: sun)
        let highInk = made(high, sun ? 11.5 : endSizes(sun: sun).high, .semibold, .white)?.1.width ?? 13
        // The sun is smaller than the speaker, and Display's track starts nearer to it.
        return (16.5 + ink(low) + (sun ? 5 : 8.5), highCenter - highInk / 2 - 6.5)
    }

    /// Three controls at four columns, play alone at three, and none below that. Judged on the
    /// grid width, so nothing changes while a module grows into place.
    private var transport: [(NotchGlassModule.Control, CGFloat)] {
        let grid = NotchGlass.snap(bounds.width)
        guard case .media = module.content, grid >= NotchGlass.span(3) else { return [] }
        if grid >= NotchGlass.span(4) {
            return [(.previous, bounds.width - 99), (.playPause, bounds.width - 62.5), (.next, bounds.width - 26)]
        }
        return [(.playPause, bounds.width - 30)]
    }

    /// The control under a point in the widget's own view.
    func control(at point: NSPoint) -> NotchGlassModule.Control? {
        let x = convert(point, from: superview).x
        guard let nearest = transport.min(by: { abs($0.1 - x) < abs($1.1 - x) }), abs(nearest.1 - x) <= 18 else { return nil }
        return nearest.0
    }

    // MARK: Drawing

    /// Words are white laid over the glass, and then a little more added to its light. Over dark
    /// they are as strong as Control Center's, and the brighter the glass the whiter they get.
    private enum Words {
        /// Titles and values: 0.85 over black, white over bright glass.
        case primary
        /// Second lines: 0.64 over black, and over bright glass still a step below the titles,
        /// about 88% of theirs above the glass.
        case secondary
        /// What a paused song says under its title, and its controls: the same light added to
        /// whatever is behind, as Control Center's.
        case paused
        var alpha: (over: CGFloat, added: CGFloat) {
            switch self {
            case .primary: return (0.7, 0.13)
            case .secondary: return (0.4, 0.225)
            case .paused: return (0, 0.31)
            }
        }
    }
    private func words(_ context: CGContext, _ string: String, _ font: NSFont, _ kind: Words, vibrant: Bool,
                       x: CGFloat, baseline: CGFloat, width: CGFloat, centered: Bool = false) {
        text(context, string, font, white(vibrant ? kind.alpha.added : kind.alpha.over), x: x, baseline: baseline, width: width, centered: centered)
    }
    private func white(_ alpha: CGFloat) -> NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha) }
    private var inkModule: NotchGlassModule { drawingModule ?? module }
    private var imageAlpha: CGFloat { inkModule.disabled ? 0.35 : 1 }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func draw(in context: CGContext, vibrant: Bool, discOnly: Bool = false) {
        func pass(_ state: NotchGlassModule, opacity: CGFloat) {
            guard opacity > 0, isWhiteDisc(state) == discOnly else { return }
            context.saveGState()
            context.setAlpha(opacity * (state.disabled ? 0.35 : 1))
            if opacity < 1 { context.beginTransparencyLayer(auxiliaryInfo: nil) }
            drawingModule = state
            drawInk(in: context, vibrant: vibrant)
            drawingModule = nil
            if opacity < 1 { context.endTransparencyLayer() }
            context.restoreGState()
        }
        if let previousModule { pass(previousModule, opacity: 1 - contentBlend) }
        pass(module, opacity: previousModule == nil ? 1 : contentBlend)
    }

    private func drawInk(in context: CGContext, vibrant: Bool) {
        let w = bounds.width, h = bounds.height, middle = CGPoint(x: w / 2, y: h / 2)
        // Too narrow for words.
        let isCircle = w < 100
        switch inkModule.content {
        case let .button(glyph):
            circleModule(glyph, value: "", vibrant: vibrant)
        case let .capsule(glyph, title, status, progress):
            if isCircle, inkModule.countdown, let progress {
                // The ring stands a clear 5 inside the rim, and the time well inside the ring.
                let radius = min(w, h) / 2 - 7.25
                if !vibrant { ringArc(context, at: middle, radius: radius, value: progress, line: 2.5) }
                let fits = Self.width(title, NotchGlass.ringFont) <= radius * 2 - 8
                words(context, title, fits ? NotchGlass.ringFont : .monospacedDigitSystemFont(ofSize: 10, weight: .semibold), .primary, vibrant: vibrant,
                      x: 4, baseline: h / 2 + (fits ? 4.75 : 4), width: w - 8, centered: true)
                return
            }
            if isCircle, let progress, !inkModule.countdown {
                gauge(context, value: title, label: Self.gaugeLabel(glyph.symbol, name: status), progress: progress,
                      at: w / 2, color: inkModule.tint ?? .white, vibrant: vibrant)
                return
            }
            if isCircle {
                // A circle holds a sign, and under it a number but never a word.
                let number = title.contains(where: \.isNumber) && Self.width(title, NotchGlass.valueFont) <= w - 14
                circleModule(glyph, value: number ? title : "", vibrant: vibrant)
                return
            }
            let center = CGPoint(x: 32, y: h / 2)
            if !vibrant {
                // A ring takes the disc's place, never both.
                if let progress {
                    ringArc(context, at: center, radius: 16.25, value: progress, line: 3.5)
                    symbol(glyph, at: center, size: 13, color: inkModule.tint ?? .white)
                } else {
                    iconCircle(glyph, at: center)
                }
            }
            lines(context, title, status, x: 56, width: w - 64, vibrant: vibrant)
        case let .label(title, status):
            if status.isEmpty {
                if let fill = inkModule.fill, !isCircle {
                    // The words stay white; a dot before them says the color.
                    let width = min(Self.width(title, NotchGlass.titleFont), w - 14 - NotchGlass.dot)
                    let left = (w - NotchGlass.dot - width) / 2
                    if !vibrant {
                        NotchGlass.onGlass(fill).setFill()
                        NSBezierPath(ovalIn: NSRect(x: left, y: h / 2 - 3.5, width: 7, height: 7)).fill()
                    }
                    words(context, title, NotchGlass.titleFont, .primary, vibrant: vibrant, x: left + NotchGlass.dot, baseline: h / 2 + 4.25, width: width)
                } else {
                    if let fill = inkModule.fill, !vibrant { tint(fill, NSBezierPath(ovalIn: bounds)) }
                    words(context, title, NotchGlass.titleFont, .primary, vibrant: vibrant, x: 7, baseline: h / 2 + 4.25, width: w - 14, centered: true)
                }
            } else if isCircle {
                words(context, title, NotchGlass.timeFont, .primary, vibrant: vibrant, x: 4, baseline: h / 2 + 5.5, width: w - 8, centered: true)
            } else {
                words(context, title, NotchGlass.timeFont, .primary, vibrant: vibrant, x: 8, baseline: h / 2 + 0.5, width: w - 16, centered: true)
                words(context, status, NotchGlass.statusFont, .secondary, vibrant: vibrant, x: 8, baseline: h / 2 + 15, width: w - 16, centered: true)
            }
        case let .media(art, title, artist, playing):
            if isCircle {
                if !vibrant { artwork(context, art, NSRect(x: middle.x - 20, y: middle.y - 20, width: 40, height: 40)) }
                return
            }
            let transport = self.transport
            if !vibrant { artwork(context, art, NSRect(x: 12, y: (h - 40) / 2, width: 40, height: 40)) }
            let room = (transport.first.map { $0.1 - 14 } ?? w - 12) - 60
            if artist.isEmpty {
                words(context, title, NotchGlass.titleFont, .primary, vibrant: vibrant, x: 60, baseline: h / 2 + 4.25, width: room)
            } else {
                words(context, title, NotchGlass.titleFont, .primary, vibrant: vibrant, x: 60, baseline: h / 2 - 4, width: room)
                words(context, artist, NotchGlass.statusFont, playing ? .secondary : .paused, vibrant: vibrant, x: 60, baseline: h / 2 + 11.5, width: room)
            }
            for (control, x) in transport {
                let icon: (NotchGlass.Glyph, CGFloat, NSFont.Weight)
                switch control {
                case .previous: icon = Self.icon("backward.fill", 12.5, .medium)
                case .playPause: icon = Self.icon(playing ? "pause.fill" : "play.fill", 17.85, .semibold)
                case .next: icon = Self.icon("forward.fill", 12.5, .medium)
                }
                let at = CGPoint(x: x, y: h / 2)
                let glow = controlLights[control]?.value ?? 0
                if !vibrant, glow > 0 {
                    white(0.32 * glow).setFill()
                    NSBezierPath(ovalIn: NSRect(x: at.x - 15, y: at.y - 15, width: 30, height: 30)).fill()
                }
                if vibrant {
                    if !playing { symbol(icon, at: at, color: white(sqrt(Words.paused.alpha.added * (1 - glow)))) }
                } else {
                    let normal: CGFloat = playing ? 0.9 : 0
                    let opacity = NotchSpring.mix(normal, 1, glow)
                    if opacity > 0 { symbol(icon, at: at, color: white(sqrt(opacity))) }
                }
            }
        case let .slider(title, value, low, high):
            slider(context, title, CGFloat(min(1, max(0, value.isFinite ? value : 0))), low, high, vibrant: vibrant)
        case let .gauges(list):
            gauges(context, list, vibrant: vibrant)
        case let .files(thumbnails, title, status):
            if isCircle {
                if !vibrant { sheets(context, thumbnails, x: middle.x - (13.5 + CGFloat(min(thumbnails.count, 3) - 1) * 4) * 0.9, step: 8 * 0.9, scale: 0.9) }
                return
            }
            if !vibrant { sheets(context, thumbnails, x: 16, step: 10) }
            let x = 16 + CGFloat(max(0, min(thumbnails.count, 3) - 1)) * 10 + 27 + 10
            lines(context, title, status, x: x, width: w - x - 10, vibrant: vibrant)
        case let .tag(name, detail):
            let length = (name.isEmpty ? 0 : Self.width(name, NotchGlass.titleFont))
                + (detail.isEmpty ? 0 : min(300, Self.width(detail, NotchGlass.statusFont))) + (name.isEmpty || detail.isEmpty ? 0 : 6)
            var x = max(12, (w - length) / 2)
            if !name.isEmpty {
                let width = Self.width(name, NotchGlass.titleFont)
                words(context, name, NotchGlass.titleFont, .primary, vibrant: vibrant, x: x, baseline: h / 2 + 4, width: width + 1)
                x += width + 6
            }
            if !detail.isEmpty { words(context, detail, NotchGlass.statusFont, .secondary, vibrant: vibrant, x: x, baseline: h / 2 + 4, width: w - x - 10) }
        case .plain:
            break
        }
    }

    /// The whole module is the button.
    private func circleModule(_ glyph: NotchGlass.Glyph, value: String, vibrant: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let w = bounds.width, h = bounds.height
        // Words on a white disc are dark ink, with nothing added.
        if !value.isEmpty, !inkModule.on { words(context, value, NotchGlass.valueFont, .primary, vibrant: vibrant, x: 4, baseline: h / 2 + 17, width: w - 8, centered: true) }
        guard !vibrant else { return }
        let side = min(w, h)
        let circle = NSRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)
        var ink = inkModule.tint ?? .white
        if inkModule.on {
            // A white disc is a layer of its own. In a module that is not square, it is drawn here.
            if !isWhiteDisc(inkModule) {
                NSColor(white: 1 - 0.12 * highlight.value, alpha: 1).setFill()
                NSBezierPath(ovalIn: circle).fill()
            }
            ink = inkModule.tint ?? .black
        } else if let fill = inkModule.fill {
            // A color of the user's own is not "on": it tints the glass, as behind words.
            tint(fill, NSBezierPath(ovalIn: bounds))
            ink = .white
        }
        if value.isEmpty {
            let fit = Self.lone(glyph.symbol)
            symbol(glyph, at: CGPoint(x: w / 2, y: h / 2), size: fit.size, weight: fit.weight, color: ink)
        } else {
            symbol(glyph, at: CGPoint(x: w / 2, y: h / 2 - 7), size: 15, color: ink)
            if inkModule.on { text(context, value, NotchGlass.valueFont, .black, x: 4, baseline: h / 2 + 17, width: w - 8, centered: true) }
        }
    }

    /// The point size and weight at which a symbol alone in a circle looks as large and as heavy
    /// as Control Center's own: its longer side 23 to 27 points and its area like a 22 point
    /// square's, with strokes about 2.5 points.
    private static func lone(_ name: String) -> (size: CGFloat, weight: NSFont.Weight) {
        // Outline symbols whose strokes are thin at the usual weight.
        let weight: NSFont.Weight = ["arrow.up.arrow.down", "arrow.left.arrow.right", "airdrop", "cup.and.saucer", "thermometer.medium"].contains(name) ? .bold : .semibold
        // These two are drawn as Control Center itself draws them.
        guard !["appearance.darkmode.inverse", "circle.lefthalf.filled", "rectangle.on.rectangle"].contains(name),
              let ink = made(name, 17, weight, .white)?.1, ink.width > 0, ink.height > 0 else { return (17, weight) }
        let longer = max(ink.width, ink.height)
        return (17 * min(27 / longer, max(23 / longer, 22.5 / (ink.width * ink.height).squareRoot())), weight)
    }

    /// The soft tint of a color of the user's own, out to the rim.
    private func tint(_ color: NSColor, _ shape: NSBezierPath) {
        color.withAlphaComponent(0.3).setFill()
        shape.fill()
    }

    private func iconCircle(_ glyph: NotchGlass.Glyph, at center: CGPoint) {
        let circle = NSRect(x: center.x - 18, y: center.y - 18, width: 36, height: 36)
        var ink = inkModule.tint ?? .white
        if inkModule.on {
            NSColor.white.setFill()
            ink = inkModule.tint ?? NotchGlass.accentOnWhite
        } else if let fill = inkModule.fill {
            // Here the color is the small disc's.
            fill.setFill()
            ink = NotchGlass.luminance(fill) > 0.55 ? NSColor(white: 0.05, alpha: 1) : .white
        } else {
            white(0.25).setFill()
        }
        NSBezierPath(ovalIn: circle).fill()
        symbol(glyph, at: center, size: 13.5, color: ink)
    }

    private func ringArc(_ context: CGContext, at center: CGPoint, radius: CGFloat, value: Double, line: CGFloat) {
        context.setLineWidth(line)
        context.setLineCap(.round)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.2))
        context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        let amount = CGFloat(min(1, max(0, value.isFinite ? value : 0)))
        guard amount > 0.004 else { return }
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.addArc(center: center, radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * amount, clockwise: false)
        context.strokePath()
    }

    private func gauges(_ context: CGContext, _ list: [NotchReadout.Gauge], vibrant: Bool) {
        let w = bounds.width
        // Alone in a circle it is the same ring and number as in a row of them.
        let shown = w < 100 ? Array(list.prefix(1)) : list
        let inset: CGFloat = w < 100 ? 4 : 14
        let each = (w - inset * 2) / CGFloat(max(1, shown.count))
        for (index, item) in shown.enumerated() {
            gauge(context, value: item.value, label: Self.gaugeLabel(item.symbol, name: item.name), progress: item.progress,
                  at: inset + each * (CGFloat(index) + 0.5), color: .white, vibrant: vibrant)
        }
    }

    /// The system's circular gauge, as on the Lock Screen and the watch: a ring open at the foot,
    /// the number in the middle and what it measures in the gap.
    private func gauge(_ context: CGContext, value: String, label: String, progress: Double, at x: CGFloat, color: NSColor, vibrant: Bool) {
        // A point and a half down, so that the ring and its label together look centered.
        let center = CGPoint(x: x, y: bounds.height / 2 + 1.5), radius: CGFloat = 21.5
        if !vibrant {
            context.setLineWidth(5)
            context.setLineCap(.round)
            func arc(_ share: CGFloat, _ ink: NSColor) {
                context.setStrokeColor(ink.cgColor)
                context.addArc(center: center, radius: radius, startAngle: .pi * 0.75, endAngle: .pi * (0.75 + 1.5 * share), clockwise: false)
                context.strokePath()
            }
            arc(1, white(0.25))
            let amount = CGFloat(min(1, max(0, progress.isFinite ? progress : 0)))
            if amount > 0.004 { arc(amount, color.withAlphaComponent(color.alphaComponent * imageAlpha)) }
        }
        var font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        if Self.width(value, font) > 32 { font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold) }
        words(context, value, font, .primary, vibrant: vibrant, x: x - 19, baseline: center.y + font.capHeight / 2, width: 38, centered: true)
        words(context, label, .systemFont(ofSize: 8, weight: .semibold), .secondary, vibrant: vibrant, x: x - 14, baseline: center.y + 20, width: 28, centered: true)
    }

    /// A few capitals for the gap in a gauge.
    private static func gaugeLabel(_ symbol: String, name: String) -> String {
        for (start, label) in [("cpu", "CPU"), ("memorychip", "MEM"), ("display", "GPU"), ("thermometer", "TEMP"),
                               ("speaker", "VOL"), ("cup", "TIME"), ("timer", "TIME")] where symbol.hasPrefix(start) {
            return label
        }
        return String(name.prefix(4)).uppercased()
    }

    /// The files as a little fan of sheets. Where one lies on another a thin gap is cut between
    /// them, so that they stay apart with no shadow on the glass.
    private func sheets(_ context: CGContext, _ thumbnails: [NSImage], x: CGFloat, step: CGFloat, scale side: CGFloat = 1) {
        let tilt: [CGFloat] = [-9, 4, -2]
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for (index, image) in thumbnails.suffix(3).enumerated() {
            let rect = NSRect(x: x + CGFloat(index) * step, y: bounds.height / 2 - 17 * side, width: 27 * side, height: 34 * side)
            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: tilt[index % 3] * .pi / 180)
            context.translateBy(x: -rect.midX, y: -rect.midY)
            if index > 0 {
                context.setBlendMode(.destinationOut)
                NSColor.black.setFill()
                // With a little more above, or a corner of one behind sticks out over it.
                var gap = rect.insetBy(dx: -1, dy: -1)
                gap.origin.y -= 4 * side
                gap.size.height += 4 * side
                NSBezierPath(roundedRect: gap, xRadius: 5 * side, yRadius: 5 * side).fill()
                context.setBlendMode(.normal)
            }
            NSBezierPath(roundedRect: rect, xRadius: 4 * side, yRadius: 4 * side).addClip()
            let size = image.size
            if size.width > 0, size.height > 0 {
                let scale = max(rect.width / size.width, rect.height / size.height)
                let fitted = NSRect(x: rect.midX - size.width * scale / 2, y: rect.midY - size.height * scale / 2, width: size.width * scale, height: size.height * scale)
                image.draw(in: fitted, from: .zero, operation: .sourceOver, fraction: imageAlpha, respectFlipped: true, hints: nil)
            }
            context.restoreGState()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func artwork(_ context: CGContext, _ image: NSImage?, _ rect: NSRect) {
        context.saveGState()
        defer { context.restoreGState() }
        NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).addClip()
        if let image, image.size.width > 0, image.size.height > 0 {
            let scale = max(rect.width / image.size.width, rect.height / image.size.height)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                       from: .zero, operation: .sourceOver, fraction: imageAlpha, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            white(0.25).setFill()
            rect.fill()
            symbol(Self.icon("music.note", 16, .semibold), at: CGPoint(x: rect.midX, y: rect.midY), color: .white)
        }
    }

    /// The value and what it is, centered as Control Center does, with a long title on two lines.
    private func lines(_ context: CGContext, _ title: String, _ status: String, x: CGFloat, width: CGFloat, vibrant: Bool) {
        let mid = bounds.height / 2
        var titles = [title]
        if Self.width(title, NotchGlass.titleFont) > width {
            let words = title.split(separator: " ").map(String.init)
            var first = words.first ?? title, next = 1
            while next < words.count - 1, Self.width(first + " " + words[next], NotchGlass.titleFont) <= width {
                first += " " + words[next]
                next += 1
            }
            // Only when both halves fit; one cut line reads better than two.
            if next < words.count {
                let rest = words[next...].joined(separator: " ")
                if Self.width(first, NotchGlass.titleFont) <= width, Self.width(rest, NotchGlass.titleFont) <= width { titles = [first, rest] }
            }
        }
        let first = status.isEmpty ? mid + 4.25 - CGFloat(titles.count - 1) * 7 : titles.count == 1 ? mid - 3.5 : mid - 10
        for (index, line) in titles.enumerated() {
            words(context, line, NotchGlass.titleFont, .primary, vibrant: vibrant, x: x, baseline: first + CGFloat(index) * 15, width: width)
        }
        if !status.isEmpty {
            words(context, status, NotchGlass.statusFont, .secondary, vibrant: vibrant, x: x, baseline: titles.count == 1 ? mid + 12.5 : first + 29, width: width)
        }
    }

    private func slider(_ context: CGContext, _ title: String, _ value: CGFloat, _ low: String, _ high: String, vibrant: Bool) {
        let w = bounds.width, y: CGFloat = 42
        let ends = Self.track(width: w, low: low, high: high)
        let track = NSRect(x: ends.from, y: 40, width: max(0, ends.to - ends.from), height: 4)
        let idle = value <= 0.001
        if !vibrant {
            text(context, title, NotchGlass.titleFont, .white, x: 16, baseline: 23, width: w - 32)
            // Half, as Control Center's: a symbol takes its color's alpha twice.
            let color = idle ? white(0.71) : NSColor.white
            // Sizes as measured on Control Center's own. The first one's left edge stands under
            // the title's first letter.
            let sun = low.hasPrefix("sun"), size = Self.endSizes(sun: sun)
            let first = Self.made(low, size.low, .semibold, color)?.1.width ?? 13
            symbol(Self.icon(low, size.low, .semibold), at: CGPoint(x: 16.5 + first / 2 - (sun ? 1 : 0), y: y + 0.25), color: color)
            symbol(Self.icon(high, size.high, .semibold), at: CGPoint(x: Self.highCenter(width: w, high: high, sun: sun), y: y + (sun ? 0.25 : -0.25)), color: color)
            if !idle { capsule(NSRect(x: track.minX, y: track.minY, width: max(4, track.width * value), height: 4), .white) }
        } else {
            context.saveGState()
            context.clip(to: CGRect(x: idle ? track.minX : track.minX + track.width * value, y: 0, width: w, height: bounds.height))
            let from = idle ? track.minX : track.minX + track.width * value - 2
            capsule(NSRect(x: from, y: track.minY, width: track.maxX - from, height: 4), white(idle ? 0.118 : 0.082))
            context.restoreGState()
        }
    }


    private func capsule(_ rect: NSRect, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
    }

    // MARK: Glyphs and words

    private static func icon(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight) -> (NotchGlass.Glyph, CGFloat, NSFont.Weight) {
        (.init(symbol: name), size, weight)
    }
    private func symbol(_ icon: (NotchGlass.Glyph, CGFloat, NSFont.Weight), at point: CGPoint, color: NSColor) {
        symbol(icon.0, at: point, size: icon.1, weight: icon.2, color: color)
    }

    private static var symbols: [String: (NSImage, CGRect)] = [:]

    /// A symbol and the box its ink takes, so it is centered by what can be seen.
    private static func made(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> (NSImage, CGRect)? {
        let color = color.usingColorSpace(.sRGB) ?? color
        let key = "\(name)|\(size)|\(weight.rawValue)|\(color)"
        if let hit = symbols[key] { return hit }
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: weight, scale: .large)
            .applying(.init(paletteColors: [color, color, color]))
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NotchGlass.privateSymbols?.image(forResource: name)
        guard let image = base?.withSymbolConfiguration(configuration) else { return nil }
        let result = (image, inkBox(image))
        symbols[key] = result
        return result
    }

    static func inkBox(_ image: NSImage) -> CGRect {
        let size = image.size
        let w = Int(ceil(size.width * 2)), h = Int(ceil(size.height * 2))
        guard w > 0, h > 0, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return CGRect(origin: .zero, size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.scaleBy(x: 2, y: 2)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h {
            for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 24 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return CGRect(origin: .zero, size: size) }
        // The image sits at the bottom of the bitmap, which was rounded up.
        let pad = CGFloat(h) - size.height * 2
        return CGRect(x: CGFloat(minX) / 2, y: (CGFloat(minY) - pad) / 2, width: CGFloat(maxX - minX + 1) / 2, height: CGFloat(maxY - minY + 1) / 2)
    }

    private func symbol(_ glyph: NotchGlass.Glyph, at point: CGPoint, size: CGFloat, weight: NSFont.Weight = .semibold, color: NSColor,
                        operation: NSCompositingOperation = .sourceOver) {
        if let image = glyph.image {
            // An app's own icon is shown larger than a symbol drawn in ink.
            picture(image, at: point, side: image.isTemplate ? size + 6 : (size * 2.1).rounded(), color: color)
            return
        }
        if let level = glyph.level, glyph.symbol.hasPrefix("battery") {
            return battery(level, charging: glyph.symbol.contains("bolt"), at: point, size: size, color: color)
        }
        var point = point, size = size, weight = weight
        // Set as Control Center sets these two: Wi-Fi a little low, and the windows larger.
        if glyph.symbol == "wifi" { point.x -= 0.5; point.y += 0.5 }
        if glyph.symbol == "rectangle.on.rectangle" { weight = .bold }
        // Dark Mode's disc is drawn a little larger there too.
        if glyph.symbol == "appearance.darkmode.inverse" || glyph.symbol == "circle.lefthalf.filled" { size *= 1.02; weight = .bold }
        guard !glyph.symbol.isEmpty, let (image, ink) = Self.made(glyph.symbol, size, weight, color) else { return }
        // Whole device pixels keep hairlines crisp.
        let x = ((point.x - ink.width / 2) * 2).rounded() / 2 - ink.minX
        let y = ((point.y - ink.height / 2) * 2).rounded() / 2 - ink.minY
        image.draw(in: NSRect(x: x, y: y, width: image.size.width, height: image.size.height),
                   from: .zero, operation: operation, fraction: imageAlpha * color.alphaComponent, respectFlipped: true, hints: nil)
    }

    /// The menu bar's battery, one drawing for every state: a dim solid body with the level
    /// filled on it, white, or red when nearly empty. Charging adds the bolt, with a gap cut
    /// round it.
    private func battery(_ level: Double, charging: Bool, at point: CGPoint, size: CGFloat, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let width = (size * 1.4 * 2).rounded() / 2, height = (size * 0.72 * 2).rounded() / 2
        let nub: CGFloat = 1.5, gap: CGFloat = 1
        let body = CGRect(x: ((point.x - (width + gap + nub) / 2) * 2).rounded() / 2, y: ((point.y - height / 2) * 2).rounded() / 2, width: width, height: height)
        let full = CGFloat(min(1, max(0, level.isFinite ? level : 0)))
        let dim = color == .black ? NSColor(white: 0, alpha: 0.3) : white(0.4)
        let shape = CGPath(roundedRect: body, cornerWidth: height * 0.3, cornerHeight: height * 0.3, transform: nil)
        context.saveGState()
        context.setAlpha(imageAlpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.saveGState()
        context.addPath(shape)
        context.clip()
        let level = CGRect(x: body.minX, y: body.minY, width: max(4.5, width * full), height: height)
        context.setFillColor(dim.cgColor)
        context.fill(CGRect(x: level.maxX, y: body.minY, width: max(0, body.maxX - level.maxX), height: height))
        context.setFillColor(color.cgColor)
        context.fill(level)
        context.restoreGState()
        // Past the end of the body, a small rounded tip.
        context.saveGState()
        context.clip(to: CGRect(x: body.maxX + gap, y: body.minY, width: nub, height: height))
        context.setFillColor((full >= 1 ? color : dim).cgColor)
        context.fillEllipse(in: CGRect(x: body.maxX + gap - nub, y: body.midY - height * 0.2, width: nub * 2, height: height * 0.4))
        context.restoreGState()
        let center = CGPoint(x: body.midX, y: body.midY), bolt = Self.icon("bolt.fill", size * 0.6, .bold)
        if charging {
            // The bolt, a little larger all round, is cut out of the battery under it.
            for step in 0..<16 {
                let angle = CGFloat(step) * .pi / 8
                symbol(bolt.0, at: CGPoint(x: center.x + cos(angle) * 1.25, y: center.y + sin(angle) * 1.25), size: bolt.1, weight: bolt.2,
                       color: .white, operation: .destinationOut)
            }
        }
        context.endTransparencyLayer()
        context.restoreGState()
        if charging { symbol(bolt, at: center, color: color == .black ? color : .white) }
    }

    /// An app's icon or a picture the user chose keeps its colors; a template takes the ink.
    private func picture(_ image: NSImage, at point: CGPoint, side: CGFloat, color: NSColor) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(side / image.size.width, side / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let frame = NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        var drawn = image
        if image.isTemplate {
            drawn = NSImage(size: size, flipped: false) { rect in
                image.draw(in: rect)
                color.set()
                rect.fill(using: .sourceAtop)
                return true
            }
        }
        drawn.draw(in: frame, from: .zero, operation: .sourceOver, fraction: imageAlpha, respectFlipped: true, hints: nil)
    }

    private func text(_ context: CGContext, _ string: String, _ font: NSFont, _ color: NSColor, x: CGFloat, baseline: CGFloat, width: CGFloat,
                      centered: Bool = false) {
        guard width > 0 else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color,
                                                         NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        if CTLineGetTypographicBounds(line, nil, nil, nil) > Double(width) + 0.5 {
            let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "\u{2026}", attributes: attributes))
            line = CTLineCreateTruncatedLine(line, Double(width), .end, dots) ?? line
        }
        var left = x
        if centered { left = x + max(0, width - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))) / 2 }
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: (left * 2).rounded() / 2, y: (baseline * 2).rounded() / 2)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
