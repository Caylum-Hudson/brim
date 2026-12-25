#if STUDIO_SELF_TEST
import Cocoa

/// Pictures and checks for the notch in pieces, with made-up widget values so
/// every run looks the same.
enum NotchPieceChecks {
    private final class SampleItem: CustomButtonTouchBarItem, NotchTransport {
        private(set) var presses: [String] = []
        func previousTrack() { presses.append("previous") }
        func playPause() { presses.append("play") }
        func nextTrack() { presses.append("next") }
        var sample: NotchReadout { didSet { noteReadoutChanged() } }
        init(_ id: String, _ sample: NotchReadout) {
            self.sample = sample
            super.init(identifier: .init("pieces.\(id)"), title: sample.name)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override var notchReadout: NotchReadout { sample }
    }

    private static func readout(_ type: ItemType, _ kind: NotchReadout.Kind, name: String? = nil, detail: String? = nil, live: NotchReadout.Live = .none) -> NotchReadout {
        let identity = type.notchIdentity
        return NotchReadout(symbol: identity.symbol, image: nil, name: name ?? identity.name, tint: identity.tint, kind: kind, detail: detail, live: live)
    }

    private static let artwork = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
        NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.62, blue: 0.35, alpha: 1), NSColor(srgbRed: 0.80, green: 0.25, blue: 0.50, alpha: 1),
                            NSColor(srgbRed: 0.24, green: 0.15, blue: 0.47, alpha: 1)])?.draw(in: rect, angle: -70)
        NSColor(srgbRed: 1, green: 0.90, blue: 0.70, alpha: 0.95).setFill()
        NSBezierPath(ovalIn: NSRect(x: 62, y: 74, width: 76, height: 76)).fill()
        NSColor(srgbRed: 0.16, green: 0.09, blue: 0.32, alpha: 1).setFill()
        let hills = NSBezierPath()
        hills.move(to: .zero)
        hills.line(to: NSPoint(x: 0, y: 66))
        hills.curve(to: NSPoint(x: 200, y: 58), controlPoint1: NSPoint(x: 70, y: 118), controlPoint2: NSPoint(x: 120, y: 26))
        hills.line(to: NSPoint(x: 200, y: 0))
        hills.fill()
        return true
    }

    private static func music(playing: Bool = true) -> NotchReadout {
        readout(.music(interval: 5, disableMarquee: false), .media(title: "Midnight City", artist: "M83", artwork: artwork, progress: 0.42, isPlaying: playing),
                detail: "Midnight City · M83", live: playing ? .music : .none)
    }
    private static let timer = readout(.pomodoro(workTime: 1500, restTime: 300), .gauge(value: "17:42", progress: 0.71), detail: "Time to focus", live: .timer)

    private struct Scene {
        let left: [NSTouchBarItem]
        let row: NSView
        let right: [NSTouchBarItem]
        let retained: [NSTouchBarItem]
    }

    private static func scene(_ name: String) -> Scene {
        var items: [CustomButtonTouchBarItem] = []
        func add(_ id: String, _ readout: NotchReadout) { items.append(SampleItem("\(name).\(id)", readout)) }
        func button(_ title: String, _ symbol: String, _ tint: NotchReadout.Tint = .accent) -> NotchReadout {
            NotchReadout(symbol: symbol, image: nil, name: title, tint: tint, kind: .action, detail: nil)
        }
        var left: [NSTouchBarItem] = [
            SampleItem("\(name).profile", NotchReadout(symbol: "graduationcap.fill", image: nil, name: "Study", tint: .accent, kind: .action, detail: "Change setup")),
            SampleItem("\(name).pin", readout(.notchPin, .toggle(isOn: false), detail: "Keep the notch open")),
            SampleItem("\(name).mirror", readout(.notchMirror, .action)),
        ]
        // The slot beside the camera goes by type, so use the real profile widget.
        let profile = NotchProfileBarItem(identifier: .init("pieces.\(name).realProfile"))
        profile.notchIdentity = ItemType.notchProfile.notchIdentity
        left[0] = profile
        let shelf = NotchFileShelfBarItem(identifier: .init("pieces.\(name).shelf"))
        var right: [NSTouchBarItem] = [shelf, NotchAirDropBarItem(identifier: .init("pieces.\(name).airdrop")),
                                       SampleItem("\(name).clips", readout(.notchClipboard, .value("24"), detail: "Last copied: Lecture notes"))]
        switch name {
        case "small":
            add("time", readout(.timeButton(formatTemplate: "HH:mm", timeZone: nil, locale: nil), .value("10:24"), detail: "Friday 25 December"))
            add("cpu", readout(.cpu(refreshInterval: 5), .gauge(value: "23", progress: 0.23)))
            left = [profile]
            right = [shelf]
        case "song": add("music", music())
        case "timer": add("timer", timer)
        case "awake": add("awake", readout(.notchKeepAwake, .toggle(isOn: true), detail: "Until you turn it off", live: .awake))
        case "crowded":
            add("music", music())
            for (index, title) in ["Notion", "Lectures", "Canvas", "Zotero", "Lamp"].enumerated() {
                add("b\(index)", button(title, ["doc.text.fill", "play.rectangle.fill", "graduationcap.fill", "books.vertical.fill", "lamp.desk.fill"][index], [.accent, .coral, .amber, .violet, .sky][index]))
            }
            add("timer", timer)
            add("battery", readout(.battery, .gauge(value: "82", progress: 0.82)))
            add("monitor", readout(.systemMonitor(metrics: []), .gauges([.init(symbol: "cpu.fill", name: "CPU", value: "23", progress: 0.23),
                                                                         .init(symbol: "memorychip.fill", name: "Memory", value: "64", progress: 0.64),
                                                                         .init(symbol: "display", name: "GPU", value: "12", progress: 0.12)])))
            add("weather", readout(.weather(interval: 600, units: "", api_key: "", icon_type: "", city: ""), .value("19°"), detail: "Partly cloudy"))
            add("network", readout(.network(flip: false, units: "dynamic"), .rows([("arrow.down", "12.4 MB/s"), ("arrow.up", "840 KB/s")])))
            add("meeting", readout(.notchMeetingMode, .value("in 12 min"), name: "Biology seminar", detail: "Biology seminar, 11:00"))
            add("volume", readout(.notchAppVolume, .gauge(value: "45", progress: 0.45)))
        default:
            add("music", music())
            add("button", button("Study Playlist", "", .accent))
            add("awake", readout(.notchKeepAwake, .toggle(isOn: true), detail: "Until you turn it off"))
            add("volume", readout(.notchAppVolume, .gauge(value: "45", progress: 0.45), detail: "45%. Click for each app"))
            add("meeting", readout(.notchMeetingMode, .value("in 12 min"), name: "Biology", detail: "Biology seminar, 11:00"))
            add("timer", timer)
            add("temp", readout(.cpuTemperature, .gauge(value: "54°", progress: 0.48), detail: "54°C"))
            add("network", readout(.network(flip: false, units: "dynamic"), .rows([("arrow.down", "12.4 MB/s"), ("arrow.up", "840 KB/s")])))
        }
        var views = items.map { $0.view as NSView }
        if name == "small" {
            // Stands in for a Dock, which keeps its own drawing.
            let dock = NSStackView(views: (0..<9).map { index in
                let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: ["/System/Applications/Mail.app", "/System/Applications/Notes.app", "/System/Applications/Calendar.app", "/System/Applications/Music.app", "/System/Applications/Photos.app", "/System/Applications/Reminders.app", "/System/Applications/Maps.app", "/System/Applications/Books.app", "/System/Applications/Messages.app"][index]))
                icon.widthAnchor.constraint(equalToConstant: 32).isActive = true
                return icon
            })
            dock.spacing = 6
            views.append(dock)
        }
        var x: CGFloat = 0
        let frames = views.map { view -> CGRect in
            defer { x += 90 }
            return CGRect(x: x, y: 0, width: view is NSStackView ? 340 : 84, height: 30)
        }
        return Scene(left: left, row: StudioPositionedView(views: views, frames: frames, frameProvider: { _ in frames }), right: right, retained: items)
    }

    private static func sampleFiles() -> [NotchShelfItem] {
        func picture(_ colors: [NSColor], _ size: NSSize) -> Data {
            let image = NSImage(size: size, flipped: false) { NSGradient(colors: colors)?.draw(in: $0, angle: 50); return true }
            return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        }
        let beach = picture([.systemTeal, .systemYellow, .systemOrange], NSSize(width: 160, height: 110))
        let graph = picture([.white, .systemBlue], NSSize(width: 120, height: 150))
        return [.image(id: UUID(), thumbnail: NSImage(data: beach)!, data: beach, pasteboardType: .png, displayName: "Beach.png"),
                .text(id: UUID(), value: "Lecture notes", displayName: "Notes"),
                .image(id: UUID(), thumbnail: NSImage(data: graph)!, data: graph, pasteboardType: .png, displayName: "Graph.png")]
    }

    private static func settle(_ panel: StudioSimulator) {
        let content = panel.contentView!
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        panel.display()
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(0.04))
    }

    /// The panel over a stand-in desktop, so overlap and contrast can be judged.
    private static func picture(of panel: StudioSimulator, light: Bool) -> NSBitmapImageRep {
        settle(panel)
        let content = panel.contentView!
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(content.bounds.width) * 2, pixelsHigh: Int(content.bounds.height) * 2, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = content.bounds.size
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let all = content.bounds
        (light ? NSColor(white: 0.95, alpha: 1) : NSColor(srgbRed: 0.20, green: 0.27, blue: 0.36, alpha: 1)).setFill()
        all.fill()
        for line in 0..<7 {
            (light ? NSColor(white: 0.62, alpha: 1) : NSColor(white: 1, alpha: 0.35)).setFill()
            NSRect(x: 60, y: all.height - 56 - CGFloat(line) * 17, width: all.width * [0.8, 0.86, 0.6, 0.9, 0.74, 0.82, 0.4][line], height: 6).fill()
        }
        (light ? NSColor(white: 0.99, alpha: 1) : NSColor(srgbRed: 0.10, green: 0.14, blue: 0.20, alpha: 1)).setFill()
        NSRect(x: 0, y: all.height - 33, width: all.width, height: 33).fill()
        let menu: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: light ? NSColor.black : NSColor.white]
        ("Word    File    Edit    View    Insert    Format    Tools" as NSString).draw(at: NSPoint(x: 40, y: all.height - 25), withAttributes: menu)
        content.layer!.render(in: context.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    private static func withPanel(_ body: (StudioSimulator) -> Void) {
        _ = NSApplication.shared
        MenuBarRoom.isMeasuring = false
        let defaults = UserDefaults.standard
        let keys = ["nz.caylum.touchbarstudio.notchLook", "nz.caylum.touchbarstudio.simulatorNotchStyle", "nz.caylum.touchbarstudio.simulatorTrigger", "studio.simulatorWidth"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let palette = NotchPalette.current
        defer {
            for (key, value) in zip(keys, saved) { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
            NotchPalette.current = palette
            AppSettings.clearSessionOverrides()
        }
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        AppSettings.simulatorNotchStyle = "notch"
        AppSettings.simulatorTrigger = "click"
        defaults.removeObject(forKey: "studio.simulatorWidth")
        let panel = StudioSimulator()
        panel.alphaValue = 0
        defer { panel.clear(); panel.close() }
        body(panel)
    }

    /// Sizes, order, sharing of room, the live strip and clicks.
    static func run() {
        let mini = NotchTile.Size(ideal: 80, minimum: 60, isMini: true), full = NotchTile.Size(ideal: 120, minimum: 90)
        precondition(NotchPieceLayout.columns([mini, mini, full, mini, full, mini, mini, mini]) == [[0, 1], [2], [3], [4], [5, 6], [7]],
                     "Only neighboring half-height tiles share a column")
        let frames = NotchPieceLayout.frames([mini, mini, full], shrink: 0)
        precondition(frames[0].minY > frames[1].maxY && frames[0].minX == frames[1].minX && frames[2].minX == frames[0].maxX + NotchTile.gap)
        let roomy = NotchPieceLayout.fit([[full], [full, full], []], available: 1000)
        precondition(roomy == .init(widths: [120, 245, 0], shrink: 0), "Nothing shrinks while there is room, and an empty piece takes none")
        let tight = NotchPieceLayout.fit([[full], [full, full, full], [full]], available: 580)
        precondition(tight.shrink > 0 && tight.shrink < 1 && tight.widths.reduce(0, +) + 46 <= 583, "Tiles give up spare width together: \(tight)")
        let packed = NotchPieceLayout.fit([[full], Array(repeating: full, count: 20), [full]], available: 800)
        precondition(packed.widths[0] == 90 && packed.widths[2] == 90 && packed.widths.reduce(0, +) + 46 <= 800, "Only the longest piece scrolls: \(packed)")

        let song = music(), awake = readout(.notchKeepAwake, .toggle(isOn: true), live: .awake), idle = readout(.battery, .gauge(value: "82", progress: 0.82))
        precondition(StudioSimulator.chooseLive([idle, timer, song, awake]) == (2, 1))
        precondition(StudioSimulator.chooseLive([awake, idle, timer]) == (0, 2))
        precondition(StudioSimulator.chooseLive([idle]) == (nil, nil))

        // Menu bar icons always win: a wing narrows down to its reading, then gives way.
        let least = NotchWingsView.leastWidth(for: timer)
        precondition(least > 60 && least < 110)
        precondition(StudioSimulator.wingReach(free: 400, least: least) == NotchPieceLayout.wingWidth)
        precondition(StudioSimulator.wingReach(free: least + 6.5, least: least) == floor(least + 6.5) && StudioSimulator.wingReach(free: least - 1, least: least) == 0)
        // Both sides are always the same, however lopsided the room for them is.
        precondition(StudioSimulator.evenReach((300, 24.5)) == 24 && StudioSimulator.evenReach((24.5, 300)) == 24)
        precondition(StudioSimulator.evenReach((400, 400)) == NotchPieceLayout.wingWidth && StudioSimulator.evenReach((400, 10)) == 0)
        precondition(["17:42", "0:45", "1:05:00", "in 12 min", "Keep Awake"].map(NotchWingsView.shortText) == ["17m", "45s", "1h", "12m", nil])
        let screens = [NSRect(x: 0, y: 0, width: 1512, height: 982), NSRect(x: 1512, y: 0, width: 1920, height: 1080)]
        precondition(MenuBarRoom.iconsWidth([CGRect(x: 947, y: 0, width: 30, height: 30), CGRect(x: 1400, y: 0, width: 30, height: 30)], screens: screens) == 565)
        precondition(MenuBarRoom.iconsWidth([CGRect(x: 3000, y: 0, width: 30, height: 30)], screens: screens) == 432, "The same icons, seen on the other screen")
        precondition(MenuBarRoom.iconsWidth([], screens: screens) == 0)
        // Menus count too, on either side of the camera and whichever screen reports them.
        let camera = (left: CGFloat(663), right: CGFloat(849))
        func beside(_ menus: [(CGFloat, CGFloat)]) -> [CGFloat] {
            let free = MenuBarRoom.beside(camera, menus: menus.map { CGRect(x: $0.0, y: 0, width: $0.1, height: 30) }, screen: screens[0], screens: screens)
            return [free.left, free.right]
        }
        precondition(beside([(0, 40), (40, 460)]) == [163, .greatestFiniteMagnitude])
        precondition(beside([(40, 560), (849, 70), (919, 60)]) == [63, 0], "A long menu bar carries on right of the camera")
        precondition(beside([(1552, 460)]) == [163, .greatestFiniteMagnitude], "The same menus, seen on the other screen")
        precondition(beside([(1552, 460), (2012, 300)]) == [163, 0])
        let stacked = MenuBarRoom.fromTop([NSRect(x: 0, y: 0, width: 1512, height: 982), NSRect(x: 0, y: 982, width: 1920, height: 1080)])
        precondition(stacked[1] == NSRect(x: 0, y: -1080, width: 1920, height: 1080), "A screen above the main one starts above zero")
        precondition(MenuBarRoom.iconsWidth([CGRect(x: 1400, y: -1080, width: 30, height: 30)], screens: stacked) == 520)
        checkCarrying()

        withPanel { panel in
            for look in [NotchLook.dials, .blocks] {
                AppSettings.notchLook = look.rawValue
                let scene = Self.scene("check-\(look.rawValue)")
                panel.setWingItems(left: scene.left, right: scene.right)
                panel.show(scene.row, keepStrip: false)
                panel.expandNotch(animated: false)
                settle(panel)
                let widgets = scene.retained.map { $0.view! }
                for view in widgets {
                    precondition(view.window === panel && view.bounds.width >= 40 && view.bounds.height >= NotchTile.miniHeight, "\(view.frame) is too small to read")
                }
                let onScreen = widgets.map { $0.convert($0.bounds, to: nil) }
                for (index, frame) in onScreen.enumerated() {
                    precondition(!onScreen[(index + 1)...].contains { $0.intersects(frame.insetBy(dx: 1, dy: 1)) }, "Tiles must not overlap")
                }
                let menuBar = (NSScreen.screens.first { $0.frame.minX == panel.frame.minX || $0.frame.intersects(panel.frame) }).map { NotchGeometry.current(for: $0).notchHeight } ?? 33
                precondition(onScreen.allSatisfy { $0.maxY <= panel.frame.height - menuBar }, "Tiles must stay below the menu bar")

                let sample = scene.retained[0] as! SampleItem
                var taps = 0
                sample.actions = [ItemAction(trigger: .singleTap) { taps += 1 }]
                func send(_ type: NSEvent.EventType, _ point: NSPoint, _ time: TimeInterval) {
                    panel.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time, windowNumber: panel.windowNumber,
                                                       context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
                }
                let middle = NSPoint(x: onScreen[0].midX, y: onScreen[0].midY)
                send(.leftMouseDown, middle, 1)
                send(.leftMouseUp, middle, 1.1)
                precondition(taps == 1, "A click on a tile must reach its widget")
                precondition(sample.view.accessibilityLabel() == "Music" && (sample.view.accessibilityValue() as? String) == "Midnight City by M83")

                panel.collapseNotch(animated: false)
                panel.showPeek(.left, animated: false)
                settle(panel)
                var buttons: [NSButton] = []
                func collect(_ view: NSView) {
                    if let peek = view as? NotchPeekView { buttons = peek.subviews.compactMap { $0 as? NSButton } }
                    view.subviews.forEach(collect)
                }
                collect(panel.contentView!)
                precondition(!panel.isNotchOpen && buttons.count == 3, "Pointing at the song drops one piece and leaves the rest closed")
                buttons.forEach { $0.performClick(nil) }
                precondition(sample.presses == ["previous", "play", "next"])
                withExtendedLifetime(scene.retained) {}
            }
            // One live thing is shared by both sides, and the card it drops sits between them.
            defer { MenuBarRoom.assumed = (.greatestFiniteMagnitude, .greatestFiniteMagnitude) }
            for right in [CGFloat.greatestFiniteMagnitude, 60, 24.5, 5] {
                MenuBarRoom.assumed = (300, right)
                AppSettings.notchLook = NotchLook.dials.rawValue
                let song = Self.scene("song")
                panel.setWingItems(left: song.left, right: song.right)
                panel.show(song.row, keepStrip: false)
                panel.expandNotch(animated: false)
                let wings = panel.pieces.wings
                precondition(wings.reach.left == wings.reach.right, "\(wings.reach)")
                panel.collapseNotch(animated: false)
                if right < 20 { precondition(wings.reach.left > 100 && wings.reach.right == 0 && !wings.isShared); continue }
                precondition(wings.isShared && wings.reach.left == wings.reach.right && wings.reach.right <= right && wings.reach.right > 0, "\(wings.reach)")
                withExtendedLifetime(song.retained) {}
            }
            MenuBarRoom.assumed = (.greatestFiniteMagnitude, .greatestFiniteMagnitude)
            // Going back to Classic must hand every widget back at its own size.
            let scene = Self.scene("classic")
            panel.setWingItems(left: scene.left, right: scene.right)
            panel.show(scene.row, keepStrip: false)
            panel.expandNotch(animated: false)
            AppSettings.notchLook = NotchLook.classic.rawValue
            panel.applyConfiguration()
            settle(panel)
            precondition(scene.row.bounds.height == NotchPopoverStyle.mainControlHeight && scene.left.allSatisfy { !$0.view!.isHiddenOrHasHiddenAncestor && $0.view!.frame.height <= 32 },
                         "Classic keeps its own layout after switching back")
            withExtendedLifetime(scene.retained) {}
        }
        print("PASS: notch pieces share room, keep tiles apart and below the menu bar, pass clicks through and hand widgets back to Classic.")
    }

    private static func widget(_ type: String, _ id: String, _ zone: String? = nil, _ extra: [String: Any] = [:]) -> [String: Any] {
        var item: [String: Any] = ["type": type, "studioId": id]
        if let zone { item["notchZone"] = zone }
        return item.merging(extra) { $1 }
    }

    /// The notch as Studio holds it open, with a layout being edited.
    private static func withStudio(_ layout: [[String: Any]], look: NotchLook = .dials, _ body: (TouchBarController, StudioSimulator) -> Void) {
        let controller = TouchBarController.shared
        let before = controller.jsonItems
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        let measures = MenuBarRoom.isMeasuring
        // Put back exactly, so a setting nobody chose stays unset.
        let keys = ["nz.caylum.touchbarstudio.notchLook", "nz.caylum.touchbarstudio.simulatorNotchStyle"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        AppSettings.simulatorNotchStyle = "notch"
        AppSettings.notchLook = look.rawValue
        MenuBarRoom.isMeasuring = false
        controller.createAndUpdatePreset(newJsonItems: try! JSONSerialization.data(withJSONObject: layout).barItemDefinitions()!)
        let panel = controller.editorNotch!
        panel.alphaValue = 0
        defer {
            panel.setStudioKeepOpen(false)
            controller.endEditorPreview()
            controller.clearSimulatorIfPresent()
            for (key, value) in zip(keys, saved) { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
            MenuBarRoom.isMeasuring = measures
            AppSettings.setSimulatorModeForSessionOnly("bottom")
            controller.createAndUpdatePreset(newJsonItems: before)
            controller.clearSimulatorIfPresent()
        }
        panel.setStudioKeepOpen(true)
        precondition(controller.previewEditorLayout(layout, persistent: true))
        wait(0.8)
        body(controller, panel)
    }
    private static func wait(_ time: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(time)) }

    /// A widget carried onto the notch, along it, into a group and off it again.
    private static func checkCarrying() {
        let shelf = widget("notchFileShelf", "shelf", "rightWing")
        let inGroup: [[String: Any]] = [["type": "staticButton", "title": "One"]]
        let layout = [widget("battery", "battery"), widget("darkMode", "dark"), widget("sleep", "sleep"), widget("group", "group", nil, ["title": "More", "items": inGroup]),
                      widget("notchPin", "pin", "leftWing"), widget("notchAirDrop", "airdrop", "rightWing")]
        withStudio(layout) { controller, panel in checkCarrying(controller, panel, layout: layout, shelf: shelf) }
    }

    private static func checkCarrying(_ controller: TouchBarController, _ panel: StudioSimulator, layout: [[String: Any]], shelf: [String: Any]) {
        var events: [[String: Any]] = []
        panel.onStudioNotchEvent = { events.append($0) }
        let pieces = panel.pieces
        func center(_ id: String) -> NSPoint { panel.tileCenter(id)! }
        func order(_ ids: String...) -> Bool { zip(ids, ids.dropFirst()).allSatisfy {
            // Short tiles are stacked, the first on top.
            let a = center($0), b = center($1)
            return a.x == b.x ? a.y > b.y : a.x < b.x
        } }
        func isDrawn(_ id: String) -> Bool { controller.itemView(forStudioId: id)!.alphaValue == 1 }
        precondition(order("pin", "battery", "dark", "sleep", "group", "airdrop"),
                     "\(["pin", "battery", "dark", "sleep", "group", "airdrop"].map { ($0, panel.tileCenter($0)) })")

        // New: snaps in beside AirDrop however far along the notch the mouse is.
        let away = NSPoint(x: center("battery").x, y: panel.frame.minY - 400), near = center("battery")
        let airDropBefore = center("airdrop")
        precondition(panel.pickUp(id: "shelf", item: shelf, name: "File Shelf", symbol: "tray", home: ["zone": "rightWing", "beforeId": "airdrop"], groups: ["group"], at: away))
        precondition(pieces.gap == nil && pieces.right.isWelcoming, "Its section lights up before it gets there")
        panel.moveCarry(to: near)
        precondition(pieces.gap?.zone == 2 && pieces.gap?.index == 0 && center("airdrop").x > airDropBefore.x, "Its own section opens up for it")
        panel.moveCarry(to: away)
        precondition(pieces.gap == nil, "Moving away closes the gap again")
        panel.moveCarry(to: center("group"))
        let groupSpot = center("group")
        precondition(pieces.gap == nil && panel.putDown(at: groupSpot) == .group("group"), "Held over a group, it goes in there instead")
        precondition(controller.previewEditorLayout(layout, persistent: true))

        precondition(panel.pickUp(id: "shelf", item: shelf, name: "File Shelf", symbol: "tray", home: ["zone": "rightWing", "beforeId": "airdrop"], groups: [], at: away))
        precondition(panel.putDown(at: near) == .place(zone: 2, before: "airdrop"))
        precondition(pieces.gap != nil, "The gap waits for the new layout")
        let withShelf = Array(layout.dropLast()) + [shelf, layout.last!]
        precondition(controller.previewEditorLayout(withShelf, persistent: true))
        precondition(pieces.gap == nil && !isDrawn("shelf") && order("group", "shelf", "airdrop"))
        wait(1.1)
        precondition(isDrawn("shelf") && pieces.arrivingID == nil, "The real tile takes over once the widget has landed")

        // Already there: follows the mouse, and the others make way for it.
        func send(_ type: NSEvent.EventType, _ point: NSPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        let start = center("battery")
        send(.leftMouseDown, start)
        send(.leftMouseDragged, NSPoint(x: start.x + 8, y: start.y))
        precondition(pieces.liftedID == "battery" && !isDrawn("battery") && pieces.gap?.zone == 1)
        for _ in 0..<12 { send(.leftMouseDragged, NSPoint(x: center("sleep").x + 16, y: center("sleep").y)) }
        precondition(order("dark", "sleep"))
        send(.leftMouseUp, NSPoint(x: center("sleep").x + 16, y: center("sleep").y))
        let target = events.last?["target"] as? [String: Any]
        precondition(events.last?["type"] as? String == "move" && target?["zone"] as? String == "bar" && target?["beforeId"] as? String == "group", "\(events)")
        let moved = [withShelf[1], withShelf[2], withShelf[0]] + withShelf.dropFirst(3)
        precondition(controller.previewEditorLayout(moved, persistent: true) && order("dark", "sleep", "battery", "group"))
        wait(1.1)
        precondition(isDrawn("battery"))

        // Put back where it was: that is a click, not a change.
        events = []
        let home = center("dark")
        send(.leftMouseDown, home)
        send(.leftMouseDragged, NSPoint(x: home.x + 7, y: home.y))
        send(.leftMouseUp, home)
        precondition(events.map { $0["type"] as? String } == ["select"], "\(events)")

        // Thrown off the notch. If Studio keeps it after all, it comes back.
        events = []
        send(.leftMouseDown, home)
        send(.leftMouseDragged, away)
        send(.leftMouseUp, away)
        precondition(events.map { $0["type"] as? String } == ["remove"] && !isDrawn("dark"))
        wait(1.9)
        precondition(isDrawn("dark") && pieces.liftedID == nil)

        // Escape sends it back, and tells Studio which one is outlined.
        events = []
        send(.leftMouseDown, home)
        send(.leftMouseDragged, away)
        NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                                         characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!, atStart: true)
        if let key = NSApp.nextEvent(matching: .keyDown, until: Date().addingTimeInterval(1), inMode: .default, dequeue: true) { NSApp.sendEvent(key) }
        send(.leftMouseUp, away)
        precondition(events.map { $0["type"] as? String } == ["pick"] && events[0]["studioId"] as? String == "dark" && pieces.liftedID == nil, "\(events)")

        // A display above this one is not the notch.
        precondition(panel.pickUp(id: "shelf", item: shelf, name: "File Shelf", symbol: "tray", home: ["zone": "rightWing", "beforeId": "airdrop"], groups: [], at: near))
        precondition(panel.putDown(at: NSPoint(x: near.x, y: NotchGeometry.activeScreen()!.frame.maxY + 200)) == nil)
        precondition(DesignerWindowController.notchRoom(windowTop: 950, notchBottom: 820) == 140 && DesignerWindowController.notchRoom(windowTop: 800, notchBottom: 820) == 0)

        // A File Shelf tray left open on a pinned notch gives way to the widgets.
        panel.setStudioKeepOpen(false)
        panel.expandNotch(animated: false, byHotkey: false)
        panel.openShelfTray()
        precondition(pieces.mode == .tray)
        panel.setStudioKeepOpen(true)
        precondition(pieces.mode == .open && controller.previewEditorLayout(moved, persistent: true) && panel.tileCenter("dark") != nil)

        // A setup being tried can be looked at, not changed.
        wait(0.6)
        events = []
        panel.isLookOnly = true
        let tried = center("dark")
        send(.leftMouseDown, tried)
        send(.leftMouseDragged, NSPoint(x: tried.x, y: tried.y - 300))
        send(.leftMouseUp, NSPoint(x: tried.x, y: tried.y - 300))
        precondition(events.isEmpty && pieces.liftedID == nil && isDrawn("dark"), "\(events)")
        var menus = 0
        let menuOpened = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            menus += 1
            let menu = note.object as? NSMenu
            RunLoop.main.perform(inModes: [.eventTracking, .default]) { menu?.cancelTracking() }
        }
        defer { NotificationCenter.default.removeObserver(menuOpened) }
        send(.rightMouseDown, tried)
        precondition(events.isEmpty && menus == 0, "A setup being tried has no edit menu")
        precondition(panel.selectsInsteadOfActing(controller.itemView(forStudioId: "dark")!) && events.isEmpty, "Nor can VoiceOver pick or run anything in it")
        panel.isLookOnly = false
        send(.rightMouseDown, tried)
        precondition(events.compactMap { $0["type"] as? String } == ["pick"] && menus == 1, "Editing in Studio keeps its menu: \(events) \(menus)")

        // Saving, or another app coming forward, leaves the layout being edited on the notch.
        let shown = controller.jsonItems.count
        controller.reloadStandardConfig()
        precondition(controller.isPreviewingEditorLayout && controller.jsonItems.count == shown && panel.tileCenter("dark") != nil)

        // A group someone left open on the notch does not keep Studio out.
        controller.enterSubmenu(controller.jsonItems, studioId: "group")
        precondition(!controller.navigationStack.isEmpty && controller.previewEditorLayout(moved, persistent: true))
        precondition(controller.navigationStack.isEmpty && controller.jsonItems.count == moved.count && panel.tileCenter("dark") != nil)

        // A crowded middle scrolls to where a new widget goes. What has scrolled away takes no drops.
        let crowd = (0..<34).map { widget("battery", "b\($0)") } + [widget("group", "far", nil, ["title": "Far", "items": [["type": "staticButton", "title": "One"]]]), widget("notchAirDrop", "airdrop", "rightWing")]
        precondition(controller.previewEditorLayout(crowd, persistent: true))
        wait(0.8)
        let far = pieces.plannedFrame(of: "far")!
        precondition(far.minX > pieces.middle.frame.maxX && pieces.group(at: NSPoint(x: far.midX, y: far.midY), among: ["far"]) == nil, "A group out of sight takes no drops")
        precondition(panel.pickUp(id: "last", item: widget("sleep", "last"), name: "Sleep", symbol: "moon", home: ["zone": "bar"], groups: ["far"], at: away))
        panel.moveCarry(to: center("airdrop"))
        wait(0.8)
        precondition(pieces.middle.frame.contains(NSPoint(x: pieces.gapFrame!.midX, y: pieces.gapFrame!.midY)), "The place it will land has scrolled into view: \(pieces.gapFrame!) in \(pieces.middle.frame), scrolled \(pieces.middle.offset) of \(pieces.middle.scrollRoom), \(String(describing: pieces.gap))")
        panel.cancelCarry()

        // Inside a group there is one row and nothing on the sides.
        precondition(controller.previewEditorLayout([widget("sleep", "inner")], persistent: true, isGroup: true))
        precondition(pieces.left.frame.width == 0 && pieces.right.frame.width == 0 && pieces.middle.frame.width > 0)
        precondition(controller.previewEditorLayout([], persistent: true, isGroup: true) && panel.isVisible && panel.heldOpenForStudio && pieces.middle.frame.width > 0,
                     "An empty group is still a place to drop things")
        print("PASS: widgets snap into their section, make room, land, go into groups, move along the notch and come off it.")
    }

    /// Frames of a widget being carried, for looking at the movement without a mouse.
    static func film(to path: String) {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        defer { AppSettings.clearSessionOverrides() }
        let layout = [widget("appButton", "safari", nil, ["bundleId": "com.apple.Safari"]), widget("notchKeepAwake", "awake"),
                      widget("cpu", "cpu"), widget("battery", "battery"), widget("group", "group", nil, ["title": "More", "items": [["type": "staticButton", "title": "One"]]]),
                      widget("music", "music", "leftWing"), widget("notchPin", "pin", "leftWing"), widget("notchAirDrop", "airdrop", "rightWing")]
        for look in [NotchLook.dials, .blocks] {
            withStudio(layout, look: look) { controller, panel in
                var number = 0
                func shot(_ name: String) {
                    number += 1
                    let notch = picture(of: panel, light: false)
                    let ghosts = NSApp.windows.filter { $0.isVisible && $0.level.rawValue == panel.level.rawValue + 1 && $0.ignoresMouseEvents }
                    NSGraphicsContext.saveGraphicsState()
                    let context = NSGraphicsContext(bitmapImageRep: notch)!
                    NSGraphicsContext.current = context
                    for ghost in ghosts {
                        context.cgContext.saveGState()
                        context.cgContext.translateBy(x: ghost.frame.minX - panel.frame.minX, y: ghost.frame.minY - panel.frame.minY)
                        ghost.contentView!.layer!.render(in: context.cgContext)
                        context.cgContext.restoreGState()
                    }
                    NSGraphicsContext.restoreGraphicsState()
                    try! notch.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(String(format: "%@-%02d-%@.png", look.rawValue, number, name)))
                }
                func glide(_ from: NSPoint, _ to: NSPoint, _ move: (NSPoint) -> Void) {
                    for step in 1...12 { move(NSPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 12, y: from.y + (to.y - from.y) * CGFloat(step) / 12)); wait(0.012) }
                }
                let area = panel.frame
                let away = NSPoint(x: area.midX - 260, y: area.minY - 60), edge = NSPoint(x: area.midX - 200, y: panel.tileCenter("battery")!.y - 70)
                let new = widget("pomodoro", "timer", nil, ["workTime": 1500, "restTime": 300])
                shot("before")
                _ = panel.pickUp(id: "timer", item: new, name: "Focus Timer", symbol: "timer", home: ["zone": "bar", "beforeId": "cpu"], groups: ["group"], at: away)
                glide(away, edge, panel.moveCarry)
                shot("near")
                for index in 1...4 { wait(0.05); shot("snapping\(index)") }
                wait(0.4)
                shot("held")
                _ = panel.putDown(at: edge)
                var next = layout
                next.insert(new, at: 2)
                _ = controller.previewEditorLayout(next, persistent: true)
                wait(0.7)
                shot("landed")
                func send(_ type: NSEvent.EventType, _ point: NSPoint) {
                    panel.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
                }
                let from = panel.tileCenter("timer")!, over = NSPoint(x: panel.tileCenter("safari")!.x - 10, y: from.y - 14)
                send(.leftMouseDown, from)
                glide(from, over) { send(.leftMouseDragged, $0) }
                shot("moving")
                wait(0.4)
                shot("moved")
                let group = panel.tileCenter("group")!
                glide(over, group) { send(.leftMouseDragged, $0) }
                send(.leftMouseDragged, panel.tileCenter("group")!)
                wait(0.4)
                shot("over-group")
                glide(group, NSPoint(x: group.x, y: area.minY - 60)) { send(.leftMouseDragged, $0) }
                shot("off")
                panel.cancelCarry()
                wait(0.7)
                shot("escaped")
            }
        }
        print("PASS: filmed a widget being carried to \(path)")
    }

    static func render(to path: String) {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        withPanel { panel in
            func save(_ name: String, light: Bool = false) {
                try! picture(of: panel, light: light).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
            }
            NotchShelfStore.shared.setItems(sampleFiles(), from: panel)
            defer { NotchShelfStore.shared.setItems([], from: panel) }
            for look in [NotchLook.dials, .blocks] {
                AppSettings.notchLook = look.rawValue
                for palette in NotchPalette.all {
                    NotchPalette.current = palette
                    for name in palette.id == "tide" ? ["everyday", "small", "crowded"] : ["everyday"] {
                        let scene = Self.scene(name)
                        defer { withExtendedLifetime(scene.retained) {} }
                        panel.setWingItems(left: scene.left, right: scene.right)
                        panel.show(scene.row, keepStrip: false)
                        panel.refreshPalette()
                        panel.expandNotch(animated: false)
                        save("\(look.rawValue)-\(palette.id)-\(name)", light: palette.id == "daybreak")
                        guard name == "everyday" else { continue }
                        panel.openShelfTray()
                        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
                        save("\(look.rawValue)-\(palette.id)-tray", light: palette.id == "daybreak")
                        panel.collapseNotch(animated: false)
                        save("\(look.rawValue)-\(palette.id)-resting", light: palette.id == "daybreak")
                        panel.showPeek(.left, animated: false)
                        save("\(look.rawValue)-\(palette.id)-peek", light: palette.id == "daybreak")
                        panel.showPeek(.right, animated: false)
                        save("\(look.rawValue)-\(palette.id)-peek-timer", light: palette.id == "daybreak")
                    }
                }
            }
        }
        withPanel { panel in
            AppSettings.notchLook = NotchLook.dials.rawValue
            defer { MenuBarRoom.assumed = (.greatestFiniteMagnitude, .greatestFiniteMagnitude) }
            for (index, name) in ["song", "timer", "awake", "everyday"].enumerated() {
                NotchPalette.current = NotchPalette.all[index % NotchPalette.all.count]
                for room in [CGFloat(24.5), 60, 400] {
                    MenuBarRoom.assumed = (400, room)
                    let scene = Self.scene(name)
                    defer { withExtendedLifetime(scene.retained) {} }
                    panel.setWingItems(left: scene.left, right: scene.right)
                    panel.show(scene.row, keepStrip: false)
                    panel.refreshPalette()
                    panel.expandNotch(animated: false)
                    panel.collapseNotch(animated: false)
                    try! picture(of: panel, light: false).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("even-\(name)-\(Int(room)).png"))
                    guard name == "song" else { continue }
                    panel.showPeek(.left, animated: false)
                    try! picture(of: panel, light: false).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("even-\(name)-\(Int(room))-card.png"))
                }
            }
        }
        print("PASS: rendered the notch in pieces to \(path)")
    }
}
#endif
