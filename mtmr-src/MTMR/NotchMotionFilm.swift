#if STUDIO_SELF_TEST
import AVFoundation
import Cocoa
import QuartzCore

/// Films the notch moving, so that motion can be judged by eye.
///
/// `--film-motion <folder> <scene,scene,…> <glass|dials|blocks|classic>` puts the real panel and
/// its pop-ups far off every screen, in a window space that is never shown, and drives them with
/// events through the code a click really takes. Everything runs in slow motion so that no frame is
/// missed, and each picture is stamped with the time it was really taken, in the slowed clock, so
/// the film plays back at true speed. Nothing here appears, sounds, or touches anything real.
enum NotchMotionFilm {
    static let all = ["open", "close", "turnback", "hover", "press", "toggle", "popover", "switch", "popovercontrols", "tray", "pile", "tour"]

    /// The view the next pop-up belongs to, and where in it.
    fileprivate static weak var anchorView: NSView?
    fileprivate static var anchorRect: NSRect?
    /// The part of the screen in the picture.
    fileprivate static var frameRect = NSRect.zero
    fileprivate static var filming = false
    /// Where the scripted pointer is, on the screen.
    fileprivate static var pointer = NSPoint.zero

    static func run(to path: String, scenes: String, look name: String) {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let look = NotchLook(rawValue: name) else { return print("Looks: glass, dials, blocks, classic") }
        let asked = scenes == "all" ? all : scenes.split(separator: ",").map(String.init)
        let unknown = asked.filter { !all.contains($0) }
        guard unknown.isEmpty, !asked.isEmpty else { return print("No scene \(unknown.joined(separator: ", ")). There are \(all.joined(separator: ", ")).") }

        // As a menu bar app: windows are composited, and it never comes forward.
        NSApplication.shared.setActivationPolicy(.accessory)
        StudioSimulator.renderShift = 9000
        HiddenTestWindows.picturesOffScreen = true
        filming = true
        keepThePointerScripted()
        keepPopoversAway()
        keepTheClockTicking()
        NotchNowPlayingPopoverViewController.checksKeepOffline = true
        let environment = ProcessInfo.processInfo.environment
        if environment["BRIM_FILM_REDUCE"] == "1" { NotchMotion.forcesReduced = true }
        NotchMotion.slowness = environment["BRIM_FILM_SLOWNESS"].flatMap(Double.init) ?? 10
        defer {
            StudioSimulator.renderShift = 0
            HiddenTestWindows.picturesOffScreen = false
            filming = false
        }
        for scene in asked {
            let started = Date()
            NotchPieceChecks.withPanel { panel in
                let stage = NotchFilmStage(panel, look: look, scene: scene)
                stage.film(to: folder)
                stage.strike()
            }
            print(String(format: "Filmed %@ in %.0f s: %@/%@.mp4", scene, -started.timeIntervalSinceNow, folder.path, scene))
        }
    }

    /// Where `NSEvent` says the pointer is. The real one has no say while filming.
    private static func keepThePointerScripted() {
        guard let method = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation)) else { return }
        let scripted: @convention(block) (AnyObject) -> NSPoint = { _ in pointer }
        method_setImplementation(method, imp_implementationWithBlock(scripted))
    }

    /// A view's display link never fires for a window that is on no screen. The screen's own does,
    /// so what follows the refreshes moves while it is filmed.
    private static func keepTheClockTicking() {
        guard #available(macOS 14.0, *) else { return }
        let selector = #selector(NSView.displayLink(target:selector:))
        guard let method = class_getInstanceMethod(NSView.self, selector) else { return }
        let screens: @convention(block) (NSView, AnyObject, Selector) -> CADisplayLink = { _, target, action in
            NSScreen.screens[0].displayLink(target: target, selector: action)
        }
        method_setImplementation(method, imp_implementationWithBlock(screens))
    }

    /// AppKit keeps a pop-up on a screen, even when what it belongs to is on none. While filming,
    /// every pop-up window is put under its widget instead, off every screen.
    private static func keepPopoversAway() {
        guard let type = NSClassFromString("_NSPopoverWindow") else { return }
        typealias SetFrame = @convention(c) (NSWindow, Selector, NSRect, Bool) -> Void
        typealias SetFrameAnimated = @convention(c) (NSWindow, Selector, NSRect, Bool, Bool) -> Void
        typealias SetOrigin = @convention(c) (NSWindow, Selector, NSPoint) -> Void
        func replace(_ selector: Selector, _ block: (IMP) -> Any) {
            guard let method = class_getInstanceMethod(type, selector) else { return }
            let made = imp_implementationWithBlock(block(method_getImplementation(method)))
            class_replaceMethod(type, selector, made, method_getTypeEncoding(method))
        }
        let frameSelector = #selector(NSWindow.setFrame(_:display:))
        replace(frameSelector) { original in
            let call = unsafeBitCast(original, to: SetFrame.self)
            let block: @convention(block) (NSWindow, NSRect, Bool) -> Void = { window, frame, display in
                call(window, frameSelector, offScreen(frame), display)
            }
            return block
        }
        let animatedSelector = #selector(NSWindow.setFrame(_:display:animate:))
        replace(animatedSelector) { original in
            let call = unsafeBitCast(original, to: SetFrameAnimated.self)
            let block: @convention(block) (NSWindow, NSRect, Bool, Bool) -> Void = { window, frame, display, _ in
                call(window, animatedSelector, offScreen(frame), display, false)
            }
            return block
        }
        let originSelector = #selector(NSWindow.setFrameOrigin(_:))
        replace(originSelector) { original in
            let call = unsafeBitCast(original, to: SetOrigin.self)
            let block: @convention(block) (NSWindow, NSPoint) -> Void = { window, origin in
                // Only a move onto a screen is turned away. A pop-up's motion moves it off screen.
                let moved = NSRect(origin: origin, size: window.frame.size)
                let on = NSScreen.screens.contains { $0.frame.intersects(moved) }
                call(window, originSelector, on ? offScreen(moved).origin : origin)
            }
            return block
        }
    }

    /// A pop-up's frame under the widget it belongs to, as it would be if that were on a screen.
    static func offScreen(_ frame: NSRect) -> NSRect {
        // Also where AppKit already has it off screen: without a screen it may put it anywhere.
        guard filming, anchorView != nil || NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) else { return frame }
        guard let view = anchorView, let window = view.window else { return frame.offsetBy(dx: -20000, dy: 0) }
        let anchor = window.convertToScreen(view.convert(anchorRect ?? view.bounds, to: nil))
        let x = min(max(anchor.midX - frame.width / 2, frameRect.minX + 8), frameRect.maxX - 8 - frame.width)
        return NSRect(x: round(x), y: round(anchor.minY - frame.height - 4), width: frame.width, height: frame.height)
    }
}

