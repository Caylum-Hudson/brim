#if STUDIO_SELF_TEST
import Cocoa

/// Pictures and checks for the notch in pieces, with made-up widget values so
/// every run looks the same.
enum NotchPieceChecks {
    class SampleItem: CustomButtonTouchBarItem {
        var sample: NotchReadout { didSet { noteReadoutChanged() } }
        init(_ id: String, _ sample: NotchReadout) {
            self.sample = sample
            super.init(identifier: .init("pieces.\(id)"), title: sample.name)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override var notchReadout: NotchReadout { sample }
    }

    static func readout(_ type: ItemType, _ kind: NotchReadout.Kind, name: String? = nil, detail: String? = nil) -> NotchReadout {
        let identity = type.notchIdentity
        return NotchReadout(symbol: identity.symbol, image: nil, name: name ?? identity.name, tint: identity.tint, kind: kind, detail: detail, glass: identity.glass)
    }

    static let artwork = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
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
                detail: "Midnight City · M83")
    }
    private static let timer = readout(.pomodoro(workTime: 1500, restTime: 300), .gauge(value: "17:42", progress: 0.71), detail: "Time to focus")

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
        case "awake": add("awake", readout(.notchKeepAwake, .toggle(isOn: true), detail: "Until you turn it off"))
        case "soon": add("meeting", readout(.notchMeetingMode, .value("in 3 min"), name: "Biology", detail: "Biology seminar, 11:00"))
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

    /// What clicking Add gives for fourteen widgets picked in a jumbled order (weather, AirDrop, Mute,
    /// Battery, Clipboard, Music, Clock, Keep Awake, Pin, System Monitor, File Shelf, Focus Timer,
    /// App Mixer, Capture area), as notchSnap.js and notchColumns.js arrange them. `true` keeps a whole place.
    private static let added: [[(String, Bool)]] = [
        [("notchProfile", false), ("notchPin", false), ("music", false), ("notchAppVolume", false), ("mute", false)],
        [("notchKeepAwake", false), ("pomodoro", false), ("timeButton", false), ("weather", false), ("captureArea", false), ("systemMonitor", false), ("battery", false)],
        [("notchFileShelf", false), ("notchAirDrop", false), ("notchClipboard", false)],
    ]

    private static func addedScene() -> Scene {
        let samples: [String: NotchReadout] = [
            "weather": readout(.weather(interval: 600, units: "", api_key: "", icon_type: "", city: ""), .value("19°"), detail: "Partly cloudy"),
            "mute": NotchReadout(symbol: "speaker.wave.2.fill", image: nil, name: "Mute", tint: .accent, kind: .toggle(isOn: false), detail: nil),
            "battery": readout(.battery, .gauge(value: "82", progress: 0.82)),
            "notchClipboard": readout(.notchClipboard, .value("24"), detail: "Last copied: Lecture notes"),
            "music": music(),
            "timeButton": readout(.timeButton(formatTemplate: "HH:mm", timeZone: nil, locale: nil), .value("10:24"), detail: "Friday 25 December"),
            "notchKeepAwake": readout(.notchKeepAwake, .toggle(isOn: false)),
            "notchPin": readout(.notchPin, .toggle(isOn: false), detail: "Keep the notch open"),
            "systemMonitor": readout(.systemMonitor(metrics: []), .gauges([.init(symbol: "cpu.fill", name: "CPU", value: "23", progress: 0.23),
                                                                           .init(symbol: "memorychip.fill", name: "Memory", value: "64", progress: 0.64),
                                                                           .init(symbol: "display", name: "GPU", value: "12", progress: 0.12)])),
            "pomodoro": timer,
            "notchAppVolume": readout(.notchAppVolume, .gauge(value: "45", progress: 0.45)),
            "captureArea": NotchReadout(symbol: "camera.viewfinder", image: nil, name: "Capture area", tint: .accent, kind: .action, detail: nil),
        ]
        var items: [NSTouchBarItem] = []
        let zones = added.map { zone in
            zone.map { name, alone -> NSTouchBarItem in
                let id = NSTouchBarItem.Identifier("pieces.added.\(name)")
                let item: NSTouchBarItem
                switch name {
                case "notchProfile":
                    let profile = NotchProfileBarItem(identifier: id)
                    profile.notchIdentity = ItemType.notchProfile.notchIdentity
                    item = profile
                case "notchFileShelf": item = NotchFileShelfBarItem(identifier: id)
                case "notchAirDrop": item = NotchAirDropBarItem(identifier: id)
                default: item = SampleItem("added.\(name)", samples[name]!)
                }
                item.view!.notchKeepsPlace = alone
                items.append(item)
                return item
            }
        }
        let views = zones[1].map { $0.view! }
        let frames = views.indices.map { CGRect(x: CGFloat($0) * 90, y: 0, width: 84, height: 30) }
        return Scene(left: zones[0], row: StudioPositionedView(views: views, frames: frames, frameProvider: { _ in frames }), right: zones[2], retained: items)
    }

    static func sampleFiles() -> [NotchShelfItem] {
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

    /// The open shelf with one large pile and two files, then with ten places scrolled part way.
    static func renderShelfPiles(_ panel: StudioSimulator, pop: (NSViewController, String) -> Void, shot: (String) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-picture-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let colors: [[NSColor]] = [[.systemTeal, .systemYellow], [.systemIndigo, .systemPink], [.systemGreen, .systemBlue], [.systemOrange, .systemRed]]
        let pictures = colors.map { pair -> Data in
            let image = NSImage(size: NSSize(width: 160, height: 120), flipped: false) { NSGradient(colors: pair)?.draw(in: $0, angle: 50); return true }
            return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        }
        func files(_ folder: String, _ names: [String]) -> [NotchShelfItem] {
            let directory = root.appendingPathComponent(folder)
            try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return names.enumerated().map { number, name in
                let url = directory.appendingPathComponent(name)
                try! (name.hasSuffix(".png") ? pictures[number % pictures.count] : Data("Made-up notes".utf8)).write(to: url)
                return .file(id: UUID(), url: url, icon: NSWorkspace.shared.icon(forFile: url.path), displayName: name)
            }
        }
        let shelf = panel.pieces.trayShelf
        // A pointer resting on the open shelf keeps it from closing while the pictures are taken.
        panel.pointerLocation = { NSPoint(x: panel.frame.midX, y: panel.frame.maxY - 60) }
        panel.removeAllMonitors()
        NotchShelfStore.shared.setItems([], from: panel)
        defer { NotchShelfStore.shared.setItems([], from: panel) }
        /// Draws once to ask for the previews, then again when they have arrived.
        func show(_ name: String) {
            panel.pieces.layoutTray()
            settle(panel)
            shelf.needsDisplay = true
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            shelf.needsDisplay = true
            settle(panel)
            shot(name)
        }
        /// The pile's grid, with some files selected once their pictures have had time to arrive.
        func open(_ name: String, selected: [Int]) {
            guard let pile = shelf.items.first.flatMap({ NotchShelfStore.shared.piles[$0.id] }) else { return }
            let grid = shelf.makePileGrid(pile)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: grid.view.frame.size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView!.addSubview(grid.view)
            window.contentView!.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            grid.checkGrid.selectionIndexPaths = Set(selected.map { IndexPath(item: $0, section: 0) })
            grid.view.removeFromSuperview()
            pop(grid, name)
        }
        let long = [2: "Sunrise over the harbour from the ridge.png", 7: "Group photo at the field station, final edit.png", 9: "Screenshot 2026-12-24 at 10.24.51 am.png"]
        shelf.addItems(files("Photos", (1...412).map { long[$0] ?? "IMG_\($0).png" }))
        shelf.addItems(files("Desktop", ["Poster.png"]))
        shelf.addItems(files("Documents", ["Notes.txt"]))
        panel.openShelfTray()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        show("pile")
        open("grid", selected: [1, 2, 7])

        shelf.clearAll()
        for name in ["Map.png", "Tickets.txt"] { shelf.addItems(files("Desktop", [name])) }
        shelf.addItems(files("Holiday 2026", (1...1234).map { "DSC_\($0).png" }))
        shelf.addItems(files("Desktop", ["Budget.txt"]))
        shelf.addItems(files("Receipts", ["a.txt", "b.txt"]))
        for name in ["Poster.png", "Quarterly report final.txt", "Cover.png", "Notes.txt"] { shelf.addItems(files("Documents", [name])) }
        shelf.addItems(files("Screens", (1...40).map { "Screen \($0).png" }))
        show("scrolled-end")
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 150, wheel2: 0, wheel3: 0)!
        shelf.scrollWheel(with: NSEvent(cgEvent: event)!)
        shelf.forgetHover()
        show("scrolled")
        shelf.clearAll()
        shelf.addItems(files("Scans", ["Scan 1.png", "Scan 2.png", "Lab results, page three.txt"]))
        open("grid-small", selected: [])
        panel.collapseNotch(animated: false)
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

    static func withPanel(_ body: (StudioSimulator) -> Void) {
        _ = NSApplication.shared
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

    /// Sizes, order, sharing of room, a closed notch that shows nothing, and clicks.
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

        checkRowMotion()
        checkPopUpFoldsAway()
        checkClassicTakesOnlyItsOwn()
        checkColumns()
        checkCarrying()
        checkHeight()
        checkPlacement()
        checkShelfResizes()
        checkShelfPiles()
        checkShelfPileGrid()
        checkMusic()
        checkShelfStaysOpen()
        checkGlass()
        checkGlassPopover()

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
                settle(panel)
                checkClosed(panel, sample: sample)
                withExtendedLifetime(scene.retained) {}
            }
            // Whatever is running, nothing is drawn beside the camera and the menu bar there stays clickable.
            for name in ["song", "timer", "awake", "soon"] {
                AppSettings.notchLook = NotchLook.dials.rawValue
                let scene = Self.scene(name)
                panel.setWingItems(left: scene.left, right: scene.right)
                panel.show(scene.row, keepStrip: false)
                panel.expandNotch(animated: false)
                settle(panel)
                let pieces = panel.pieces
                let top = pieces.bounds.height - pieces.metrics.menuHeight
                precondition(pieces.subviews.allSatisfy { $0.isHidden || $0.frame.maxY <= top }, "Everything opens below the menu bar")
                precondition(scene.left.allSatisfy { $0.view!.isDescendant(of: pieces.left) }, "The layout's name is a tile like any other")
                let beside = NSPoint(x: pieces.bounds.midX - pieces.metrics.cameraWidth / 2 - 30, y: top + 12)
                precondition(!pieces.contains(beside) && !pieces.contains(NSPoint(x: pieces.bounds.width - beside.x, y: beside.y)))
                if pieces.metrics.hasCamera { precondition(pieces.contains(NSPoint(x: pieces.bounds.midX, y: top + 12))) }
                panel.collapseNotch(animated: false)
                checkClosed(panel, sample: scene.retained[0] as! SampleItem)
                withExtendedLifetime(scene.retained) {}
            }
            // Stats stop completely while the notch is closed, and start again with it.
            if !StudioHardware.hasPhysicalTouchBar {
                func waits(until isSampling: Bool) -> Bool {
                    let limit = Date().addingTimeInterval(4)
                    while SystemMetrics.isSampling != isSampling, Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
                    return SystemMetrics.isSampling == isSampling
                }
                _ = BrimActivityGate.shared
                panel.expandNotch(animated: false)
                SystemMetrics.startMonitoring(.ram)
                precondition(waits(until: true))
                panel.collapseNotch(animated: false)
                precondition(waits(until: false), "A closed notch must not keep reading stats")
                panel.expandNotch(animated: false)
                precondition(waits(until: true), "Opening the notch must start the stats again")
                SystemMetrics.stopMonitoring(.ram)
                precondition(waits(until: false))
            }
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

    /// Going to Classic with other widgets leaves only those on the sides.
    private static func checkClassicTakesOnlyItsOwn() {
        withPanel { panel in
            func items(_ name: String) -> [SampleItem] { ["left", "right"].map { SampleItem("\(name).\($0)", readout(.darkMode, .action, name: name)) } }
            let old = items("Old"), new = items("New")
            func show(_ look: NotchLook, _ items: [SampleItem]) {
                AppSettings.notchLook = look.rawValue
                panel.applyConfiguration()
                panel.setWingItems(left: [items[0]], right: [items[1]])
                panel.show(NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 30)), keepStrip: false)
                panel.expandNotch(animated: false)
                panel.removeAllMonitors()
                settle(panel)
            }
            for look in [NotchLook.glass, .dials, .blocks] {
                // The widgets change while the notch is closed, and the look with them.
                show(look, old)
                panel.collapseNotch(animated: false)
                AppSettings.notchLook = NotchLook.classic.rawValue
                panel.setWingItems(left: [new[0]], right: [new[1]])
                show(.classic, new)
                precondition(old.allSatisfy { $0.view.window == nil }, "\(look): an old widget is still on the notch in Classic")
                for item in new {
                    let middle = item.view.convert(NSPoint(x: item.view.bounds.midX, y: item.view.bounds.midY), to: nil)
                    precondition(panel.contentView!.hitTest(middle) === item.view, "\(look): a click in Classic reaches the widget that is there")
                }
                // With the same widgets, Classic takes them all back.
                show(look, new)
                show(.classic, new)
                precondition(new.allSatisfy { $0.view.window === panel && !$0.view.isHiddenOrHasHiddenAncestor }, "\(look): Classic keeps its widgets")
                panel.collapseNotch(animated: false)
            }
        }
        print("PASS: Classic shows only the widgets it has now.")
    }

    /// A second click on a widget folds its pop-up back up. The pop-up is the kind widgets use,
    /// which closes by itself on a press anywhere else, and the clicks go the way real ones do.
    private static func checkPopUpFoldsAway() {
        withPanel { panel in
            let item = SampleItem("mixer", readout(.darkMode, .action, name: "Mixer"))
            let other = SampleItem("other", readout(.darkMode, .action, name: "Other"))
            // A real click by whoever is at this Mac closes the pop-up as well. That round is done again.
            var realClicks = 0
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in realClicks += 1 }
            defer { monitor.map(NSEvent.removeMonitor) }
            func round(_ look: NotchLook) -> String? {
                AppSettings.notchLook = look.rawValue
                panel.applyConfiguration()
                var shown: NotchPopover?
                var opened = 0
                item.actions = [ItemAction(trigger: .singleTap) { [weak item] in
                    if let shown, shown.isShown { return shown.performClose(nil) }
                    guard let view = item?.view else { return }
                    let popover = NotchPopover()
                    NotchPopoverStyle.dress(popover)
                    popover.behavior = .transient
                    popover.contentViewController = NotchPopoverChecks.samples().first { $0.name == "keep-awake-active" }!.make()
                    popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
                    NotchPopoverRegistry.shared.register(popover, activity: .quickPopover)
                    shown = popover
                    opened += 1
                }]
                panel.setWingItems(left: [item], right: [other])
                panel.show(NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 30)), keepStrip: false)
                panel.expandNotch(animated: false)
                settle(panel)
                panel.removeAllMonitors()
                func send(_ type: NSEvent.EventType, on view: NSView) {
                    let at = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
                    guard let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: Date().addingTimeInterval(1), inMode: .default, dequeue: true) else {
                        preconditionFailure("The click never came")
                    }
                    NSApp.sendEvent(event)
                }
                func click(_ view: NSView) { send(.leftMouseDown, on: view); wait(0.05); send(.leftMouseUp, on: view) }
                let widget = item.view
                guard panel.contentView!.hitTest(widget.convert(NSPoint(x: widget.bounds.midX, y: widget.bounds.midY), to: nil)) === widget else { return "nothing lies over the widget" }
                click(widget)
                guard shown?.isShown == true && opened == 1 else { return "a click opens the pop-up, \(opened) opened, notch open: \(panel.isNotchOpen)" }
                wait(0.6)
                click(widget)
                guard shown?.isShown == false && opened == 1 else { return "a second click must fold the pop-up up, and not open it again" }
                wait(0.6)
                guard !NotchPopover.anyMoving && !NotchPopoverRegistry.shared.hasShownPopover && panel.isNotchOpen else { return "only the pop-up goes" }
                click(widget)
                guard shown?.isShown == true && opened == 2 else { return "a third click opens it again" }
                // While it is still on its way in, as an impatient hand would.
                wait(0.08)
                click(widget)
                guard shown?.isShown == false && opened == 2 else { return "a quick second click counts as well" }
                wait(0.5)
                click(widget)
                wait(0.5)
                click(other.view)
                guard shown?.isShown == false && opened == 3 else { return "a click on another widget still closes it" }
                guard NotchPopover.anyMoving else { return "one closed by macOS folds up too" }
                wait(0.5)
                return nil
            }
            for look in [NotchLook.glass, .dials, .classic] {
                for turn in 1...4 {
                    let before = realClicks
                    let problem = round(look)
                    panel.collapseNotch(animated: false)
                    wait(0.4)
                    guard let problem else { break }
                    precondition(realClicks != before && turn < 4, "\(look): \(problem)")
                }
            }
        }
        print("PASS: Clicking a widget again folds its pop-up up.")
    }

    /// Compare the actual model frames on either side of a turn, without waiting on the display.
    private static func checkRowMotion() {
        let before = NotchMotion.forcesReduced
        defer { NotchMotion.forcesReduced = before }
        NotchMotion.forcesReduced = false

        func layerCount(_ layer: CALayer) -> Int {
            1 + (layer.mask.map(layerCount) ?? 0) + (layer.sublayers ?? []).map(layerCount).reduce(0, +)
        }

        withPanel { panel in
            let scene = Self.scene("classic")
            defer { withExtendedLifetime(scene.retained) {} }
            for look in NotchLook.allCases {
                AppSettings.notchLook = look.rawValue
                panel.applyConfiguration()
                panel.setWingItems(left: scene.left, right: scene.right)
                panel.show(scene.row, keepStrip: false)
                panel.removeAllMonitors()
                panel.expandNotch(animated: false)
                let pieces = panel.pieces
                func frames() -> [NSRect] { look.isPieces ? pieces.motionBodies : [panel.classicMotionBody!].filter { !$0.isEmpty } }
                func tick(_ time: CFTimeInterval) {
                    if look.isPieces { pieces.tickRow(time) }
                    else { panel.tickClassic(time) }
                }
                func checkCeiling() {
                    let screen = NotchGeometry.activeScreen()!
                    let geometry = NotchGeometry.current(for: screen)
                    let top = panel.contentView!.bounds.height - geometry.notchHeight
                    let center = panel.contentView!.bounds.midX
                    for frame in frames() where frame.maxY > top + 0.5 {
                        precondition(frame.minX >= center - geometry.notchWidth / 2 - 1 &&
                                     frame.maxX <= center + geometry.notchWidth / 2 + 1, "\(look): \(frame) covers the menu bar")
                    }
                }
                let final = frames()
                if look.isPieces { precondition(pieces.coveredFrames == pieces.plannedRowFrames) }
                panel.collapseNotch(animated: false)
                let closed = layerCount(panel.contentView!.layer!)
                panel.expandNotch(animated: true)
                func modules(in view: NSView) -> [NotchGlassView] {
                    (view as? NotchGlassView).map { [$0] } ?? view.subviews.flatMap(modules)
                }
                for _ in 0..<16 {
                    tick(0.01)
                    checkCeiling()
                    if look == .glass {
                        let glass = modules(in: pieces)
                        precondition(!glass.isEmpty && glass.allSatisfy { $0.zoomed != nil && $0.isOnWholePoints }, "Glass off whole points turns white while it opens")
                    }
                    // The widgets are all there from the start: nothing else is drawn in their place.
                    if look.isPieces { precondition(frames().count == final.count) }
                }
                let turning = frames()
                panel.collapseNotch(animated: true)
                precondition(frames() == turning, "\(look): closing jumped at the turn")
                tick(0.001)
                precondition(zip(frames(), turning).allSatisfy {
                    abs($0.minX - $1.minX) < 5 && abs($0.maxX - $1.maxX) < 5 && abs($0.minY - $1.minY) < 5
                }, "\(look): the first tick after the turn jumped")
                for _ in 0..<10 { tick(0.01); checkCeiling() }
                let reopening = frames()
                panel.expandNotch(animated: true)
                precondition(frames() == reopening, "\(look): opening jumped at the turn")
                for _ in 0..<80 { tick(0.01); checkCeiling() }
                precondition(frames() == final && !pieces.isMovingRow && !panel.isMovingClassic, "\(look): the pieces missed their destinations")
                precondition(modules(in: pieces).allSatisfy { $0.zoomed == nil && $0.isFullSize }, "Glass is its own size once it is open")
                if look.isPieces {
                    panel.openShelfTray()
                    let widget = pieces.trayOrigin
                    precondition(widget.minX >= final.map(\.minX).min()! && widget.maxX <= final.map(\.maxX).max()!, "\(look): the tray comes out of a widget")
                    tick(0.02)
                    let start = pieces.trayMotionBody, goal = pieces.trayFrame
                    precondition(abs(start.midX - widget.midX) < abs(goal.midX - widget.midX) * 0.3 + 1 && start.width < goal.width * 0.7,
                                 "\(look): the tray starts at its widget, \(start) from \(widget) to \(goal)")
                    for _ in 0..<8 { tick(0.01); checkCeiling() }
                    let tray = frames()
                    pieces.setMode(.open, animated: true)
                    precondition(frames() == tray, "\(look): returning from the tray jumped")
                    for _ in 0..<80 { tick(0.01); checkCeiling() }
                    precondition(frames() == final, "\(look): returning from the tray missed the row")
                    panel.openShelfTray()
                    for _ in 0..<80 { tick(0.01); checkCeiling() }
                    precondition(pieces.trayMotionBody == goal && !pieces.isMovingRow, "\(look): the tray missed its place")
                    precondition(modules(in: pieces).allSatisfy { $0.zoomed == nil && $0.isFullSize }, "Glass is its own size once the tray is open")
                }
                panel.collapseNotch(animated: true)
                for _ in 0..<80 { tick(0.01); checkCeiling() }
                precondition(!pieces.isMovingRow && !pieces.trayTicker.isRunning && !panel.isMovingClassic && frames().isEmpty)
                precondition(layerCount(panel.contentView!.layer!) == closed, "\(look): closing left extra layers")

                NotchMotion.forcesReduced = true
                panel.expandNotch(animated: true)
                tick(0.04)
                precondition(frames() == final, "\(look): Reduce Motion moved the notch")
                tick(0.2)
                panel.collapseNotch(animated: true)
                tick(0.04)
                precondition(frames() == final, "\(look): Reduce Motion moved the notch while closing")
                tick(0.2)
                precondition(frames().isEmpty && layerCount(panel.contentView!.layer!) == closed)
                NotchMotion.forcesReduced = false
                if look == .glass {
                    panel.expandNotch(animated: false)
                    panel.removeAllMonitors()
                    let left = scene.left.first!.view!
                    let right = scene.right.last!.view!
                    pieces.showLabel(for: readout(.darkMode, .action, name: "Left"), under: left)
                    wait(0.55)
                    let before = pieces.tileLabelFrame!.midX
                    pieces.hideLabel()
                    pieces.showLabel(for: readout(.darkMode, .action, name: "Right"), under: right)
                    pieces.hideLabel(for: left)
                    precondition(abs(pieces.tileLabelFrame!.midX - before) < 1, "A label keeps its place when the pointer changes tiles")
                    wait(0.08)
                    let between = pieces.tileLabelFrame!.midX
                    wait(0.25)
                    let after = pieces.tileLabelFrame!.midX
                    precondition(before < between && between < after, "The label slides from the left tile to the right tile")
                    pieces.hideLabel()
                    precondition(pieces.tileLabelFrame != nil, "The label stays to fade out")
                    wait(0.25)
                    precondition(pieces.isLabelPutAway, "The faded label and its layer are removed")
                    pieces.showLabel(for: readout(.darkMode, .action, name: "Left"), under: left)
                    wait(0.5)
                    precondition(pieces.tileLabelFrame != nil)
                    panel.collapseNotch(animated: false)
                    precondition(pieces.isLabelPutAway, "Closing takes the label and its layers down at once")
                }
            }
        }
        print("PASS: All four looks reverse smoothly, settle in place, clear their layers and keep the menu bar free. Reduce Motion only fades.")
    }

    /// Liquid Glass: Control Center's widths, what gives way first, nothing half height, the marks
    /// of the other looks left alone, carrying and adding, no glass while closed, and its slider.
    private static func checkGlass() {
        checkGlassSlider()
        let grid: Set<CGFloat> = [64, 140, 216, 292]
        for kind in [readout(.battery, .gauge(value: "82", progress: 0.82)), readout(.darkMode, .toggle(isOn: true)), readout(.dnd, .toggle(isOn: false)),
                     readout(.music(interval: 5, disableMarquee: false), .media(title: "Moon Harbor", artist: "The Paper Lanterns", artwork: nil, progress: 0.4, isPlaying: true)),
                     readout(.timeButton(formatTemplate: "HH:mm", timeZone: nil, locale: nil), .value("10:24")), readout(.staticButton(title: "Standup Notes"), .action)] {
            let size = NotchTile.size(of: kind, look: .glass)
            precondition(!size.isMini && grid.contains(size.ideal) && size.steps.allSatisfy { grid.contains($0.width) }, "Off the grid: \(kind.name) \(size)")
        }
        let layout = [widget("battery", "battery"), widget("darkMode", "dark", nil, ["notchTall": true]), widget("sleep", "sleep", nil, ["notchAlone": true]),
                      widget("staticButton", "words", nil, ["title": "Standup Notes"]), widget("notchPin", "pin", "leftWing"), widget("notchAirDrop", "airdrop", "rightWing")]
        withStudio(layout, look: .glass) { controller, panel in checkGlass(controller, panel, layout: layout, grid: grid) }
    }

    /// Dressing a glass pop-up disables AppKit's scaling and hides its old glass before drawing.
    private static func checkGlassPopover() {
        let saved = AppSettings.notchLook
        defer { AppSettings.notchLook = saved }
        for look in [NotchLook.dials, .blocks, .glass] {
            AppSettings.notchLook = look.rawValue
            let popover = NSPopover()
            NotchPopoverStyle.dress(popover)
            precondition(popover.animates == (look != .glass), "Dressing a glass pop-up disables AppKit's scaling")
        }
        guard #available(macOS 26.0, *), !NotchGlass.forcesFallback, let type = NSClassFromString("NSPopoverFrame") as? NSView.Type else { return }
        // The frame a pop-up is drawn in, in a window that is never put on the screen.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 240, height: 160), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let frame = type.init(frame: NSRect(x: 0, y: 0, width: 240, height: 160))
        window.contentView!.addSubview(frame)
        let content = NSView(frame: frame.bounds)
        frame.addSubview(content)
        NotchPopoverStyle.surface(content)
        func shown() -> Bool { frame.subviews.contains { ($0 as? NSGlassEffectView)?.isHidden == false } }
        precondition(!shown(), "The pop-up's own glass must give way at once")
        // One made later, as the pop-up opens, is gone before the first draw.
        frame.addSubview(NSGlassEffectView(), positioned: .below, relativeTo: content)
        // As the display pass does to every view it is about to draw; an unseen window has none.
        NotchGlass.glass(in: content)!.display()
        precondition(!shown(), "The pop-up's own glass must not be drawn")
    }

    private static func checkGlassSlider() {
        for (raw, expected) in [(0 as Any, 0.0), (0.5, 0.5), (1, 1.0)] {
            let parsed = NotchGlass.amount(from: raw)
            precondition(parsed.valid && parsed.value == expected, "\(raw)")
        }
        precondition(NotchGlass.amount(from: NSNull()).valid && NotchGlass.amount(from: NSNull()).value == nil)
        for raw in [-0.1, 1.01, true, "0.5", [0.5]] as [Any] { precondition(!NotchGlass.amount(from: raw).valid, "\(raw)") }
        let saved = AppSettings.glassAmount
        var changes = 0
        let observer = NotificationCenter.default.addObserver(forName: NotchGlass.amountChanged, object: nil, queue: nil) { _ in changes += 1 }
        defer {
            NotificationCenter.default.removeObserver(observer)
            AppSettings.glassAmount = saved
            NotchGlass.applyAmount()
        }
        AppSettings.glassAmount = 0.75
        NotchGlass.applyAmount()
        precondition(NotchGlass.amount == 0.75 && UserDefaults.standard.double(forKey: "NSGlassTintAmount") == 0.75 && changes == 1, "A change applies at once")
        AppSettings.glassAmount = nil
        NotchGlass.applyAmount()
        precondition(NotchGlass.amount == NotchGlass.systemAmount && changes == 2, "Without a choice it follows macOS")
    }

    private static func checkGlass(_ controller: TouchBarController, _ panel: StudioSimulator, layout: [[String: Any]], grid: Set<CGFloat>) {
        let pieces = panel.pieces
        let ids = layout.map { $0["studioId"] as! String }
        func glasses(_ view: NSView) -> [NotchGlassView] { (view as? NotchGlassView).map { [$0] } ?? view.subviews.flatMap(glasses) }
        func view(_ id: String) -> NSView { controller.itemView(forStudioId: id)! }
        func blurs(_ view: NSView) -> [NSView] { view.subviews.filter { $0 is NotchGlassBlur } }
        if let blur = NotchGlassBlur() {
            let under = blurs(pieces)
            precondition(type(of: blur) == NotchGlassBlur.self && under.count == 1 && pieces.subviews.first === under[0], "One blur, under everything")
            precondition(under[0].frame.maxY <= pieces.bounds.height - pieces.metrics.menuHeight, "Never over the menu bar")
        }
        for id in ids {
            let widget = view(id)
            precondition(widget.bounds.height == NotchGlass.unit && grid.contains(widget.bounds.width), "\(id) is \(widget.bounds.size)")
            precondition(glasses(widget).count == 1, "\(id) has one module")
        }
        precondition(pieces.shortTiles.values.allSatisfy { !$0 }, "Nothing is half height on glass")
        precondition(panel.columns == nil, "Studio is told nothing that would change the marks of the other looks")
        func keeps() -> Bool { view("sleep").notchKeepsPlace }
        precondition(keeps())

        // Adding one, and dropping it where it is held.
        var events: [[String: Any]] = []
        panel.onStudioNotchEvent = { events.append($0) }
        let new = widget("staticButton", "new", nil, ["title": "New"])
        let away = NSPoint(x: panel.tileCenter("battery")!.x, y: panel.frame.minY - 400)
        precondition(panel.pickUp(id: "new", item: new, name: "New", symbol: "star", home: ["zone": "bar"], groups: [], at: away))
        panel.moveCarry(to: panel.tileCenter("battery")!)
        precondition(pieces.gap?.zone == 1 && pieces.spotOutline != nil, "A spot opens for it: \(String(describing: pieces.gap))")
        let drop = panel.tileCenter("battery")!
        if case .place? = panel.putDown(at: drop) {} else { preconditionFailure("It lands on the notch") }
        precondition(panel.droppedPayload != nil && panel.droppedPayload?["alone"] == nil, "A drop keeps every mark: \(String(describing: panel.droppedPayload))")
        precondition(controller.previewEditorLayout([new] + layout, persistent: true))
        wait(1.1)
        precondition(view("new").bounds.height == NotchGlass.unit && view("new").alphaValue == 1 && glasses(view("new")).count == 1)

        // Moving one along.
        func send(_ type: NSEvent.EventType, _ point: NSPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        events = []
        let start = panel.tileCenter("battery")!
        send(.leftMouseDown, start)
        send(.leftMouseDragged, NSPoint(x: start.x + 8, y: start.y))
        for _ in 0..<12 { send(.leftMouseDragged, NSPoint(x: panel.tileCenter("sleep")!.x + 24, y: start.y)) }
        precondition(pieces.liftedID == "battery" && panel.tileCenter("sleep")!.x < panel.tileCenter("battery")?.x ?? .infinity)
        send(.leftMouseUp, NSPoint(x: panel.tileCenter("sleep")!.x + 24, y: start.y))
        precondition(events.last?["type"] as? String == "move" && (events.last?["target"] as? [String: Any])?["alone"] == nil, "\(events)")
        wait(1.9)

        // Closed, there is no glass at all, whatever changes meanwhile.
        panel.setStudioKeepOpen(false)
        panel.collapseNotch(animated: true)
        wait(0.8)
        precondition(glasses(panel.contentView!).isEmpty, "Glass is taken down with the notch: \(glasses(panel.contentView!).map { g in sequence(first: g.superview, next: { $0?.superview }).prefix(6).map { v in "\(type(of: v!))\(v!.isHidden ? "(hidden)" : "")" } }) \(pieces.mode) \(panel.isNotchOpen)")
        view("dark").needsDisplay = true
        view("dark").displayIfNeeded()
        wait(0.2)
        precondition(glasses(panel.contentView!).isEmpty, "A closed notch puts up no glass")
        precondition(blurs(pieces).isEmpty, "The blur leaves with the notch")
        panel.setStudioKeepOpen(true)
        wait(0.6)
        precondition(glasses(view("dark")).count == 1)

        // Another look and back: the marks are where they were.
        AppSettings.notchLook = NotchLook.dials.rawValue
        panel.applyConfiguration()
        wait(0.6)
        precondition(glasses(panel.contentView!).isEmpty && panel.columns != nil && keeps(), "Dials takes the saved marks up again")
        AppSettings.notchLook = NotchLook.glass.rawValue
        panel.applyConfiguration()
        wait(0.6)
        precondition(glasses(view("dark")).count == 1 && panel.columns == nil && keeps())

        // Every module ends at its full size after opening, in the row and in the shelf tray,
        // even when the display stops refreshing partway (asleep or locked).
        func endsFull() -> Bool {
            let all = glasses(panel.contentView!)
            return !all.isEmpty && all.allSatisfy(\.isFullSize)
        }
        panel.setStudioKeepOpen(false)
        for stalls in [false, true] {
            panel.collapseNotch(animated: false)
            panel.expandNotch(animated: true)
            panel.removeAllMonitors()
            if stalls { pieces.stallOpening() }
            wait(0.6)
            precondition(pieces.mode == .open && endsFull(), "The row ends at full size, stalled: \(stalls)")
            panel.openShelfTray()
            if stalls { pieces.stallOpening() }
            wait(0.6)
            precondition(pieces.mode == .tray && endsFull(), "The shelf tray ends at full size, stalled: \(stalls)")
        }
        panel.setStudioKeepOpen(true)
        wait(0.6)

        // Fuller than the screen, it rests on whole modules and never shows part of one.
        precondition(controller.previewEditorLayout((0..<40).map { widget("sleep", "many\($0)") }, persistent: true))
        wait(1.1)
        precondition(pieces.middle.isScrollable)
        for step in [0, 31, 100, 5000, -47] as [CGFloat] {
            _ = pieces.middle.nudge(by: step)
            pieces.layoutPieces()
            let room = pieces.middle.bounds.insetBy(dx: NotchPieceLayout.padding, dy: 0)
            var seen = 0
            for tile in pieces.tiles[1] where tile.alphaValue > 0 {
                let frame = tile.convert(tile.bounds, to: pieces.middle)
                precondition(frame.minX >= room.minX - 0.5 && frame.maxX <= room.maxX + 0.5, "Cut at \(step): \(frame) in \(room)")
                seen += 1
            }
            precondition(seen > 0 && seen < 40)
        }

        // Short of room, rows and values give way before sound and music, and the right before the left.
        func size(_ width: CGFloat, _ steps: [(CGFloat, Int)]) -> NotchTile.Size {
            var size = NotchTile.Size(ideal: width, minimum: width)
            size.steps = steps.map { .init(width: $0.0, rank: $0.1) }
            return size
        }
        let groups = [[size(140, [(64, 0)]), size(216, [(140, 5), (64, 6)])], [size(140, [(64, 1)]), size(140, [(64, 0)])], []]
        for (room, expected) in [(2000, [[140, 216], [140, 140]]), (640, [[140, 216], [140, 64]]), (560, [[64, 216], [140, 64]]),
                                 (500, [[64, 216], [64, 64]]), (400, [[64, 140], [64, 64]]), (100, [[64, 64], [64, 64]])] as [(CGFloat, [[CGFloat]])] {
            let widths = NotchPieceLayout.collapse(groups, available: room).prefix(2).map { $0.map(\.ideal) }
            precondition(widths == expected, "\(room): \(widths)")
        }
        print("PASS: Liquid Glass keeps Control Center's grid, gives way in order, leaves the other looks' marks alone and takes its glass down when closed.")
    }

    /// Whatever is playing or running, a closed notch shows nothing, lets every click through and has nothing left to do.
    private static func checkClosed(_ panel: StudioSimulator, sample: SampleItem) {
        let closed = panel.frame
        sample.sample.detail = "Changed while the notch is closed"
        settle(panel)
        let pieces = panel.pieces
        precondition(!panel.isNotchOpen && pieces.mode == .closed && pieces.coveredFrames.isEmpty)
        precondition(pieces.subviews.allSatisfy { $0.isHidden }, "Everything is put away")
        precondition(panel.ignoresMouseEvents && panel.frame == closed, "A closed notch does no work and takes no clicks")
        func animations(_ layer: CALayer) -> [String] { (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap(animations) }
        precondition(animations(panel.contentView!.layer!).isEmpty, "Nothing keeps moving: \(animations(panel.contentView!.layer!))")
    }

    /// A song's controls: what lights under the pointer is what a click presses, only that one
    /// lights, and a tap on a music control never puts the notch away.
    private static func checkMusic() {
        final class Song: SampleItem, NotchTransport {
            var performed: [NotchGlassModule.Control] = []
            func perform(_ control: NotchGlassModule.Control) { performed.append(control) }
        }
        // The keys that previous, play and next send, on buttons of their own.
        let types = ["previous", "play", "next", "brightnessUp"]
        let items = try! JSONSerialization.data(withJSONObject: types.map { ["type": $0] }).barItemDefinitions()!
        precondition(items.map(\.tapsTransport) == [true, true, true, false], "Previous, play and next are music controls: \(items.map(\.tapsTransport))")

        let key = "nz.caylum.touchbarstudio.simulatorHideAfterTap"
        let saved = (AppSettings.notchLook, UserDefaults.standard.object(forKey: key))
        defer {
            AppSettings.notchLook = saved.0
            if let value = saved.1 { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        withPanel { panel in
            panel.removeAllMonitors()
            // Late news of an earlier test's approval would hold the notch open. Heard while it is
            // still closed, it counts for nothing.
            wait(0.1)
            // The pointer stays on the notch, wherever the real one is.
            panel.pointerLocation = { NSPoint(x: panel.frame.midX, y: panel.frame.maxY - 8) }
            AppSettings.simulatorHideAfterTap = true
            for (look, playing) in [(NotchLook.glass, true), (.glass, false), (.dials, true)] {
                AppSettings.notchLook = look.rawValue
                let song = Song("music-song", music(playing: playing))
                song.keepsNotchOpen = true
                let next = SampleItem("music-next", readout(.notchMirror, .action, name: "Next"))
                next.keepsNotchOpen = true
                let other = SampleItem("music-other", readout(.notchMirror, .action))
                var taps = 0
                next.actions = [ItemAction(trigger: .singleTap) { taps += 1 }]
                other.actions = [ItemAction(trigger: .singleTap) { taps += 1 }]
                let views: [NSView] = [song.view, next.view, other.view]
                let frames = (0..<3).map { CGRect(x: CGFloat($0) * 90, y: 0, width: 84, height: 30) }
                func open() {
                    panel.expandNotch(animated: false)
                    settle(panel)
                }
                panel.setWingItems(left: [], right: [])
                panel.show(StudioPositionedView(views: views, frames: frames, frameProvider: { _ in frames }), keepStrip: false)
                open()
                let button = song.view as! CustomHeightButton
                func point(_ view: NSView, _ x: CGFloat) -> NSPoint { view.convert(NSPoint(x: x, y: view.bounds.midY), to: nil) }
                func mouse(_ type: NSEvent.EventType, _ at: NSPoint, _ time: TimeInterval = 1) -> NSEvent {
                    NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: time, windowNumber: panel.windowNumber,
                                       context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                }
                func crossing(_ type: NSEvent.EventType, _ at: NSPoint) -> NSEvent {
                    NSEvent.enterExitEvent(with: type, location: at, modifierFlags: [], timestamp: 1, windowNumber: panel.windowNumber,
                                           context: nil, eventNumber: 1, trackingNumber: 0, userData: nil)!
                }
                func click(_ view: NSView, _ x: CGFloat) {
                    panel.sendEvent(mouse(.leftMouseDown, point(view, x)))
                    panel.sendEvent(mouse(.leftMouseUp, point(view, x), 1.05))
                }
                func staysOpen(_ what: String) {
                    wait(0.4)
                    precondition(panel.isNotchOpen, "\(look) \(what) must leave the notch open")
                }

                if look == .glass {
                    /// The module's drawing, both passes.
                    func drawn() -> [[UInt32]] {
                        button.display()
                        return NotchGlass.glass(in: button)!.contentViews.map { view in
                            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                            view.cacheDisplay(in: view.bounds, to: bitmap)
                            var pixel = [Int](repeating: 0, count: 4)
                            var all: [UInt32] = []
                            for y in 0..<bitmap.pixelsHigh {
                                for x in 0..<bitmap.pixelsWide {
                                    bitmap.getPixel(&pixel, atX: x, y: y)
                                    all.append(pixel.reduce(0) { $0 << 8 | UInt32($1 & 255) })
                                }
                            }
                            return all
                        }
                    }
                    let scale = CGFloat(button.bitmapImageRepForCachingDisplay(in: button.bounds)!.pixelsWide) / button.bounds.width
                    let atRest = drawn()
                    button.mouseEntered(with: crossing(.mouseEntered, point(button, 2)))
                    precondition(button.litControl == nil && NotchGlass.module(of: button)!.hovered, "Over the artwork the module lights, not a control")
                    var seen: [NotchGlassModule.Control: ClosedRange<CGFloat>] = [:]
                    for x in stride(from: CGFloat(2), to: button.bounds.width - 1, by: 3) {
                        button.mouseMoved(with: mouse(.mouseMoved, point(button, x)))
                        let lit = button.litControl
                        precondition(NotchGlass.module(of: button)!.lit == lit)
                        button.display()
                        let count = song.performed.count
                        click(button, x)
                        let pressed = song.performed.count > count ? song.performed.last : nil
                        precondition(lit == pressed, "At \(x) \(String(describing: lit)) lights and \(String(describing: pressed)) is pressed")
                        if let lit { seen[lit] = min(x, seen[lit]?.lowerBound ?? x)...max(x, seen[lit]?.upperBound ?? x) }
                    }
                    precondition(seen.count == 3, "All three can be pointed at: \(seen)")
                    for (control, span) in seen {
                        let middle = (span.lowerBound + span.upperBound) / 2
                        button.mouseMoved(with: mouse(.mouseMoved, point(button, middle)))
                        precondition(button.litControl == control)
                        wait(0.3)
                        let now = drawn()
                        let wide = Int(button.bounds.width * scale)
                        let changed = zip(atRest, now).flatMap { before, after in before.indices.filter { before[$0] != after[$0] }.map { CGFloat($0 % wide) / scale } }
                        precondition(!changed.isEmpty && changed.min()! >= middle - 18 && changed.max()! <= middle + 18,
                                     "Only \(control) lights, \(playing ? "playing" : "paused"): \(changed.min() ?? -1)...\(changed.max() ?? -1) around \(middle)")
                    }
                    button.mouseExited(with: crossing(.mouseExited, point(button, 2)))
                    wait(0.3)
                    precondition(button.litControl == nil && drawn() == atRest, "Nothing stays lit behind")
                    button.mouseEntered(with: crossing(.mouseEntered, point(button, button.bounds.width - 26)))
                    precondition(button.litControl == .next)
                    panel.collapseNotch(animated: false)
                    precondition(button.litControl == nil, "Closing puts the light out")
                    open()
                    click(button, button.bounds.width - 26)
                    precondition(song.performed.last == .next)
                } else {
                    button.mouseEntered(with: crossing(.mouseEntered, point(button, button.bounds.midX)))
                    precondition(button.litControl == nil, "Only glass has controls on the module")
                    click(button, button.bounds.midX)
                }
                staysOpen("a tap on the song")
                click(next.view, next.view.bounds.midX)
                staysOpen("a tap on a music button")
                precondition(taps == 1)
                click(other.view, other.view.bounds.midX)
                wait(0.6)
                precondition(taps == 2 && !panel.isNotchOpen, "\(look): a tap on any other button still puts the notch away")
                withExtendedLifetime((song, next, other)) {}
            }
        }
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
        // Put back exactly, so a setting nobody chose stays unset.
        let keys = ["nz.caylum.touchbarstudio.notchLook", "nz.caylum.touchbarstudio.simulatorNotchStyle"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        AppSettings.simulatorNotchStyle = "notch"
        AppSettings.notchLook = look.rawValue
        controller.createAndUpdatePreset(newJsonItems: try! JSONSerialization.data(withJSONObject: layout).barItemDefinitions()!)
        let panel = controller.editorNotch!
        panel.alphaValue = 0
        defer {
            panel.setStudioKeepOpen(false)
            controller.endEditorPreview()
            controller.clearSimulatorIfPresent()
            for (key, value) in zip(keys, saved) { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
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

        // New: snaps in beside AirDrop however far along the notch the mouse is, until it is over the pieces.
        let away = NSPoint(x: center("battery").x, y: panel.frame.minY - 400), near = below(panel, x: center("battery").x)
        let airDropBefore = center("airdrop")
        precondition(panel.pickUp(id: "shelf", item: shelf, name: "File Shelf", symbol: "tray", home: ["zone": "rightWing", "beforeId": "airdrop"], groups: ["group"], at: away))
        precondition(pieces.gap == nil && pieces.right.isWelcoming, "Its section lights up before it gets there")
        panel.moveCarry(to: near)
        precondition(pieces.gap?.zone == 2 && pieces.gap?.index == 0 && center("airdrop").x > airDropBefore.x, "Its own section opens up for it")
        panel.moveCarry(to: away)
        precondition(pieces.gap == nil, "Moving away closes the gap again")
        panel.moveCarry(to: center("battery"))
        precondition(pieces.gap?.zone == 1 && pieces.spotOutline != nil, "Over the pieces it goes where it is held: \(String(describing: pieces.gap))")
        panel.moveCarry(to: near)
        precondition(pieces.gap?.zone == 2, "Off them again, its own section takes it back")
        panel.moveCarry(to: away)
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
        panel.moveCarry(to: below(panel, x: center("airdrop").x))
        wait(0.8)
        precondition(pieces.middle.frame.contains(NSPoint(x: pieces.gapFrame!.midX, y: pieces.gapFrame!.midY)), "The place it will land has scrolled into view: \(pieces.gapFrame!) in \(pieces.middle.frame), scrolled \(pieces.middle.offset) of \(pieces.middle.scrollRoom), \(String(describing: pieces.gap))")
        panel.cancelCarry()

        // Settings holds the notch too, so each look and shape shows at once, with the same widgets.
        precondition(controller.previewEditorLayout(moved, persistent: true))
        let screen = NotchGeometry.activeScreen()!
        var bottoms: [CGFloat] = []
        for (look, shape) in [(NotchLook.blocks, "notch"), (.classic, "notch"), (.classic, "pill"), (.dials, "pill"), (.dials, "notch")] {
            let looks = NotchLook.current != look
            AppSettings.notchLook = look.rawValue
            AppSettings.simulatorNotchStyle = shape
            controller.applySimulatorPreferences()
            if looks { controller.showLook() }
            wait(0.5)
            precondition(panel.heldOpenForStudio && panel.isNotchOpen && controller.isPreviewingEditorLayout, "\(look) \(shape) closed the notch")
            precondition(pieces.isHidden == (look == .classic))
            let tile = controller.itemView(forStudioId: "dark")!
            precondition(tile.window === panel && !tile.isHiddenOrHasHiddenAncestor && tile.bounds.width > 20, "\(look) \(shape) lost a widget: \(tile.frame)")
            if look != .classic {
                precondition(tile.bounds.height >= NotchTile.miniHeight && pieces.middle.radius == NotchPieceLayout.radius(attached: shape == "notch"))
                bottoms.append(panel.frame.minY + pieces.middle.frame.minY)
            }
            precondition(panel.expandedNotchBottomY(for: screen) < screen.frame.maxY - 60)
        }
        precondition(bottoms[1] < bottoms[0] && bottoms[2] == bottoms[0], "A floating pill hangs lower: \(bottoms)")

        // Inside a group there is one row and nothing on the sides.
        precondition(controller.previewEditorLayout([widget("sleep", "inner")], persistent: true, isGroup: true))
        precondition(pieces.left.frame.width == 0 && pieces.right.frame.width == 0 && pieces.middle.frame.width > 0)
        precondition(controller.previewEditorLayout([], persistent: true, isGroup: true) && panel.isVisible && panel.heldOpenForStudio && pieces.middle.frame.width > 0,
                     "An empty group is still a place to drop things")
        print("PASS: widgets snap into their section, make room, land, go into groups, move along the notch and come off it.")
    }

    /// Small widgets stack two high. Held in the middle of a place, one takes the whole height there.
    private static func checkHeight() {
        func button(_ id: String, _ title: String) -> [String: Any] { widget("staticButton", id, nil, ["title": title]) }
        let layout = [button("study", "Study"), button("awake", "Awake"), widget("battery", "battery"),
                      button("note", "Note"), button("convert", "Convert"), button("city", "Set city"), widget("pomodoro", "timer", nil, ["workTime": 1500, "restTime": 300]),
                      widget("notchPin", "pin", "leftWing"), widget("notchAirDrop", "airdrop", "rightWing")]
        for look in [NotchLook.dials, .blocks] {
            withStudio(layout, look: look) { controller, panel in checkHeight(controller, panel, layout: layout) }
        }
        precondition(StudioStore.shared.validates([button("a", "A").merging(["notchTall": true]) { $1 }]), "A saved layout keeps the height")
        precondition(!StudioStore.shared.validates([button("a", "A").merging(["notchTall": "yes"]) { $1 }]))
        print("PASS: a small widget held in the middle takes a whole place, stacks when held high or low, and drops as shown.")
    }

    private static func checkHeight(_ controller: TouchBarController, _ panel: StudioSimulator, layout: [[String: Any]]) {
        var events: [[String: Any]] = []
        panel.onStudioNotchEvent = { events.append($0) }
        let pieces = panel.pieces
        var shownLayout = layout
        let ids = layout.map { $0["studioId"] as! String }
        func frame(_ id: String) -> NSRect { pieces.plannedFrame(of: id)! }
        func isFull(_ rect: NSRect) -> Bool { rect.height == NotchTile.height }
        func stacked(_ top: String, _ bottom: String) -> Bool {
            let a = frame(top), b = frame(bottom)
            return abs(a.minX - b.minX) < 1 && a.minY > b.maxY && !isFull(a) && !isFull(b)
        }
        func frames(of gapID: String) -> [String: NSRect] {
            var all: [String: NSRect] = [:]
            for id in ids { all[id] = id == gapID ? pieces.gapFrame : pieces.plannedFrame(of: id) }
            return all
        }
        func send(_ type: NSEvent.EventType, _ point: NSPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        /// Picks a widget up, holds it at a point, checks the picture, drops it and checks that nothing changed.
        @discardableResult
        func carry(_ id: String, to point: NSPoint, grip: CGFloat = 0, _ preview: () -> Void) -> [String: Any] {
            events = []
            let start = panel.tileCenter(id)!
            let held = NSPoint(x: start.x, y: start.y + grip)
            let end = NSPoint(x: point.x, y: point.y + grip)
            send(.leftMouseDown, held)
            send(.leftMouseDragged, NSPoint(x: held.x + 8, y: held.y))
            send(.leftMouseDragged, end)
            wait(0.7)
            // On a busy Mac the ticks come late, and the slide is not over just because its time is.
            let limit = Date().addingTimeInterval(5)
            while pieces.isSliding, Date() < limit { wait(0.05) }
            let shown = frames(of: id)
            precondition(outlined(pieces) == shown[id], "The outline is around the spot: \(String(describing: outlined(pieces))) \(shown[id]!), sliding: \(pieces.isSliding)")
            preview()
            for nudge: CGFloat in [0, 2, -2, 0] {
                send(.leftMouseDragged, NSPoint(x: end.x + nudge, y: end.y))
                precondition(frames(of: id) == shown, "Holding all but still changes nothing: \(shown) then \(frames(of: id))")
            }
            send(.leftMouseUp, end)
            let target = events.last?["target"] as? [String: Any] ?? [:]
            precondition(events.last?["type"] as? String == "move", "\(events)")
            shownLayout = studio(shownLayout, id, target)
            precondition(controller.previewEditorLayout(shownLayout, persistent: true))
            wait(1.1)
            let after = frames(of: "")
            precondition(after == shown, "The drop is what was shown: \(shown) then \(after)")
            precondition(isGone(pieces), "Nothing of the outline is left")
            return target
        }
        func reset() {
            shownLayout = layout
            precondition(controller.previewEditorLayout(layout, persistent: true))
            wait(0.8)
        }

        precondition(stacked("study", "awake") && stacked("note", "convert") && isFull(frame("city")))
        let note = panel.tileCenter("note")!, convert = panel.tileCenter("convert")!
        let middle = panel.tileCenter("city")!.y

        // The middle of the stack: the carried one takes the height, and the two it met stay together.
        var target = carry("city", to: NSPoint(x: note.x - 6, y: middle)) {
            precondition(isFull(pieces.gapFrame!) && stacked("note", "convert") && pieces.gapFrame!.maxX < frame("note").minX,
                         "\(String(describing: pieces.gapFrame)) \(frame("note")) \(frame("convert"))")
        }
        precondition(target["tall"] as? Bool == true && target["beforeId"] as? String == "note", "\(target)")
        precondition(isFull(frame("city")) && stacked("note", "convert"))
        // It keeps the place when the layout is read again, as after Apply or reopening.
        controller.reloadStandardConfig()
        precondition(controller.previewEditorLayout(shownLayout, persistent: true))
        wait(0.3)
        precondition(isFull(frame("city")) && stacked("note", "convert"))
        // And across to the other side of them.
        target = carry("city", to: NSPoint(x: panel.tileCenter("note")!.x + 6, y: middle)) {
            precondition(isFull(pieces.gapFrame!) && stacked("note", "convert") && pieces.gapFrame!.minX > frame("note").maxX)
        }
        precondition(target["tall"] as? Bool == true && target["beforeId"] as? String == "timer", "\(target)")

        // Held high it goes on top of what is there, held low underneath, as before.
        reset()
        target = carry("city", to: note) {
            precondition(!isFull(pieces.gapFrame!) && pieces.gapFrame!.minY > frame("convert").maxY && isFull(frame("note")) && frame("note").minX > pieces.gapFrame!.maxX,
                         "\(String(describing: pieces.gapFrame)) \(frame("note")) \(frame("convert"))")
        }
        precondition(target["tall"] as? Bool == false && target["beforeId"] as? String == "convert" && target["outId"] as? String == "note" && stacked("city", "convert"), "\(target)")
        reset()
        target = carry("city", to: convert) {
            precondition(!isFull(pieces.gapFrame!) && pieces.gapFrame!.maxY < frame("note").minY)
        }
        precondition(target["tall"] as? Bool == false && target["beforeId"] as? String == "convert" && stacked("note", "city"), "\(target)")

        // Where on itself it was taken hold of makes no difference.
        reset()
        target = carry("city", to: NSPoint(x: note.x - 6, y: middle), grip: -20) { precondition(isFull(pieces.gapFrame!) && stacked("note", "convert")) }
        precondition(target["tall"] as? Bool == true)

        // Held high over one that has a place to itself, the two share it.
        target = carry("convert", to: NSPoint(x: panel.tileCenter("city")!.x, y: note.y)) {
            precondition(!isFull(pieces.gapFrame!) && !isFull(frame("city")))
        }
        precondition(target["pairId"] as? String == "city" && stacked("convert", "city") && isFull(frame("note")), "\(target) \(frame("convert")) \(frame("city"))")

        // All along the row at any height: the same spot gives the same picture however often it
        // is asked, and every widget can be stacked with from above and from below.
        reset()
        let middlePiece = panel.convertToScreen(pieces.convert(pieces.middle.frame, to: nil))
        let held = panel.tileCenter("city")!
        var met: Set<String> = []
        send(.leftMouseDown, held)
        send(.leftMouseDragged, NSPoint(x: held.x - 8, y: held.y))
        let sweep = Array(stride(from: middlePiece.minX, through: middlePiece.maxX, by: 7))
        for (name, y) in [("high", note.y), ("middle", middle), ("low", convert.y)] {
            for x in sweep + sweep.reversed() {
                let spot = NSPoint(x: x, y: y)
                send(.leftMouseDragged, spot)
                let first = frames(of: "city")
                for _ in 0..<2 {
                    send(.leftMouseDragged, spot)
                    precondition(frames(of: "city") == first, "\(name) \(x - middlePiece.minX) flickers: \(first) then \(frames(of: "city"))")
                }
                let gap = pieces.gapFrame!
                precondition(name != "middle" || isFull(gap), "In the middle it always has the whole height: \(gap)")
                for id in ["study", "awake", "note", "convert"] where !isFull(gap) && abs(frame(id).minX - gap.minX) < 1 {
                    met.insert("\(name) \(id)")
                }
            }
        }
        panel.cancelCarry()
        send(.leftMouseUp, held)
        // Held high it goes over the bottom one of a pair, held low under the top one.
        precondition(met.isSuperset(of: ["high awake", "high convert", "low study", "low note"]), "\(met.sorted())")

        // Picked up and put back where it was is still only a click.
        reset()
        events = []
        let home = panel.tileCenter("city")!
        send(.leftMouseDown, home)
        send(.leftMouseDragged, NSPoint(x: home.x + 7, y: home.y))
        send(.leftMouseUp, home)
        precondition(events.map { $0["type"] as? String } == ["select"], "\(events)")
    }

    /// Just under the pieces, on the way to them.
    private static func below(_ panel: StudioSimulator, x: CGFloat) -> NSPoint {
        let frame = panel.convertToScreen(panel.pieces.convert(panel.pieces.middle.frame, to: nil))
        return NSPoint(x: x, y: frame.minY - 30)
    }
    /// The tile inside the outline.
    private static func outlined(_ pieces: NotchPiecesView) -> NSRect? { pieces.spotOutline?.frame.insetBy(dx: 2, dy: 2) }
    private static func isGone(_ pieces: NotchPiecesView) -> Bool {
        pieces.spotOutline == nil && !pieces.subviews.contains { ($0 as? NotchSelectionRing)?.isSpot == true }
    }

    /// What Studio does with a drop: the same widgets in the new order, with the heights and marks asked for.
    private static func studio(_ layout: [[String: Any]], _ id: String, _ target: [String: Any], new: [String: Any]? = nil) -> [[String: Any]] {
        var next = layout
        func index(_ name: Any?) -> Int? { (name as? String).flatMap { name in next.firstIndex { $0["studioId"] as? String == name } } }
        if let pair = index(target["pairId"]) { next[pair]["notchTall"] = nil }
        var item = new ?? next.remove(at: index(id)!)
        if new != nil || target["zone"] as? String != "bar" { item["notchZone"] = target["zone"] as? String == "bar" ? nil : target["zone"] }
        if let tall = target["tall"] as? Bool { item["notchTall"] = tall ? true : nil }
        if let out = index(target["outId"]) {
            let moved = next.remove(at: out)
            next.insert(moved, at: index(target["pairId"])! + 1)
        }
        next.insert(item, at: index(target["beforeId"]) ?? next.endIndex)
        let alone = Set(target["alone"] as? [String] ?? [])
        for place in next.indices { next[place]["notchAlone"] = alone.contains(next[place]["studioId"] as! String) ? true : nil }
        return next
    }

    /// Pairs stay put: the cases Studio's side has too, then hundreds of random edits.
    private static func checkColumns() {
        func actual(_ rows: [[String]], short: (String) -> Bool, marks: [String]) -> Set<[String]> {
            var pairs: Set<[String]> = []
            for row in rows {
                let sizes = row.map { NotchTile.Size(ideal: 80, minimum: 60, isMini: short($0) && !marks.contains($0)) }
                for column in NotchPieceLayout.columns(sizes) where column.count == 2 { pairs.insert(column.map { row[$0] }) }
            }
            return pairs
        }
        struct Case: Decodable { let name: String, rows: [[String]], short: [String], pairs: [[String]], alone: [String] }
        let cases = try! JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(fileURLWithPath: "src/utils/notchColumns.cases.json")))
        for test in cases {
            let marks = NotchPieceLayout.standAlone(test.rows, pairs: test.pairs) { test.short.contains($0) }
            precondition(marks == test.alone, "\(test.name): \(marks), not \(test.alone)")
        }

        var seed: UInt64 = 20261226
        func random(_ count: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(count))
        }
        var rows: [[String]] = [[], [], []], tall: Set<String> = [], full: Set<String> = [], count = 0
        var pairs: [[String]] = []
        func isShort(_ name: String) -> Bool { !full.contains(name) && !tall.contains(name) }
        for step in 0..<600 {
            let names = rows.flatMap { $0 }
            let move = names.isEmpty ? 0 : random(4)
            let name: String
            if move == 0 { name = "w\(count)"; count += 1; if random(4) == 0 { full.insert(name) } }
            else { name = names[random(names.count)] }
            // One of the places a drag offers: before a column, sharing with a lone short one, or high or low on a pair.
            var spot: NotchPieceLayout.Spot?
            if move != 3 {
                let zone = random(3), row = rows[zone].filter { $0 != name }
                let kept = pairs.filter { !$0.contains(name) }
                var columns: [[String]] = []
                for other in row {
                    if let last = columns.last, last.count == 1, kept.contains([last[0], other]) { columns[columns.count - 1].append(other) }
                    else { columns.append([other]) }
                }
                let at = random(columns.count + 1)
                spot = (zone, at < columns.count ? columns[at][0] : nil, nil, nil)
                if !full.contains(name), at < columns.count, columns[at].allSatisfy(isShort), random(2) == 0 {
                    let top = columns[at][0], high = random(2) == 0
                    if columns[at].count == 2 {
                        spot = (zone, columns[at][1], high ? columns[at][1] : top, high ? top : nil)
                    } else {
                        let after = at + 1 < columns.count ? columns[at + 1][0] : nil
                        spot = (zone, high ? top : after, top, nil)
                    }
                    tall.remove(top)
                    tall.remove(name)
                }
            }
            let before = actual(rows, short: isShort, marks: NotchPieceLayout.standAlone(rows, pairs: pairs, isShort: isShort))
            precondition(before == Set(pairs), "\(step): \(rows) \(pairs)")
            let touched = [name, spot?.partner].compactMap { $0 }
            let arranged = NotchPieceLayout.arrange(rows, carrying: name, to: spot, keeping: pairs)
            (rows, pairs) = (arranged.rows, arranged.pairs)
            let marks = NotchPieceLayout.standAlone(rows, pairs: pairs, isShort: isShort)
            let after = actual(rows, short: isShort, marks: marks)
            precondition(after == Set(pairs), "\(step): \(rows) makes \(after), not \(pairs)")
            precondition(before.filter { pair in !pair.contains { touched.contains($0) } }.isSubset(of: after), "\(step): an untouched pair came apart")
            let expected = Set(names).union(move == 0 ? [name] : []).subtracting(spot == nil ? [name] : [])
            let now = rows.flatMap { $0 }
            precondition(now.count == expected.count && Set(now) == expected, "\(step): \(move) \(name) lost or doubled a widget: \(rows)")
        }
        print("PASS: pairs stay put through \(count) adds and hundreds of moves and removes, as in Studio.")

        // A Dock filter half typed leaves the preview running without it. Saving stays as strict.
        let typing: [[String: Any]] = [["type": "group", "items": [["type": "dock", "filter": "("]]]]
        precondition(!StudioStore.shared.validates(typing) && StudioStore.shared.validates(StudioStore.withoutUnusableDockFilters(typing)))
    }

    /// A new widget goes to its own section on the way in and anywhere once over the pieces, with an
    /// outline round the spot, and every spot in a full row can be reached without going back and forth.
    private static func checkPlacement() {
        func button(_ id: String, _ zone: String? = nil) -> [String: Any] { widget("staticButton", id, zone, ["title": id.capitalized]) }
        let layout = [widget("notchPin", "pin", "leftWing"), button("lamp", "leftWing"),
                      button("one"), button("two"), widget("pomodoro", "timer", nil, ["workTime": 1500, "restTime": 300]), button("three"), button("four"), button("five"),
                      widget("notchAirDrop", "airdrop", "rightWing")]
        // One look: checkHeight already holds the outline against the drop in both.
        withStudio(layout, look: .blocks) { controller, panel in checkPlacement(controller, panel, layout: layout) }
        print("PASS: a new widget can be put anywhere, the outline shows where, and it lands there.")
    }

    private static func checkPlacement(_ controller: TouchBarController, _ panel: StudioSimulator, layout: [[String: Any]]) {
        var events: [[String: Any]] = []
        panel.onStudioNotchEvent = { events.append($0) }
        let pieces = panel.pieces
        let new = button("new")
        let ids = layout.map { $0["studioId"] as! String }
        func reset() {
            precondition(controller.previewEditorLayout(layout, persistent: true))
            wait(0.8)
        }
        func button(_ id: String) -> [String: Any] { widget("staticButton", id, nil, ["title": id.capitalized]) }
        func screen(_ rect: NSRect) -> NSRect { panel.convertToScreen(pieces.convert(rect, to: nil)) }
        func pickUpNew(at point: NSPoint) {
            precondition(panel.pickUp(id: "new", item: new, name: "New", symbol: "star", home: ["zone": "rightWing", "beforeId": "airdrop"], groups: [], at: point))
        }
        func send(_ type: NSEvent.EventType, _ point: NSPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        let away = NSPoint(x: panel.frame.midX, y: panel.frame.minY - 400)
        let height = panel.tileCenter("timer")!.y

        // On the way in, wherever along the notch, it shows its own section.
        pickUpNew(at: away)
        precondition(isGone(pieces))
        for id in ["lamp", "one", "airdrop"] {
            panel.moveCarry(to: below(panel, x: panel.tileCenter(id)!.x))
            precondition(pieces.gap?.zone == 2 && outlined(pieces) != nil, "\(id): \(String(describing: pieces.gap))")
        }
        // Over the pieces it goes where it is held, in all three of them, and lands there.
        panel.cancelCarry()
        precondition(pieces.spotOutline == nil)
        for (zone, over) in [(0, "pin"), (1, "three"), (2, "airdrop")] {
            reset()
            pickUpNew(at: away)
            let spot = NSPoint(x: panel.tileCenter(over)!.x - 20, y: height)
            panel.moveCarry(to: below(panel, x: spot.x))
            panel.moveCarry(to: spot)
            precondition(pieces.gap?.zone == zone, "Over zone \(zone): \(String(describing: pieces.gap))")
            wait(0.7)
            var shown: [String: NSRect] = [:]
            for id in ids { shown[id] = pieces.plannedFrame(of: id) }
            shown["new"] = pieces.gapFrame
            precondition(outlined(pieces) == shown["new"])
            guard case .place(zone, _, _, _, _)? = panel.putDown(at: spot), let target = panel.droppedPayload else { preconditionFailure("It did not take zone \(zone)") }
            precondition(pieces.spotOutline == nil, "The outline goes at the release")
            precondition(controller.previewEditorLayout(studio(layout, "new", target, new: new), persistent: true))
            wait(1.2)
            for (id, frame) in shown { precondition(pieces.plannedFrame(of: id) == frame, "\(zone) \(id): \(frame) then \(String(describing: pieces.plannedFrame(of: id)))") }
            precondition(isGone(pieces))
        }
        // Let go away from the notch, nothing is left and nothing moved.
        reset()
        let before = ids.map { pieces.plannedFrame(of: $0)! }
        pickUpNew(at: away)
        panel.moveCarry(to: NSPoint(x: panel.tileCenter("two")!.x, y: height))
        precondition(pieces.spotOutline != nil)
        panel.moveCarry(to: away)
        precondition(pieces.spotOutline == nil && panel.putDown(at: away) == nil)
        wait(0.7)
        precondition(isGone(pieces) && ids.map { pieces.plannedFrame(of: $0)! } == before)
        // The same for one already there, dragged off or sent back with Escape.
        let home = panel.tileCenter("three")!
        send(.leftMouseDown, home)
        send(.leftMouseDragged, NSPoint(x: home.x + 8, y: home.y))
        precondition(pieces.spotOutline != nil)
        send(.leftMouseDragged, away)
        precondition(pieces.spotOutline == nil)
        send(.leftMouseDragged, NSPoint(x: home.x + 8, y: home.y))
        precondition(pieces.spotOutline != nil)
        panel.cancelCarry()
        send(.leftMouseUp, home)
        wait(0.7)
        precondition(isGone(pieces) && ids.map { pieces.plannedFrame(of: $0)! } == before)

        // Every spot, slowly and fast, each way along the row. A spot once left does not come back.
        let ends = screen(pieces.left.frame).union(screen(pieces.right.frame)).insetBy(dx: -4, dy: 0)
        let note = panel.tileCenter("one")!.y, low = panel.tileCenter("two")!.y
        func sweep(_ step: CGFloat, _ y: CGFloat, _ xs: [CGFloat], move: (NSPoint) -> Void) -> [String] {
            var spots: [String] = []
            for x in xs {
                move(NSPoint(x: x, y: y))
                guard let gap = pieces.gap else { continue }
                precondition(outlined(pieces) != nil)
                let spot = "\(gap.zone) \(gap.index) \(gap.partner ?? "-") \(gap.out ?? "-")"
                if spots.last != spot {
                    precondition(!spots.contains(spot), "Back and forth at \(x), step \(step): \(spots) then \(spot)")
                    spots.append(spot)
                }
            }
            return spots
        }
        for moving in ["new", "three"] {
            for y in [note, height, low] {
                var met: [Set<String>] = []
                for step: CGFloat in [3, 24] {
                    var all: Set<String> = []
                    for backwards in [false, true] {
                        let xs = Array(stride(from: ends.minX, through: ends.maxX, by: step))
                        let path = backwards ? xs.reversed() : xs
                        if moving == "new" {
                            pickUpNew(at: NSPoint(x: path[0], y: y))
                            all.formUnion(sweep(step, y, path, move: panel.moveCarry))
                            panel.cancelCarry()
                        } else {
                            let start = panel.tileCenter(moving)!
                            send(.leftMouseDown, start)
                            send(.leftMouseDragged, NSPoint(x: start.x + 8, y: start.y))
                            all.formUnion(sweep(step, y, path) { send(.leftMouseDragged, $0) })
                            panel.cancelCarry()
                            send(.leftMouseUp, start)
                        }
                    }
                    met.append(all)
                }
                precondition(met[0].isSubset(of: met[1]), "\(moving) at \(y - height): only slowly: \(met[0].subtracting(met[1]).sorted())")
                if y == height {
                    // Either end of every piece, and each step along the middle one.
                    let indexes = met[0].compactMap { spot -> Int? in spot.hasPrefix("1 ") ? Int(spot.split(separator: " ")[1]) : nil }
                    precondition(Set(indexes).isSuperset(of: moving == "new" ? [0, 2, 3, 5, 6] : [0, 2, 3, 5]), "\(moving): \(met[0].sorted())")
                    precondition(["0 0 - -", "0 2 - -", "2 0 - -", "2 1 - -"].allSatisfy(met[0].contains), "\(moving): \(met[0].sorted())")
                } else {
                    // Sharing with either half of each pair.
                    let partners = Set(met[0].map { String($0.split(separator: " ")[2]) })
                    let halves = y == note ? ["two", "four", "lamp"] : ["one", "three", "pin"]
                    precondition(moving != "new" || partners.isSuperset(of: halves), "\(moving) \(y - height): \(met[0].sorted())")
                }
            }
        }
        wait(0.7)
        precondition(isGone(pieces) && ids.map { pieces.plannedFrame(of: $0)! } == before)
    }

    /// The File Shelf and AirDrop stay long enough to go and fetch a file, and for as long as it is dragged.
    /// A drag that never leaves this process: nothing on screen, and its own pasteboard.
    private final class Drag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard.withUniqueName()
        var draggingDestinationWindow: NSWindow? { nil }
        var draggingSourceOperationMask: NSDragOperation { .copy }
        var draggingLocation: NSPoint { .zero }
        var draggedImageLocation: NSPoint { .zero }
        var draggedImage: NSImage? { nil }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation: NSDraggingFormation = .none
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        func resetSpringLoading() {}
        deinit { draggingPasteboard.releaseGlobally() }
    }

    /// The open shelf takes the width its files need as they come and go.
    private static func checkShelfResizes() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-check-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let dropped = (1...3).map { number -> URL in
            let url = folder.appendingPathComponent("Dropped \(number).txt")
            try! Data("made up".utf8).write(to: url)
            return url
        }
        withPanel { panel in
            let store = NotchShelfStore.shared
            let notes = (0..<6).map { NotchShelfItem.text(id: UUID(), value: "Note \($0)", displayName: "Note \($0)") }
            func hold(_ count: Int) { store.setItems(Array(notes.prefix(count)), from: store) }
            defer { hold(0) }
            let pieces = panel.pieces, shelf = pieces.trayShelf
            var reduces = false, buttonsDown = 0
            var pointer = NSPoint.zero
            pieces.reducesMotion = { reduces }
            panel.pointerLocation = { pointer }
            panel.pressedMouseButtons = { buttonsDown }
            let scene = Self.scene("shelf")
            defer { withExtendedLifetime(scene.retained) {} }
            var blurPast: [CGFloat]?
            func opens(_ count: Int) {
                panel.collapseNotch(animated: false)
                hold(count)
                panel.setWingItems(left: scene.left, right: scene.right)
                panel.show(scene.row, keepStrip: false)
                pointer = NSPoint(x: panel.frame.midX, y: panel.frame.maxY - 60)
                panel.expandNotch(animated: false)
                // Only this check moves the pointer or presses it.
                panel.removeAllMonitors()
                settle(panel)
                panel.openShelfTray()
                wait(0.7)
                precondition(pieces.mode == .tray)
            }
            func width(_ count: Int) -> CGFloat { NotchFileShelfView.trayWidth(count: count) + NotchPieceLayout.padding * 2 }
            func shelfWidth() -> CGFloat { pieces.coveredFrames[0].width }
            func screenPoint(_ point: NSPoint) -> NSPoint { panel.convertPoint(toScreen: pieces.convert(point, to: nil)) }
            /// Nothing overlaps, everything is as wide as the files need, and clicks land where things are drawn.
            func check(_ count: Int, _ when: String, files: Int? = nil) {
                settle(panel)
                let frames = pieces.coveredFrames, parts = shelf.trayParts
                let look = "\(NotchLook.current.rawValue), \(count) places, \(when)"
                precondition(shelf.items.count == files ?? count && shelf.placeCount == count && !pieces.trayTicker.isRunning, "Settled: \(look)")
                precondition(frames[0].width == width(count) && shelf.bounds.width == NotchFileShelfView.trayWidth(count: count),
                             "The shelf is as wide as its files need: \(look): \(frames[0].width) for \(width(count))")
                precondition(frames[1].minX == frames[0].maxX + NotchPieceLayout.pieceGap && frames[1].width == 92, "AirDrop follows: \(look)")
                precondition(abs(frames[0].minX + frames[1].maxX - pieces.bounds.width) <= 1, "Both stay under the camera: \(look)")
                // The narrowest screen a Mac offers by default.
                precondition(frames[1].maxX - frames[0].minX <= 1280, "It fits: \(look)")
                let all = parts.files + [parts.drop] + parts.buttons.map(\.frame)
                precondition(parts.files.count == count && parts.buttons.count == (count > 0 ? 3 : 2))
                for (index, rect) in all.enumerated() {
                    precondition(shelf.bounds.contains(rect), "All of it is on the shelf: \(look): \(rect) in \(shelf.bounds)")
                    precondition(!all[(index + 1)...].contains { $0.intersects(rect) }, "Nothing overlaps: \(look): \(all)")
                }
                func hit(_ rect: NSRect) -> NSView? {
                    pieces.hitTest(pieces.superview!.convert(NSPoint(x: rect.midX, y: rect.midY), from: shelf))
                }
                for (index, rect) in parts.files.enumerated() {
                    precondition(hit(rect) === shelf && shelf.trayFile(at: NSPoint(x: rect.midX, y: rect.midY)) == index, "A file is where it is drawn: \(look)")
                }
                precondition(hit(parts.drop) === shelf, "So is the box to drop on: \(look)")
                for button in parts.buttons { precondition(hit(button.frame) === button, "So is each button: \(look)") }
                for frame in frames {
                    precondition(pieces.contains(NSPoint(x: frame.midX, y: frame.midY)), look)
                }
                precondition(!pieces.contains(NSPoint(x: frames[0].minX - 3, y: frames[0].midY))
                    && !pieces.contains(NSPoint(x: frames[1].maxX + 3, y: frames[1].midY)), "Beside it is not the notch: \(look)")
                // Up to 120 points past the edges. The same blur follows the shelf as it moves.
                if NotchGlass.isOn {
                    let blur = pieces.subviews.last { $0 is NotchGlassBlur }!.frame
                    let past = [frames[0].minX - blur.minX, blur.maxX - frames[1].maxX]
                    precondition(past == blurPast ?? past && past.allSatisfy { abs($0) <= 120 }, "The blur follows: \(look): \(past), before \(blurPast ?? [])")
                    blurPast = past
                }
            }

            for look in NotchLook.allCases where look.isPieces {
                AppSettings.notchLook = look.rawValue
                panel.applyConfiguration()
                for reduced in [false, true] {
                    reduces = reduced
                    opens(1)
                    check(1, "opened")
                    for count in [3, 6, 2, 0, 6, 1] {
                        let before = shelfWidth()
                        hold(count)
                        if reduced {
                            precondition(shelfWidth() == width(count) && !pieces.trayTicker.isRunning, "With Reduce Motion it is there at once")
                        } else {
                            precondition(pieces.trayTicker.isRunning && shelfWidth() != width(count), "It moves there: from \(before) to \(width(count))")
                            // Low Power Mode draws fewer frames, so the slide takes a little longer.
                            let limit = Date().addingTimeInterval(1.6)
                            repeat { wait(0.1) } while pieces.trayTicker.isRunning && Date() < limit
                        }
                        check(count, reduced ? "at once" : "moved")
                    }
                }
                print("Shelf \(look.rawValue): six files and AirDrop are \(pieces.coveredFrames.count == 2 ? width(6) + NotchPieceLayout.pieceGap + 92 : 0) points")
            }

            AppSettings.notchLook = NotchLook.glass.rawValue
            panel.applyConfiguration()
            reduces = true
            func airDrop(in view: NSView) -> NotchAirDropView? {
                (view as? NotchAirDropView).flatMap { $0.presentation == .tray ? $0 : nil } ?? view.subviews.lazy.compactMap { airDrop(in: $0) }.first
            }
            let other = airDrop(in: pieces)!

            // Held over the shelf or AirDrop, it keeps still so that the file still lands.
            opens(1)
            let drag = Drag()
            drag.draggingPasteboard.clearContents()
            drag.draggingPasteboard.writeObjects(dropped.map { $0 as NSURL })
            precondition(shelf.draggingEntered(drag) == .copy)
            hold(3)
            precondition(shelfWidth() == width(1), "It does not move under a file held over it")
            precondition(shelf.trayParts.files.indices.allSatisfy { shelf.trayFile(at: NSPoint(x: shelf.trayParts.files[$0].midX, y: 40)) == ($0 == 0 ? 0 : nil) },
                         "Files there is no room for yet are neither drawn nor clickable over the box to drop on")
            shelf.draggingExited(drag)
            precondition(other.draggingEntered(drag) == .copy)
            wait(0.1)
            precondition(shelfWidth() == width(1), "Nor while the file passes on to AirDrop")
            other.draggingExited(drag)
            wait(0.1)
            check(3, "after the drag left")
            // Several files in one drop.
            precondition(shelf.draggingEntered(drag) == .copy && shelf.prepareForDragOperation(drag) && shelf.performDragOperation(drag))
            shelf.draggingEnded(drag)
            wait(0.1)
            check(4, "three dropped at once", files: 6)

            // The x, on the pile it is drawn on.
            let last = shelf.trayParts.files[3]
            func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: shelf.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            let cross = NSPoint(x: last.maxX - 9, y: last.maxY - 9)
            shelf.mouseMoved(with: mouse(.mouseMoved, cross))
            shelf.mouseDown(with: mouse(.leftMouseDown, cross))
            check(3, "a pile removed with its x")

            // Made narrower under the pointer, it does not close: where it was still counts.
            let room = NSPoint(x: pieces.coveredFrames[0].minX + 6, y: pieces.coveredFrames[0].midY)
            pointer = screenPoint(room)
            shelf.clearAll()
            check(0, "cleared")
            precondition(!pieces.contains(room) && panel.ignoresMouseEvents, "Clicks there go to what is behind")
            panel.handleLeftMouseUp()
            precondition(panel.scheduledCollapseDeadline == nil, "The shelf does not close for having become narrower")
            pointer = NSPoint(x: pointer.x - 300, y: pointer.y - 300)
            panel.handleLeftMouseUp()
            precondition(panel.scheduledCollapseDeadline != nil && !pieces.isInRoomGivenUp(room), "Leaving closes it as ever")

            // Closed on the way, nothing is left running.
            reduces = false
            opens(1)
            hold(6)
            precondition(pieces.trayTicker.isRunning)
            panel.collapseNotch(animated: false)
            wait(0.1)
            precondition(!pieces.trayTicker.isRunning)
        }
    }

    /// Hundreds of files dropped together stay one pile, which comes back out in one drag.
    private static func checkShelfPiles() {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("shelf-pile-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        func make(_ folder: String, _ count: Int) -> [URL] {
            let directory = root.appendingPathComponent(folder)
            try! files.createDirectory(at: directory, withIntermediateDirectories: true)
            return (1...count).map { number in
                let url = directory.appendingPathComponent("\(folder) \(number).txt")
                try! Data("made up".utf8).write(to: url)
                return url
            }
        }
        let photos = make("Photos", 500), scans = make("Scans", 3), gone = make("Gone", 2)

        withPanel { _ in
            AppSettings.notchLook = NotchLook.glass.rawValue
            let suite = "mtmr.selftest.piles.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = NotchShelfStore(defaults: defaults)
            let frame = NSRect(x: 0, y: 0, width: NotchFileShelfView.trayWidth(count: 6), height: NotchPieceLayout.trayHeight - 10)
            let shelf = NotchFileShelfView(frame: frame, store: store)
            shelf.presentation = .tray
            let bar = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 220, height: 30), store: store)
            var changes = 0
            shelf.onItemsDidChange = { _ in changes += 1 }

            @discardableResult
            func drop(_ urls: [URL]) -> TimeInterval {
                let drag = Drag()
                drag.draggingPasteboard.clearContents()
                drag.draggingPasteboard.writeObjects(urls.map { $0 as NSURL })
                let start = CFAbsoluteTimeGetCurrent()
                precondition(shelf.performDragOperation(drag))
                shelf.layoutSubtreeIfNeeded()
                return CFAbsoluteTimeGetCurrent() - start
            }
            func paths(_ dragging: [NSDraggingItem]) -> [String] { dragging.compactMap { ($0.item as? NSURL)?.path } }
            func choose(_ title: String, in menu: NSMenu) {
                let entry = menu.item(withTitle: title)!
                precondition(NSApp.sendAction(entry.action!, to: entry.target, from: entry))
                shelf.layoutSubtreeIfNeeded()
            }

            let took = drop(photos)
            print(String(format: "Shelf: 500 files dropped in %.3f s", took))
            precondition(took < 1, "500 files took \(took) s")
            precondition(shelf.items.count == 500 && shelf.debugPlaceNames == ["Photos"] && shelf.debugPlaceTitles == ["500 files from Photos"],
                         "One place, named after the folder: \(shelf.debugPlaceTitles)")
            precondition(bar.items.count == 500 && bar.placeCount == 1, "Other shelf views see the pile")
            precondition(shelf.notchReadout.detail == "Photos 498.txt, Photos 499.txt, Photos 500.txt")
            drop(scans)
            precondition(shelf.debugPlaceNames == ["Photos", "Scans"], "A second drop is a second place")

            var dragging = shelf.draggingItems(forPlace: 0, at: .zero)
            precondition(paths(dragging) == photos.map(\.path), "Its own files in order, and none of the other drop's")
            func hasPicture(_ item: NSDraggingItem) -> Bool { item.imageComponents?.contains { $0.contents != nil } == true }
            precondition(hasPicture(dragging[0]) && !dragging.dropFirst().contains(where: hasPicture), "Only the first has a picture")
            try! files.removeItem(at: photos[7])
            dragging = shelf.draggingItems(forPlace: 0, at: .zero)
            precondition(paths(dragging) == photos.map(\.path).filter { $0 != photos[7].path } && shelf.debugStatus == "1 file has moved",
                         "A file that has moved is left out")
            try! Data("made up".utf8).write(to: photos[7])
            drop(gone)
            gone.forEach { try! files.removeItem(at: $0) }
            precondition(shelf.draggingItems(forPlace: 2, at: .zero).isEmpty && shelf.debugStatus == "2 files have moved", "With none left there is no drag")
            choose("Remove All", in: shelf.pileMenu(forPlace: 2))

            drop(scans)
            precondition(shelf.items.count == 503 && shelf.debugPlaceNames == ["Photos", "Scans"], "Dropped again, nothing is doubled")
            drop(photos)
            precondition(shelf.items.count == 503 && shelf.debugPlaceNames == ["Scans", "Photos"], "And it becomes the newest")

            // The x takes a whole pile off the shelf, and nothing off the disk.
            func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: shelf.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            let second = shelf.trayParts.files[1]
            let cross = NSPoint(x: second.maxX - 9, y: second.maxY - 9)
            shelf.mouseMoved(with: mouse(.mouseMoved, cross))
            precondition(shelf.toolTip == "500 files from Photos\nDrag to take them all out. Click to open.")
            shelf.mouseDown(with: mouse(.leftMouseDown, cross))
            precondition(shelf.debugPlaceNames == ["Scans"] && shelf.items.count == 3 && photos.allSatisfy { files.fileExists(atPath: $0.path) })

            drop(photos)
            let small = shelf.pileMenu(forPlace: 0)
            precondition(small.items.map(\.title) == ["3 files from Scans", "Open", "Show in Finder", "Copy All", "AirDrop All", "Show Separately", "", "Remove All"]
                         && !small.items[0].isEnabled)
            precondition(shelf.pileMenu(forPlace: 1).item(withTitle: "Show Separately") == nil, "Only a small pile can be spread out")
            let tools = shelf.buildSmartActionsMenu(focusedPlace: nil)
            precondition(tools.items.prefix(2).map(\.title) == ["3 files from Scans", "500 files from Photos"] && tools.items.prefix(2).allSatisfy { $0.submenu != nil },
                         "Each pile is in the tools menu")
            let before = changes
            choose("Show Separately", in: small)
            precondition(shelf.items.count == 503 && shelf.placeCount == 4 && bar.placeCount == 4 && changes > before,
                         "Spread out, each takes a place, here and on every other shelf view")

            store.clearAfterDragOut = true
            drop(scans)
            precondition(shelf.debugPlaceNames == ["Photos", "Scans"])
            _ = shelf.draggingItems(forPlace: 1, at: .zero)
            shelf.finishDrag([])
            precondition(shelf.items.count == 503, "A drag that lands nowhere clears nothing")
            _ = shelf.draggingItems(forPlace: 1, at: .zero)
            shelf.finishDrag(.copy)
            precondition(shelf.debugPlaceNames == ["Photos"] && shelf.items.count == 500, "Only the pile that was dragged is cleared")
            store.clearAfterDragOut = false

            // Ten places scroll, and only what shows can be pointed at.
            shelf.clearAll()
            shelf.addItems((1...10).map { .text(id: UUID(), value: "Note \($0)", displayName: "Note \($0)") })
            shelf.layoutSubtreeIfNeeded()
            let room = shelf.trayView.room
            precondition(room == 4 * 61 && shelf.trayView.scroll == room, "The newest is in view")
            func wheel(_ amount: Int32, _ units: CGScrollEventUnit = .pixel, sideways: Bool = false) {
                let event = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: sideways ? 0 : amount, wheel2: sideways ? amount : 0, wheel3: 0)!
                shelf.scrollWheel(with: NSEvent(cgEvent: event)!)
            }
            func checkHits() {
                let parts = shelf.trayParts, window = shelf.trayView.window
                precondition(window.maxX <= parts.drop.minX, "Files never show over the box to drop on")
                for (index, rect) in parts.files.enumerated() {
                    let middle = NSPoint(x: rect.midX, y: rect.midY), seen = rect.intersection(window)
                    precondition(shelf.trayFile(at: middle) == (window.contains(middle) ? index : nil), "Only what shows is hit: \(index)")
                    if !seen.isEmpty { precondition(shelf.trayFile(at: NSPoint(x: seen.midX, y: seen.midY)) == index) }
                }
                for x in stride(from: parts.drop.minX, to: parts.drop.maxX, by: 4) {
                    precondition(shelf.trayFile(at: NSPoint(x: x, y: parts.drop.midY)) == nil)
                }
            }
            checkHits()
            wheel(5000)
            precondition(shelf.trayView.scroll == 0, "It stops at the oldest")
            checkHits()
            wheel(-90)
            precondition(shelf.trayView.scroll == 90)
            checkHits()
            wheel(-5000, sideways: true)
            precondition(shelf.trayView.scroll == room, "And at the newest, sideways too")
            wheel(1, .line)
            precondition(shelf.trayView.scroll == room - 61, "A wheel with notches goes a file at a time: \(shelf.trayView.scroll)")
            wheel(-1, .line)
            precondition(shelf.trayView.scroll == room)
            checkHits()
            (0..<3).forEach { _ in shelf.removeItem(at: 0) }
            shelf.layoutSubtreeIfNeeded()
            precondition(shelf.trayView.room == 61 && shelf.trayView.scroll == 61, "Still in range after files leave")
            checkHits()
            shelf.removeItem(at: 0)
            shelf.layoutSubtreeIfNeeded()
            wheel(5000)
            precondition(shelf.trayView.room == 0 && shelf.trayView.scroll == 0, "Six or fewer do not scroll")

            // The classic bar has a chip for a pile, and keeps the newest in view.
            shelf.clearAll()
            shelf.addItems((1...9).map { .text(id: UUID(), value: "Note \($0)", displayName: "Note \($0)") })
            drop(photos)
            bar.layoutSubtreeIfNeeded()
            precondition(bar.placeCount == 10 && bar.debugOverflowBadgeRect != nil && bar.debugDisplayedItemNames.last == "Photos",
                         "\(bar.debugDisplayedItemNames)")
            precondition(bar.intrinsicContentSize.width < 320, "It grows no wider than six chips: \(bar.intrinsicContentSize.width)")

            // Screenshots Brim adds are never a pile, and pasted images stop at twenty.
            shelf.clearAll()
            shelf.addItems((1...8).map { .file(id: UUID(), url: photos[$0], icon: NSImage(), displayName: "Shot \($0)") }, autoAdded: true)
            precondition(shelf.debugPlaceNames == (3...8).map { "Shot \($0)" }, "\(shelf.debugPlaceNames)")
            shelf.clearAll()
            func image(_ number: Int) -> NotchShelfItem {
                .image(id: UUID(), thumbnail: NSImage(), data: Data("image \(number)".utf8), pasteboardType: .png, displayName: "Image \(number)")
            }
            precondition(!shelf.addItems((1...25).map(image)) && shelf.items.count == NotchFileShelfView.maxPastedImages
                         && shelf.items.last?.displayName == "Image 20" && shelf.debugStatus == "Shelf is full")
            precondition(shelf.addItems([image(1)]) && shelf.items.count == 20 && shelf.items.last?.displayName == "Image 1", "One already held can come again")
        }
    }

    /// A pile opens as a grid, to take single files out of. No pop-up is shown and nothing is really dragged.
    private static func checkShelfPileGrid() {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("shelf-grid-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        func make(_ folder: String, _ count: Int) -> [URL] {
            let directory = root.appendingPathComponent(folder)
            try! files.createDirectory(at: directory, withIntermediateDirectories: true)
            return (1...count).map { number in
                let url = directory.appendingPathComponent("\(folder) \(number).txt")
                try! Data("made up".utf8).write(to: url)
                return url
            }
        }
        let photos = make("Photos", 500), scans = make("Scans", 3)

        withPanel { _ in
            AppSettings.notchLook = NotchLook.glass.rawValue
            let suite = "mtmr.selftest.grid.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = NotchShelfStore(defaults: defaults)
            let frame = NSRect(x: 0, y: 0, width: NotchFileShelfView.trayWidth(count: 6), height: NotchPieceLayout.trayHeight - 10)
            let shelf = NotchFileShelfView(frame: frame, store: store)
            shelf.presentation = .tray
            func drop(_ urls: [URL]) -> UUID {
                shelf.addItems(urls.map { .file(id: UUID(), url: $0, icon: NSImage(), displayName: $0.lastPathComponent) })
                return store.piles[shelf.items.last!.id]!
            }
            func path(_ item: Int) -> IndexPath { IndexPath(item: item, section: 0) }

            let pile = drop(photos)
            shelf.layoutSubtreeIfNeeded()
            let start = CFAbsoluteTimeGetCurrent()
            let grid = shelf.makePileGrid(pile)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: grid.view.frame.size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView!.addSubview(grid.view)
            window.contentView!.layoutSubtreeIfNeeded()
            let took = CFAbsoluteTimeGetCurrent() - start
            let view = grid.checkGrid, scroll = view.enclosingScrollView!
            print(String(format: "Shelf: a 500-file pile opened in %.3f s with %d cells", took, view.visibleItems().count))
            precondition(took < 0.5, "It took \(took) s")
            precondition(view.numberOfItems(inSection: 0) == 500 && (15...30).contains(view.visibleItems().count) && view.subviews.count <= 40,
                         "Only the cells on screen are made: \(view.visibleItems().count), \(view.subviews.count)")
            func labels(_ root: NSView) -> [String] { ((root as? NSTextField).map { [$0.stringValue] } ?? []) + root.subviews.flatMap(labels) }
            func titled(_ title: String) -> Bool { labels(grid.view).contains(title) }
            precondition(titled("500 files from Photos") && grid.view.frame.width == NotchPopoverStyle.listWidth, "\(labels(grid.view).prefix(1))")
            let columns = Set(view.visibleItems().map { $0.view.frame.minX })
            precondition(columns.count == 4 && scroll.frame.height < 3.8 * 84, "Four to a row, three and a half rows: \(columns.count) \(scroll.frame.height)")
            // With a mouse, macOS can give the scroll bar room of its own.
            scroll.scrollerStyle = .legacy
            window.contentView!.layoutSubtreeIfNeeded()
            let narrower = Set(view.visibleItems().map { $0.view.frame.minX })
            precondition(scroll.contentSize.width < scroll.frame.width && narrower.count == 4, "Still four beside a scroll bar: \(narrower.sorted()) in \(scroll.contentSize.width)")
            scroll.scrollerStyle = .overlay
            window.contentView!.layoutSubtreeIfNeeded()
            precondition(view.acceptsFirstMouse(for: nil) && view.visibleItems().allSatisfy { $0.view.acceptsFirstMouse(for: nil) })

            func written(_ paths: [IndexPath]) -> [String] {
                paths.compactMap { (grid.collectionView(view, pasteboardWriterForItemAt: $0) as? NSURL)?.path }
            }
            func paths(_ urls: [URL]) -> [String] { urls.map(\.path) }
            precondition(written([path(3)]) == paths([photos[3]]), "A cell carries its own file")
            view.selectionIndexPaths = [path(3), path(8)]
            precondition(written(view.selectionIndexPaths.sorted()) == paths([photos[3], photos[8]]), "Two selected carry those two")

            // Scrolled part way, one file is dragged out to be cleared.
            store.clearAfterDragOut = true
            view.selectionIndexPaths = []
            scroll.contentView.scroll(to: NSPoint(x: 0, y: 840))
            scroll.reflectScrolledClipView(scroll.contentView)
            window.contentView!.layoutSubtreeIfNeeded()
            grid.startDrag([path(52)])
            grid.endDrag([])
            precondition(shelf.items.count == 500, "A drag that lands nowhere clears nothing")
            grid.startDrag([path(52)])
            grid.endDrag(.copy)
            window.contentView!.layoutSubtreeIfNeeded()
            precondition(shelf.items.count == 499 && shelf.items.allSatisfy { store.piles[$0.id] == pile } && !grid.files.contains { $0.fileURL == photos[52] },
                         "Only the file that was dragged leaves, and the rest stay one pile")
            precondition(view.numberOfItems(inSection: 0) == 499 && titled("499 files from Photos") && scroll.contentView.bounds.minY == 840,
                         "The grid keeps up and stays where it was: \(scroll.contentView.bounds.minY)")
            store.clearAfterDragOut = false

            // A file that has moved is left behind.
            try! files.removeItem(at: photos[10])
            precondition(written([path(9), path(10), path(11)]) == paths([photos[9], photos[11]]))
            let press = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            precondition(grid.collectionView(view, canDragItemsAt: [path(9), path(10)], with: press) && shelf.debugStatus == "1 file has moved")
            store.clearAfterDragOut = true
            grid.startDrag([path(9), path(10)])
            grid.endDrag(.copy)
            precondition(shelf.items.count == 498 && grid.files.contains { $0.fileURL == photos[10] }, "The one that moved is not cleared as dragged")
            store.clearAfterDragOut = false

            // A right click acts on the selection if it is in it.
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            window.contentView!.layoutSubtreeIfNeeded()
            func rightClick(_ item: Int) -> [String] {
                let cell = view.layoutAttributesForItem(at: path(item))!.frame
                let event = NSEvent.mouseEvent(with: .rightMouseDown, location: view.convert(NSPoint(x: cell.midX, y: cell.midY), to: nil), modifierFlags: [],
                                               timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                return view.menu(for: event)?.items.map(\.title) ?? []
            }
            view.selectionIndexPaths = [path(0), path(1)]
            precondition(rightClick(1) == ["Show in Finder", "Copy", "", "Remove from Shelf"] && view.selectionIndexPaths == [path(0), path(1)])
            precondition(rightClick(2) == ["Open Preview", "Show in Finder", "Copy", "", "Remove from Shelf"] && view.selectionIndexPaths == [path(2)])

            // Removing the selection, by the Delete key, never touches the disk.
            view.selectionIndexPaths = [path(0), path(1)]
            let gone = [grid.files[0], grid.files[1]].compactMap(\.fileURL)
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51)!)
            precondition(shelf.items.count == 496 && gone.count == 2 && !grid.files.contains { gone.contains($0.fileURL!) }
                         && gone.allSatisfy { files.fileExists(atPath: $0.path) } && view.selectionIndexPaths.isEmpty)
            view.selectionIndexPaths = [path(5)]
            let kept = grid.files[5].id
            shelf.removeItems([grid.files[0].id])
            precondition(view.selectionIndexPaths == [path(4)] && grid.files[4].id == kept, "What is selected stays selected")

            // Scrolled through quickly, the cells on screen still get their pictures.
            let end = view.collectionViewLayout!.collectionViewContentSize.height - scroll.contentView.bounds.height
            for y in stride(from: 0, through: end, by: 170) + [end] {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                window.contentView!.layoutSubtreeIfNeeded()
                wait(0.002)
            }
            func pictured() -> Bool { view.visibleItems().allSatisfy { ($0 as! NotchShelfPileCell).hasPicture } }
            let deadline = Date().addingTimeInterval(20)
            while !pictured(), Date() < deadline { wait(0.1) }
            precondition(pictured(), "Cells were left without their pictures")
            precondition(view.subviews.count <= 60, "Cells are used again: \(view.subviews.count)")

            var closed = false
            grid.close = { closed = true }
            view.selectAll(nil)
            grid.removeSelected()
            precondition(shelf.items.isEmpty && closed, "With none left it closes")

            // A small pile is shorter, and its grid may stay with one file.
            let small = drop(scans)
            let menu = shelf.pileMenu(forPlace: 0).items.map(\.title)
            precondition(menu.prefix(2) == ["3 files from Scans", "Open"] && shelf.openPileMenu(small).items.map(\.title) == menu.filter { $0 != "Open" })
            let three = shelf.makePileGrid(small)
            closed = false
            three.close = { closed = true }
            precondition(three.view.frame.height <= 140, "One row is short: \(three.view.frame.height)")
            shelf.removeItems(Set(shelf.items.prefix(2).map(\.id)))
            precondition(!closed && three.files.count == 1 && labels(three.view).contains("1 file from Scans"))
            shelf.removeItem(at: 0)
            precondition(closed)
        }
    }

    private static func checkShelfStaysOpen() {
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isFileTrayOpen: true)) == .collapseAfter(6))
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext()) == .collapseAfter(0.85), "The notch itself keeps its own timing")
        withPanel { panel in
            AppSettings.notchLook = NotchLook.dials.rawValue
            let scene = Self.scene("shelf")
            defer { withExtendedLifetime(scene.retained) {} }
            panel.setWingItems(left: scene.left, right: scene.right)
            panel.show(scene.row, keepStrip: false)
            let away = NSPoint(x: panel.frame.midX - 400, y: panel.frame.minY - 300)
            var pointer = away, buttons = 0
            panel.pointerLocation = { pointer }
            panel.pressedMouseButtons = { buttons }
            func left() -> TimeInterval { (panel.scheduledCollapseDeadline ?? 0) - CFAbsoluteTimeGetCurrent() }
            func opens() {
                panel.expandNotch(animated: false)
                // Only this check moves the pointer or presses it.
                panel.removeAllMonitors()
                settle(panel)
                panel.openShelfTray()
                precondition(panel.pieces.mode == .tray)
            }
            func press() {
                buttons = 1
                panel.handleOutsideOrNotchClick(at: pointer)
            }
            func release() {
                buttons = 0
                panel.handleLeftMouseUp()
            }

            opens()
            precondition(left() > 5.5 && left() <= 6, "The File Shelf waits about six seconds: \(left())")
            wait(4)
            precondition(panel.isNotchOpen)

            // Pressing on a file elsewhere and dragging it, for longer than any delay.
            press()
            precondition(panel.isNotchOpen, "Pressing on a file must not put the File Shelf away")
            wait(6.5)
            precondition(panel.isNotchOpen, "A file is still being dragged")
            pointer.x += 200
            release()
            precondition(panel.isNotchOpen && left() > 5.5, "The delay starts again after the drag: \(left())")

            // A drag that ends without Brim hearing of the release.
            press()
            pointer.x += 100
            buttons = 0
            wait(0.8)
            precondition(panel.isNotchOpen && left() > 5 && left() <= 6, "\(left())")
            wait(6)
            precondition(!panel.isNotchOpen, "Left alone, it closes")

            // A plain click elsewhere still puts it away, as soon as it is let go.
            opens()
            press()
            release()
            precondition(!panel.isNotchOpen)
            // The ordinary notch closes on the press, and keeps its own timing.
            panel.expandNotch(animated: false)
            panel.removeAllMonitors()
            panel.handleLeftMouseUp()
            precondition(left() > 0 && left() <= 0.85, "\(left())")
            press()
            precondition(!panel.isNotchOpen && panel.scheduledCollapseDeadline == nil)
            buttons = 0
        }
        print("PASS: the File Shelf stays for six seconds and through a drag, and still closes on a click elsewhere.")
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

    /// Pictures of a widget in the hand over a half spot, a full spot and an empty piece.
    private static func renderCarrying(to folder: URL) {
        func button(_ id: String, _ title: String) -> [String: Any] { widget("staticButton", id, nil, ["title": title]) }
        let layout = [button("study", "Study"), button("awake", "Awake"), button("note", "Note"), widget("battery", "battery"),
                      widget("notchAirDrop", "airdrop", "rightWing")]
        let timer = widget("pomodoro", "new", nil, ["workTime": 1500, "restTime": 300])
        for look in [NotchLook.dials, .blocks] {
            withStudio(layout, look: look) { _, panel in
                let note = panel.tileCenter("note")!, battery = panel.tileCenter("battery")!
                let pieces = panel.pieces
                for (name, item, point) in [("half", button("new", "Lamp"), NSPoint(x: note.x, y: note.y + 16)),
                                            ("full", timer, NSPoint(x: battery.x - 30, y: battery.y)),
                                            ("empty", button("new", "Lamp"), NSPoint(x: 0, y: battery.y))] {
                    precondition(panel.pickUp(id: "new", item: item, name: "New", symbol: "star", home: ["zone": "bar"], groups: [],
                                              at: NSPoint(x: point.x, y: panel.frame.minY - 400)))
                    // The empty left piece is only there while something is carried.
                    let target = name == "empty" ? NSPoint(x: panel.convertToScreen(pieces.convert(pieces.left.frame, to: nil)).midX, y: point.y) : point
                    panel.moveCarry(to: target)
                    wait(0.8)
                    let bitmap = picture(of: panel, light: false)
                    NSGraphicsContext.saveGraphicsState()
                    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
                    NSGraphicsContext.current = context
                    panel.drawCarried(in: context.cgContext)
                    NSGraphicsContext.restoreGraphicsState()
                    try! bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("carry-\(look.rawValue)-\(name).png"))
                    panel.cancelCarry()
                    wait(0.5)
                }
            }
        }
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
                    for name in palette.id == "tide" ? ["everyday", "small", "crowded", "soon"] : ["everyday"] {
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
                    }
                }
                NotchPalette.current = NotchPalette.all[0]
                AppSettings.simulatorNotchStyle = "pill"
                let scene = Self.scene("everyday")
                panel.setWingItems(left: scene.left, right: scene.right)
                panel.show(scene.row, keepStrip: false)
                panel.applyConfiguration()
                panel.refreshPalette()
                panel.expandNotch(animated: false)
                save("\(look.rawValue)-pill")
                panel.collapseNotch(animated: false)
                AppSettings.simulatorNotchStyle = "notch"
                panel.applyConfiguration()
                withExtendedLifetime(scene.retained) {}
                let filled = Self.addedScene()
                defer { withExtendedLifetime(filled.retained) {} }
                panel.setWingItems(left: filled.left, right: filled.right)
                panel.show(filled.row, keepStrip: false)
                panel.expandNotch(animated: false)
                save("added-\(look.rawValue)")
                panel.collapseNotch(animated: false)
            }
        }
        renderCarrying(to: folder)
        withPanel { panel in
            AppSettings.notchLook = NotchLook.dials.rawValue
            let scene = Self.scene("everyday")
            defer { withExtendedLifetime(scene.retained) {} }
            panel.setWingItems(left: scene.left, right: scene.right)
            panel.show(scene.row, keepStrip: false)
            panel.expandNotch(animated: false)
            func write(_ image: NSBitmapImageRep, _ name: String) {
                try! image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("shelf-dials-\(name).png"))
            }
            renderShelfPiles(panel, pop: { controller, name in write(NotchPopoverChecks.draw(controller).0, name) }) { name in
                write(picture(of: panel, light: false), name)
            }
        }
        renderGlassShelf(to: folder)
        print("PASS: rendered the notch in pieces to \(path)")
    }
}
#endif