// MARK: - What is filmed

/// A made-up song, whose controls work.
private final class NotchFilmSong: NotchPieceChecks.SampleItem, NotchTransport {
    private var playing = true
    private var number = 0
    func perform(_ control: NotchGlassModule.Control) {
        switch control {
        case .playPause: playing.toggle()
        case .next, .previous: number += 1
        }
        let song = [("Moon Harbor", "The Paper Lanterns"), ("Slow Tide", "Harbor Lights")][number % 2]
        sample = NotchPieceChecks.readout(.music(interval: 5, disableMarquee: false),
                                          .media(title: song.0, artist: song.1, artwork: NotchPieceChecks.artwork, progress: 0.42, isPlaying: playing),
                                          detail: "\(song.0) · \(song.1)")
    }
}

// MARK: - The stage

private final class NotchFilmStage {
    private struct Step {
        var length: Double = 0
        var begin: (() -> Void)?
        var during: ((Double) -> Void)?
    }

    private let panel: StudioSimulator
    private let scene: String
    private var tiles: [String: NotchPieceChecks.SampleItem] = [:]
    private var shelf: NotchFileShelfBarItem!
    private var popovers: [String: NSPopover] = [:]
    private var retained: [Any] = []
    private var backdropWindow: NSPanel?
    private let stand = CALayer()
    private var backdrop: CGImage!
    private var steps: [Step] = []
    private var pointedAt: NSPoint
    private var pressed = false
    private var downReturned = true
    private weak var downWindow: NSWindow?
    private var inside: [ObjectIdentifier: (area: NSTrackingArea, view: NSView)] = [:]
    private var slowed = NSHashTable<CALayer>.weakObjects()
    private var hidden = NSHashTable<NSWindow>.weakObjects()
    private var marks: [(time: Double, name: String)] = []
    private var now = 0.0
    private var pictureWidth: CGFloat = 1120
    private let height: CGFloat

    init(_ panel: StudioSimulator, look: NotchLook, scene: String) {
        self.panel = panel
        self.scene = scene
        // The first click wakes the app's controller, which would load the starting layout and its
        // settings over the top of these. Wake it now, with nothing in it.
        StudioStore.shared.workspace = ["version": 1, "profiles": ["default": ["items": [[String: Any]]()]]]
        TouchBarController.shared.clearSimulatorIfPresent()
        let tall = ["popover", "switch", "popovercontrols", "pile", "tour"].contains(scene)
        height = tall ? 660 : scene == "tray" ? 300 : 220
        pointedAt = .zero
        panel.collectionBehavior = [.ignoresCycle]
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .darkAqua)
        // The notch's own rules for closing by itself always find the pointer on it.
        panel.pointerLocation = { [weak panel] in NSPoint(x: panel?.frame.midX ?? 0, y: (panel?.frame.maxY ?? 0) - 8) }
        panel.pressedMouseButtons = { [weak self] in self?.pressed == true ? 1 : 0 }
        let drags = NSPasteboard.withUniqueName()
        panel.dragPasteboard = { drags }
        AppSettings.notchLook = look.rawValue
        AppSettings.glassAmount = nil
        AppSettings.simulatorHideAfterTap = false
        NotchGlass.applyAmount()
        NotchShelfStore.shared.setItems(NotchPieceChecks.sampleFiles(), from: panel)
        build()
    }

    func strike() {
        NotchPopoverRegistry.shared.closeAllPopovers()
        popovers.values.forEach { $0.close() }
        panel.collapseNotch(animated: false)
        panel.removeAllMonitors()
        NotchShelfStore.shared.setItems([], from: panel)
        backdropWindow?.orderOut(nil)
        stand.removeFromSuperlayer()
        NotchMotionFilm.anchorView = nil
        wait(0.1)
    }

    private func wait(_ time: TimeInterval) {
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(time))
    }

    // MARK: The Everyday notch, with made-up things in it

    private func tile(_ id: String, _ type: ItemType, _ kind: NotchReadout.Kind, name: String? = nil, detail: String? = nil) -> NotchPieceChecks.SampleItem {
        let item = NotchPieceChecks.SampleItem("film.\(id)", NotchPieceChecks.readout(type, kind, name: name, detail: detail))
        item.keepsNotchOpen = true
        tiles[id] = item
        return item
    }

    private func build() {
        let song = NotchFilmSong("film.music", NotchPieceChecks.readout(.music(interval: 5, disableMarquee: false),
            .media(title: "Moon Harbor", artist: "The Paper Lanterns", artwork: NotchPieceChecks.artwork, progress: 0.42, isPlaying: true),
            detail: "Moon Harbor · The Paper Lanterns"))
        song.keepsNotchOpen = true
        tiles["music"] = song
        let next = tile("upnext", .notchMeetingMode, .value("in 12 min"), name: "Design review")
        let weather = ItemType.weather(interval: 600, units: "", api_key: "", icon_type: "", city: "")
        let timer = ItemType.pomodoro(workTime: 1500, restTime: 300)
        let focus = tile("focus", timer, .gauge(value: "25:00", progress: 0), detail: "Time to focus")
        let sky = tile("weather", weather, .value("19°"), detail: "Partly cloudy")
        sky.sample.note = "Partly Cloudy"
        let dark = tile("dark", .darkMode, .toggle(isOn: true))
        let mirror = tile("mirror", .notchMirror, .action)
        shelf = NotchFileShelfBarItem(identifier: .init("pieces.film.shelf"))
        let awake = tile("awake", .notchKeepAwake, .toggle(isOn: false))
        let clips = tile("clipboard", .notchClipboard, .value("5"))

        var running = false
        focus.actions = [ItemAction(trigger: .singleTap) { [weak focus] in
            running.toggle()
            focus?.sample = NotchPieceChecks.readout(timer, .gauge(value: running ? "24:59" : "25:00", progress: running ? 0.12 : 0), detail: "Time to focus")
        }]
        var isDark = true
        dark.actions = [ItemAction(trigger: .singleTap) { [weak dark] in
            isDark.toggle()
            dark?.sample = NotchPieceChecks.readout(.darkMode, .toggle(isOn: isDark))
        }]
        mirror.actions = [ItemAction(trigger: .singleTap) {}]
        popsUp(sky, "weather") { Self.sample("weather-forecast") }
        popsUp(awake, "awake") { Self.sample("keep-awake-active") }
        popsUp(clips, "clipboard") { Self.clipboard() }
        popsUp(next, "upnext") { Self.sample("meeting-typical") }

        panel.setWingItems(left: [song, next], right: [shelf, awake, clips])
        let views = [focus, sky, dark, mirror].map(\.view)
        let frames = views.indices.map { CGRect(x: CGFloat($0) * 90, y: 0, width: 84, height: 30) }
        panel.show(StudioPositionedView(views: views, frames: frames, frameProvider: { _ in frames }), keepStrip: false)
        retained.append([song, next, focus, sky, dark, mirror, awake, clips] as [Any])
    }

    private static func sample(_ name: String) -> NSViewController {
        NotchPopoverChecks.samples().first { $0.name == name }!.make()
    }

    private static func clipboard() -> NSViewController {
        let entries: [NotchClipEntry] = [.init(kind: .text("Review lecture notes"), isPinned: true),
                                         .init(kind: .link("https://example.com/field-trip")),
                                         .init(kind: .color(hex: "#83F5D6", r: 0.51, g: 0.96, b: 0.84)),
                                         .init(kind: .text("Bring two soft pencils")), .init(kind: .text("Room 214 after the break"))]
        return NotchClipboardPopoverViewController(
            entries: entries, plainTextMode: false, isPaused: false, persistPinned: false, ignoredBundleIDsProvider: { [] },
            onSelect: { _, _ in }, onCopyString: { _ in }, onTogglePin: { _ in }, onTogglePlainText: { _ in },
            onTogglePause: { _ in }, onTogglePersistPinned: { _ in }, onToggleIgnoredBundleID: { _ in },
            onClearUnpinned: {}, onClearAll: {}, onRequestClose: {})
    }

    /// The tap of a real widget: its pop-up opens, and a second tap puts it away.
    private func popsUp(_ item: NotchPieceChecks.SampleItem, _ key: String, _ make: @escaping () -> NSViewController) {
        item.actions = [ItemAction(trigger: .singleTap) { [weak self, weak item] in
            guard let self, let view = item?.view else { return }
            if let open = self.popovers[key], open.isShown { return open.performClose(nil) }
            let popover = NotchPopover()
            NotchPopoverStyle.dress(popover)
            popover.behavior = .applicationDefined
            popover.appearance = NSAppearance(named: .darkAqua)
            popover.contentViewController = make()
            // So that it grows as the app's own would.
            (popover.contentViewController as? KeepAwakePopoverViewController)?.hostPopover = popover
            self.popovers[key] = popover
            NotchMotionFilm.anchorView = view
            NotchMotionFilm.anchorRect = nil
            popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
            NotchPopoverRegistry.shared.register(popover, activity: .quickPopover)
        }]
    }

    private func controller(_ key: String) -> NSViewController? { popovers[key]?.contentViewController }

    // MARK: Windows

    private var popoverWindows: [NSWindow] {
        NSApp.windows.filter { $0.isVisible && NSStringFromClass(type(of: $0)) == "_NSPopoverWindow" }
            .sorted { $0.windowNumber > $1.windowNumber }
    }

    /// Opens the notch at once and lets its glass settle.
    private func openAtOnce() {
        panel.expandNotch(animated: false)
        keepUnseen()
        wait(0.6)
        panel.pieces.layoutPieces()
        wait(0.4)
        // The picture is as wide as the open notch, with a little room.
        let shown = [panel.pieces.left, panel.pieces.middle, panel.pieces.right].map(\.frame).filter { $0.width > 0 }
        let reach = shown.map { max(abs($0.minX - panel.pieces.bounds.midX), abs($0.maxX - panel.pieces.bounds.midX)) }.max() ?? 500
        pictureWidth = min(panel.frame.width, max(900, ceil((reach + 28) / 2) * 4))
    }

    /// After anything that orders the panel to the front, which hides a test's window again.
    private func keepUnseen() {
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 20)
        panel.removeAllMonitors()
        NotchGlassStage.hide(panel)
        panel.alphaValue = 1
    }

    private func setStage() {
        let width = pictureWidth
        NotchMotionFilm.frameRect = NSRect(x: round(panel.frame.midX - width / 2), y: panel.frame.maxY - height, width: width, height: height)
        let area = NotchMotionFilm.frameRect
        let menu = panel.pieces.metrics.menuHeight
        backdrop = NotchGlassStage.backdrop(.color, area.size, menuHeight: menu)
        // Behind the panel for the glass to sample, and in a window of its own under what
        // reaches past the panel.
        let window = NotchGlassStage.window(area.size, backdrop: backdrop)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 40)
        window.setFrame(area, display: true)
        NotchGlassStage.hide(window)
        window.alphaValue = 1
        backdropWindow = window
        let surface = panel.contentView!
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stand.frame = surface.convert(panel.convertFromScreen(area), from: nil)
        stand.contents = backdrop
        surface.layer?.insertSublayer(stand, at: 0)
        CATransaction.commit()
    }

    /// Core Animation runs this layer slower from now on, without a jump.
    private func slow(_ window: NSWindow) {
        var root = window.contentView
        while let above = root?.superview { root = above }
        guard let layer = root?.layer ?? window.contentView?.layer, !slowed.contains(layer) else { return }
        slowed.add(layer)
        let real = CACurrentMediaTime()
        let local = layer.convertTime(real, from: nil)
        layer.speed = Float(1 / NotchMotion.slowness)
        layer.timeOffset = local
        layer.beginTime = real
    }

    private func tendWindows() {
        if panel.alphaValue != 1 { panel.alphaValue = 1 }
        for window in popoverWindows {
            if !hidden.contains(window) {
                window.setFrame(NotchMotionFilm.offScreen(window.frame), display: true)
                NotchGlassStage.hide(window)
                hidden.add(window)
                slow(window)
                if window.alphaValue == 0 { window.alphaValue = 1 }
            }
            window.displayIfNeeded()
        }
        panel.displayIfNeeded()
    }

    // MARK: The script

    private func pause(_ length: Double) { steps.append(Step(length: length)) }
    private func run(_ body: @escaping () -> Void) { steps.append(Step(begin: body)) }
    private func mark(_ name: String) { run { [unowned self] in marks.append((now, name)) } }

    private func expand() {
        mark("open")
        run { [unowned self] in
            panel.expandNotch(animated: true)
            keepUnseen()
        }
    }

    private func collapse() {
        mark("close")
        run { [unowned self] in panel.collapseNotch(animated: true) }
    }

    /// The pointer slides to a place worked out when it sets off.
    private func glide(over length: Double = 0.3, to target: @escaping () -> NSPoint?) {
        var from = NSPoint.zero, to = NSPoint.zero
        steps.append(Step(length: length, begin: { [unowned self] in
            from = pointedAt
            to = target() ?? pointedAt
        }, during: { [unowned self] share in
            let eased = CGFloat(share * share * (3 - 2 * share))
            move(NSPoint(x: from.x + (to.x - from.x) * eased, y: from.y + (to.y - from.y) * eased))
        }))
    }

    private func press() {
        mark("press")
        run { [unowned self] in down() }
    }

    private func release() {
        mark("release")
        run { [unowned self] in up() }
    }

    private func click(hold: Double = 0.1) {
        press()
        pause(hold)
        release()
    }

    // MARK: The pointer

    private func screenPoint(_ view: NSView, _ x: CGFloat? = nil, _ y: CGFloat? = nil) -> NSPoint? {
        guard let window = view.window else { return nil }
        let point = NSPoint(x: x ?? view.bounds.midX, y: y ?? view.bounds.midY)
        return window.convertPoint(toScreen: view.convert(point, to: nil))
    }

    private func place(_ id: String) -> NSPoint? { tiles[id].flatMap { screenPoint($0.view) } }
    private var shelfPlace: NSPoint? { screenPoint(shelf.view) }

    private func control(_ wanted: NotchGlassModule.Control) -> NSPoint? {
        guard let view = tiles["music"]?.view else { return nil }
        if let glass = NotchGlass.glass(in: view) {
            let found = stride(from: CGFloat(2), to: view.bounds.width, by: 2).filter { glass.control(at: NSPoint(x: $0, y: view.bounds.midY)) == wanted }
            if !found.isEmpty { return screenPoint(view, found.reduce(0, +) / CGFloat(found.count)) }
        }
        return screenPoint(view)
    }

    private var camera: NSPoint { NSPoint(x: panel.frame.midX + 40, y: panel.frame.maxY - panel.pieces.metrics.menuHeight / 2) }

    private func window(at point: NSPoint) -> NSWindow? {
        popoverWindows.first { $0.frame.contains(point) && !$0.ignoresMouseEvents } ?? (panel.frame.contains(point) ? panel : nil)
    }

    private func crossing(_ type: NSEvent.EventType, _ view: NSView) -> NSEvent {
        NSEvent.enterExitEvent(with: type, location: view.window?.convertPoint(fromScreen: pointedAt) ?? .zero, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0, context: nil,
                               eventNumber: 1, trackingNumber: 0, userData: nil)!
    }

    private func mouse(_ type: NSEvent.EventType, _ window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: pointedAt), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
    }

    /// Moves the pointer, and tells each tracking area what AppKit would have told it.
    private func move(_ point: NSPoint) {
        guard point != pointedAt else { return }
        pointedAt = point
        NotchMotionFilm.pointer = point
        if pressed {
            if let window = downWindow {
                if downReturned { window.sendEvent(mouse(.leftMouseDragged, window)) } else { NSApp.postEvent(mouse(.leftMouseDragged, window), atStart: false) }
            }
            return
        }
        let top = window(at: point)
        var found: [ObjectIdentifier: (area: NSTrackingArea, view: NSView)] = [:]
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            view.updateTrackingAreas()
            for area in view.trackingAreas where area.owner === view && !area.options.isDisjoint(with: [.mouseEnteredAndExited, .mouseMoved]) {
                let local = view.convert(view.window!.convertPoint(fromScreen: point), from: nil)
                let rect = (area.options.contains(.inVisibleRect) ? view.bounds : area.rect).intersection(view.visibleRect)
                if !rect.isEmpty, rect.contains(local) {
                    let key = ObjectIdentifier(view)
                    found[key] = (area, view)
                }
            }
            view.subviews.forEach(walk)
        }
        if let top, let content = top.contentView { walk(content) }
        for (key, old) in inside where found[key] == nil {
            if old.area.options.contains(.mouseEnteredAndExited), old.view.window != nil { (old.area.owner as? NSResponder)?.mouseExited(with: crossing(.mouseExited, old.view)) }
        }
        for (key, new) in found {
            let owner = new.area.owner as? NSResponder
            if inside[key] == nil, new.area.options.contains(.mouseEnteredAndExited) { owner?.mouseEntered(with: crossing(.mouseEntered, new.view)) }
            if new.area.options.contains(.mouseMoved), let window = new.view.window { owner?.mouseMoved(with: mouse(.mouseMoved, window)) }
        }
        inside = found
    }

    /// A real press. A button in a pop-up follows the pointer in a loop of its own until the
    /// release is posted to it, so the press is sent from outside the filming.
    private func down() {
        guard let window = window(at: pointedAt) else { return print("Nothing to press at \(pointedAt) in \(scene)") }
        pressed = true
        downWindow = window
        downReturned = false
        let event = mouse(.leftMouseDown, window)
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            window.sendEvent(event)
            self?.downReturned = true
        }
    }

    private func up() {
        guard pressed, let window = downWindow else { return }
        pressed = false
        let event = mouse(.leftMouseUp, window)
        if downReturned { window.sendEvent(event) } else { NSApp.postEvent(event, atStart: false) }
    }

    // MARK: Scenes

    private func descendants<T: NSView>(_ type: T.Type, in key: String) -> [T] {
        guard let view = controller(key)?.view else { return [] }
        return NotchPopoverChecks.descendants(view).compactMap { $0 as? T }.filter { !$0.isHiddenOrHasHiddenAncestor && $0.window != nil }
    }

    private func button(_ key: String, _ match: @escaping (NSButton) -> Bool) -> NSPoint? {
        return descendants(NSButton.self, in: key).first(where: match).flatMap { screenPoint($0) }
    }

    private var openShelf: NotchFileShelfView { panel.pieces.trayShelf }

    private func write() {
        // Where the pointer waits: under the notch, out of the way.
        let rest = NSPoint(x: panel.frame.midX + 190, y: panel.frame.maxY - 160)
        pointedAt = rest
        NotchMotionFilm.pointer = rest
        switch scene {
        case "open":
            pause(0.4)
            expand()
            pause(1)
        case "close":
            pause(0.4)
            collapse()
            pause(0.8)
        case "turnback":
            pause(0.4)
            expand()
            pause(0.16)
            collapse()
            pause(0.1)
            expand()
            pause(1)
        case "hover":
            pause(0.3)
            for id in ["music", "upnext", "focus", "weather", "dark", "mirror"] {
                glide(over: 0.3) { [unowned self] in place(id) }
                pause(0.45)
            }
            glide { [unowned self] in shelfPlace }
            pause(0.4)
            glide { [unowned self] in place("awake") }
            pause(0.5)
            glide { rest }
            pause(0.6)
        case "press":
            for id in ["focus", "dark", "mirror"] {
                glide { [unowned self] in place(id) }
                pause(0.45)
                press()
                pause(0.5)
                release()
                pause(0.5)
            }
            glide { [unowned self] in control(.playPause) }
            pause(0.4)
            press()
            pause(0.4)
            release()
            pause(0.6)
        case "toggle":
            for id in ["dark", "focus"] {
                glide { [unowned self] in place(id) }
                pause(0.3)
                click()
                pause(0.7)
                click()
                pause(0.7)
            }
            glide { [unowned self] in control(.playPause) }
            pause(0.3)
            click()
            pause(0.6)
            click()
            pause(0.6)
            glide { [unowned self] in control(.next) }
            click()
            pause(0.7)
        case "popover":
            glide { [unowned self] in place("clipboard") }
            pause(0.5)
            click()
            pause(1)
            click()
            pause(0.8)
        case "switch":
            glide { [unowned self] in place("clipboard") }
            pause(0.4)
            click()
            pause(0.8)
            for id in ["awake", "weather", "upnext"] {
                glide { [unowned self] in place(id) }
                pause(0.2)
                click()
                pause(0.8)
            }
            click()
            pause(0.8)
        case "popovercontrols":
            let row: (String) -> NSPoint? = { [unowned self] words in button("awake") { ($0.accessibilityLabel() ?? $0.title).contains(words) } }
            let more: () -> NSPoint? = { [unowned self] in descendants(NotchShowMoreButton.self, in: "awake").first.flatMap { screenPoint($0) } }
            glide { [unowned self] in place("awake") }
            click()
            pause(0.8)
            glide { row("15 minutes") }
            pause(0.4)
            glide { row("30 minutes") }
            pause(0.4)
            // Held, then let go elsewhere: nothing is chosen, and the pop-up stays.
            press()
            pause(0.4)
            glide { [unowned self] in NSPoint(x: pointedAt.x + 200, y: pointedAt.y) }
            release()
            pause(0.4)
            glide(to: more)
            pause(0.4)
            click()
            pause(0.9)
            glide { [unowned self] in descendants(NotchSwitchButton.self, in: "awake").first.flatMap { screenPoint($0) } }
            pause(0.4)
            click()
            pause(0.7)
            click()
            pause(0.7)
            glide(to: more)
            pause(0.3)
            click()
            pause(0.9)
        case "tray":
            glide { [unowned self] in shelfPlace }
            pause(0.5)
            mark("tray in")
            click()
            pause(0.9)
            glide { [unowned self] in camera }
            pause(0.3)
            mark("tray out")
            click()
            pause(0.9)
        case "pile":
            glide { [unowned self] in pilePlace }
            pause(0.5)
            mark("pile")
            anchorOnPile()
            click()
            pause(1.1)
            glide { [unowned self] in pilePlace }
            click()
            pause(0.9)
        case "tour":
            pause(0.4)
            expand()
            pause(0.7)
            glide { [unowned self] in place("focus") }
            pause(0.3)
            click()
            pause(0.5)
            glide { [unowned self] in place("dark") }
            pause(0.2)
            click()
            pause(0.5)
            glide { [unowned self] in control(.playPause) }
            click()
            pause(0.5)
            glide { [unowned self] in place("clipboard") }
            click()
            pause(1)
            glide { [unowned self] in place("awake") }
            click()
            pause(1)
            click()
            pause(0.5)
            glide { [unowned self] in shelfPlace }
            pause(0.2)
            click()
            pause(1)
            glide { [unowned self] in camera }
            click()
            pause(0.7)
            collapse()
            pause(0.9)
        default: break
        }
    }

    // MARK: Piles

    private var pileIndex: Int? {
        openShelf.items.firstIndex { NotchShelfStore.shared.piles[$0.id] != nil }
    }

    private var pilePlace: NSPoint? {
        guard let rect = openShelf.pileRect else { return nil }
        return screenPoint(openShelf, rect.midX, rect.midY)
    }

    private func anchorOnPile() {
        run { [unowned self] in
            NotchMotionFilm.anchorView = openShelf
            NotchMotionFilm.anchorRect = openShelf.pileRect
        }
    }

    private func gatherPile() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("film-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let picture = NSBitmapImageRep(data: NotchPieceChecks.artwork.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        let files: [NotchShelfItem] = (1...12).map { number in
            let name = number % 3 == 0 ? "Notes \(number).txt" : "Photo \(number).png"
            let url = root.appendingPathComponent(name)
            try! (number % 3 == 0 ? Data("Made-up notes".utf8) : picture).write(to: url)
            return .file(id: UUID(), url: url, icon: NSWorkspace.shared.icon(forFile: url.path), displayName: name)
        }
        openShelf.addItems(files)
    }

    // MARK: Filming

    func film(to folder: URL) {
        switch scene {
        case "open", "turnback", "tour":
            openAtOnce()
            panel.collapseNotch(animated: false)
            wait(0.5)
        default:
            openAtOnce()
        }
        if scene == "pile" {
            gatherPile()
            panel.openShelfTray()
            wait(1.2)
        }
        setStage()
        write()
        // Any picture a first drawing asks for has time to arrive.
        wait(0.8)
        keepUnseen()
        slow(panel)

        let area = NotchMotionFilm.frameRect
        let camera = NotchFilmCamera(folder.appendingPathComponent(scene + ".mp4"), size: NSSize(width: area.width, height: area.height))
        let slowness = NotchMotion.slowness
        var index = 0, began = 0.0, started = false, finished = false, lastSlot = -1
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 480, repeats: true) { [unowned self] timer in
            now = (CACurrentMediaTime() - start) / slowness
            while index < steps.count {
                let step = steps[index]
                if !started {
                    started = true
                    step.begin?()
                }
                step.during?(step.length > 0 ? min(1, (now - began) / step.length) : 1)
                guard now >= began + step.length else { break }
                began += step.length
                index += 1
                started = false
            }
            let slot = Int(now * 60)
            if slot > lastSlot {
                tendWindows()
                CATransaction.flush()
                camera.take(slot, windows: popoverWindows + [panel, backdropWindow!], area: area, overlay: overlay)
                lastSlot = slot
            }
            if index >= steps.count {
                finished = true
                timer.invalidate()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        let deadline = Date().addingTimeInterval(240)
        while !finished, Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        timer.invalidate()
        if pressed { up() }
        camera.finish()
        camera.sheet(to: folder.appendingPathComponent(scene + ".png"), marks: marks)
    }

    /// What is on top of the windows: the camera in its black housing, and the pointer.
    private func overlay(_ context: CGContext) {
        let area = NotchMotionFilm.frameRect
        let metrics = panel.pieces.metrics
        let housing = NSRect(x: panel.frame.midX - area.minX - metrics.cameraWidth / 2, y: area.height - metrics.menuHeight,
                             width: metrics.cameraWidth, height: metrics.menuHeight)
        if metrics.hasCamera {
            let path = CGMutablePath()
            let corner: CGFloat = 10
            path.move(to: CGPoint(x: housing.minX, y: housing.maxY))
            path.addLine(to: CGPoint(x: housing.minX, y: housing.minY + corner))
            path.addArc(tangent1End: CGPoint(x: housing.minX, y: housing.minY), tangent2End: CGPoint(x: housing.minX + corner, y: housing.minY), radius: corner)
            path.addArc(tangent1End: CGPoint(x: housing.maxX, y: housing.minY), tangent2End: CGPoint(x: housing.maxX, y: housing.maxY), radius: corner)
            path.addLine(to: CGPoint(x: housing.maxX, y: housing.maxY))
            path.closeSubpath()
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.addPath(path)
            context.fillPath()
            context.setFillColor(CGColor(srgbRed: 0.08, green: 0.1, blue: 0.16, alpha: 1))
            context.fillEllipse(in: CGRect(x: housing.midX - 4, y: housing.midY - 3, width: 8, height: 8))
        }
        let arrow = NSCursor.arrow
        let size = arrow.image.size, spot = arrow.hotSpot
        guard let image = arrow.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        context.draw(image, in: CGRect(x: pointedAt.x - area.minX - spot.x, y: pointedAt.y - area.minY - size.height + spot.y,
                                       width: size.width, height: size.height))
    }
}

// MARK: - The camera

/// Writes the frames to a 60 frames a second film at 2x, and keeps enough of them for a sheet.
private final class NotchFilmCamera {
    private typealias FromArray = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
    private let pixels: (width: Int, height: Int)
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let make = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray").map { unsafeBitCast($0, to: FromArray.self) }
    private var appended = -1
    private var last: CVPixelBuffer?
    /// One per picture really taken: its slot, the picture, and the part of it that moved.
    private var taken: [(slot: Int, data: Data, moved: CGRect)] = []
    private var before: [UInt8]?
    private let small: (width: Int, height: Int)

    init(_ url: URL, size: NSSize) {
        pixels = (Int(size.width / 2) * 4, Int(size.height / 2) * 4)
        small = (pixels.width / 8, pixels.height / 8)
        try? FileManager.default.removeItem(at: url)
        writer = try! AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: pixels.width, AVVideoHeightKey: pixels.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000, AVVideoMaxKeyFrameIntervalKey: 30],
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: pixels.width, kCVPixelBufferHeightKey as String: pixels.height,
        ])
        writer.add(input)
        precondition(writer.startWriting(), "No film: \(writer.error?.localizedDescription ?? "")")
        writer.startSession(atSourceTime: .zero)
    }

    func take(_ slot: Int, windows: [NSWindow], area: NSRect, overlay: (CGContext) -> Void) {
        var ids: [UnsafeRawPointer?] = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        let list = CFArrayCreate(nil, &ids, ids.count, nil)!
        // The window server counts from the top of the main screen down.
        let primary = NSScreen.screens.first?.frame.maxY ?? 0
        let bounds = CGRect(x: area.minX, y: primary - area.maxY, width: area.width, height: area.height)
        guard let image = make?(bounds, list, 1 | 8)?.takeRetainedValue() else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        guard let buffer else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        context.saveGState()
        context.scaleBy(x: 2, y: 2)
        overlay(context)
        context.restoreGState()
        let picture = context.makeImage()!
        let data = NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
        CVPixelBufferUnlockBaseAddress(buffer, [])
        // Slots that were missed show the picture before.
        if let last { for missed in (appended + 1)..<max(appended + 1, slot) { append(last, missed) } }
        append(buffer, slot)
        last = buffer
        taken.append((slot, data, moved(in: image)))
    }

    private func append(_ buffer: CVPixelBuffer, _ slot: Int) {
        var tries = 0
        while !input.isReadyForMoreMediaData, tries < 400 { Thread.sleep(forTimeInterval: 0.005); tries += 1 }
        guard input.isReadyForMoreMediaData else { return }
        adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(slot), timescale: 60))
        appended = slot
    }

    /// Which part of the windows' picture differs from the one before, in points from the top.
    private func moved(in image: CGImage) -> CGRect {
        var bytes = [UInt8](repeating: 0, count: small.width * small.height * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: small.width, height: small.height, bitsPerComponent: 8, bytesPerRow: small.width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: small.width, height: small.height))
        }
        defer { before = bytes }
        guard let before else { return .null }
        var low = (x: small.width, y: small.height), high = (x: -1, y: -1), count = 0
        for y in 0..<small.height {
            for x in 0..<small.width {
                let at = (y * small.width + x) * 4
                guard (0..<3).contains(where: { abs(Int(bytes[at + $0]) - Int(before[at + $0])) > 6 }) else { continue }
                count += 1
                low = (min(low.x, x), min(low.y, y))
                high = (max(high.x, x), max(high.y, y))
            }
        }
        guard count > 3 else { return .null }
        // Small pictures are a quarter of the points.
        return CGRect(x: low.x * 4, y: low.y * 4, width: (high.x - low.x + 1) * 4, height: (high.y - low.y + 1) * 4)
    }

    func finish() {
        input.markAsFinished()
        var done = false
        writer.finishWriting { done = true }
        while !done { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        if writer.status != .completed { print("The film is broken: \(writer.error?.localizedDescription ?? "")") }
    }

    /// Small pictures of the moving part, each with its time. `BRIM_FILM_SHEET=from,to[,count]`, in
    /// milliseconds, looks closer at one stretch.
    func sheet(to url: URL, marks: [(time: Double, name: String)]) {
        let environment = ProcessInfo.processInfo.environment
        let asked = (environment["BRIM_FILM_SHEET"] ?? "").split(separator: ",").compactMap { Double($0) }
        let count = asked.count > 2 ? Int(asked[2]) : 20
        var chosen = taken.indices.filter { !taken[$0].moved.isNull }
        if asked.count > 1 { chosen = taken.indices.filter { let time = Double(taken[$0].slot) * 1000 / 60; return time >= asked[0] && time <= asked[1] } }
        guard !chosen.isEmpty else { return print("Nothing moved in \(url.lastPathComponent)") }
        // A stretch looked at closer keeps the framing of the whole film, so that a still part stays in.
        var box = (asked.count > 1 ? taken.indices.filter { !taken[$0].moved.isNull } : chosen).reduce(CGRect.null) { $0.union(taken[$1].moved) }
        let whole = CGRect(x: 0, y: 0, width: pixels.width / 2, height: pixels.height / 2)
        if box.isNull { box = whole }
        box = box.insetBy(dx: -16, dy: -12)
        box.origin.y = min(box.minY, 0)
        box.size.height += 8
        box = box.intersection(whole)
        // The frame before the first change, then evenly through the changes.
        var picks = [max(0, chosen[0] - 1)]
        let wanted = min(count - 1, chosen.count)
        for step in 0..<wanted { picks.append(chosen[wanted == 1 ? 0 : step * (chosen.count - 1) / (wanted - 1)]) }
        let columns = box.width > box.height * 2.2 ? 2 : box.width > box.height ? 3 : 4
        let cellWidth = min(box.width * 2, columns == 2 ? 1000 : columns == 3 ? 680 : 520)
        let cellHeight = round(cellWidth * box.height / box.width)
        let rows = (picks.count + columns - 1) / columns
        let size = (width: Int(cellWidth + 8) * columns + 8, height: Int(cellHeight + 30) * rows + 8)
        let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (number, index) in picks.enumerated() {
            let frame = taken[index]
            guard let image = NSBitmapImageRep(data: frame.data)?.cgImage,
                  let part = image.cropping(to: CGRect(x: box.minX * 2, y: box.minY * 2, width: box.width * 2, height: box.height * 2)) else { continue }
            let x = 8 + CGFloat(number % columns) * (cellWidth + 8)
            let top = CGFloat(size.height) - 8 - CGFloat(number / columns) * (cellHeight + 30)
            context.draw(part, in: CGRect(x: x, y: top - 22 - cellHeight, width: cellWidth, height: cellHeight))
            let time = Double(frame.slot) * 1000 / 60
            let mark = marks.last { $0.time * 1000 <= time }
            var label = String(format: "%.0f ms", time)
            if let mark { label += String(format: "   %@ +%.0f", mark.name, time - mark.time * 1000) }
            (label as NSString).draw(at: NSPoint(x: x, y: top - 18), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState()
        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        try! data.write(to: url)
        print("  \(taken.count) pictures, \(appended + 1) frames (\(String(format: "%.2f", Double(appended + 1) / 60)) s)")
    }
}
#endif
