#if STUDIO_SELF_TEST
import Cocoa
import QuartzCore

/// Pictures of the Liquid Glass notch. Real glass only shows on screen, so the real panel is
/// put far off every display, in a window space that is never shown, and pictured from there.
enum NotchGlassStage {
    private typealias ListImage = @convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias Edit = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias Active = @convention(c) (Int32) -> UInt64

    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) }
    }
    private static let connection = symbol("CGSMainConnectionID", Connection.self)?()
    private static let space: UInt64? = connection.flatMap { c in symbol("CGSSpaceCreate", Create.self)?(c, 1, nil) }

    /// Stops everything if the window could be seen, and moves it to the hidden space, where a
    /// locked Mac does not shrink it.
    static func hide(_ window: NSWindow) {
        guard !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) else {
            window.orderOut(nil)
            fatalError("A render window landed on a screen: \(window.frame)")
        }
        guard let connection, let space, let add = symbol("CGSAddWindowsToSpaces", Edit.self),
              let remove = symbol("CGSRemoveWindowsFromSpaces", Edit.self), let active = symbol("CGSGetActiveSpace", Active.self) else { return }
        let windows = [window.windowNumber] as CFArray
        add(connection, windows, [space] as CFArray)
        remove(connection, windows, [active(connection)] as CFArray)
    }

    static func wait(_ time: TimeInterval) {
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(time))
    }

    /// What the window server composites for this window, glass and all.
    static func capture(_ window: NSWindow, after time: TimeInterval = 0.6) -> CGImage {
        window.contentView?.layoutSubtreeIfNeeded()
        window.display()
        wait(time)
        let list = symbol("CGWindowListCreateImage", ListImage.self)
        // Only this window, at full resolution and without its frame.
        guard let image = list?(.null, 8, CGWindowID(window.windowNumber), 1 | 8)?.takeRetainedValue() else { fatalError("No picture of the window") }
        return image
    }

    /// Several windows as the window server stacks them.
    static func capture(together windows: [NSWindow]) -> CGImage {
        typealias FromArray = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        wait(0.6)
        var ids: [UnsafeRawPointer?] = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        let list = CFArrayCreate(nil, &ids, ids.count, nil)!
        let make = symbol("CGWindowListCreateImageFromArray", FromArray.self)
        guard let image = make?(.null, list, 1 | 8)?.takeRetainedValue() else { fatalError("No picture of the windows") }
        return image
    }

    // MARK: Pictures

    static func context(_ size: NSSize) -> CGContext {
        let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        return context
    }

    static func draw(_ size: NSSize, _ body: () -> Void) -> CGImage {
        let context = context(size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()!
    }

    enum Backdrop: String { case dark, color, light, warm }

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }

    private static let prose = """
    The reading list for the autumn seminar is ready. Chapter four covers tides, currents and the shape of a coast, \
    and the field notes from last spring are worth a second look. Bring a notebook and two soft pencils. The lab \
    moves to room 214 after the break. Draft the summary before Thursday, then send it round for comments. We will \
    walk the shore at low water, measure the ripples and compare them with the chart from the harbor office.
    """

    /// Sharp text, as an app shows it, filling this rect from its top.
    static func words(in rect: NSRect, _ color: NSColor, size: CGFloat = 13, weight: NSFont.Weight = .regular, from start: Int = 0) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        let text = String(repeating: prose + " ", count: 8).dropFirst(start)
        (String(text) as NSString).draw(with: rect, options: [.usesLineFragmentOrigin],
                                        attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
    }

    private static func fill(_ color: NSColor, _ rect: NSRect, radius: CGFloat = 0) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    /// An app window with its title bar and a column or two of text.
    private static func appWindow(_ frame: NSRect, paper: NSColor, bar: NSColor, ink: NSColor, title: String) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.4)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.set()
        fill(paper, frame, radius: 12)
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).addClip()
        fill(bar, NSRect(x: frame.minX, y: frame.maxY - 28, width: frame.width, height: 28))
        for (index, color) in [rgb(255, 95, 87), rgb(254, 188, 46), rgb(40, 200, 64)].enumerated() {
            fill(color, NSRect(x: frame.minX + 12 + CGFloat(index) * 20, y: frame.maxY - 20, width: 12, height: 12), radius: 6)
        }
        (title as NSString).draw(at: NSPoint(x: frame.minX + 80, y: frame.maxY - 22), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink])
        let columns = frame.width > 700 ? 2 : 1
        let width = (frame.width - 24 * CGFloat(columns + 1)) / CGFloat(columns)
        for column in 0..<columns {
            words(in: NSRect(x: frame.minX + 24 + CGFloat(column) * (width + 24), y: frame.minY - 200, width: width, height: frame.height - 36 + 200), ink, from: column * 137)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    static let wallpaper = NSImage(contentsOfFile: "/System/Library/Desktop Pictures/Sonoma.heic")

    /// Sand, rock and a low sun: a warm picture with soft slopes and hard edges, as a photo has.
    private static func dunes(_ size: NSSize) {
        NSGradient(colors: [rgb(196, 128, 82), rgb(226, 180, 130), rgb(236, 214, 182)])?.draw(in: NSRect(origin: .zero, size: size), angle: 90)
        fill(rgb(255, 236, 196), NSRect(x: size.width * 0.3, y: size.height - 92, width: 54, height: 54), radius: 27)
        // Each slope from left to right: where it starts, its two pulls and where it ends, in heights above the foot.
        let slopes: [(CGFloat, CGFloat, CGFloat, CGFloat, NSColor, NSColor)] = [
            (0.66, 0.86, 0.44, 0.70, rgb(214, 144, 88), rgb(232, 176, 116)),
            (0.40, 0.56, 0.82, 0.48, rgb(160, 92, 52), rgb(204, 124, 64)),
            (0.58, 0.22, 0.34, 0.56, rgb(96, 62, 42), rgb(150, 96, 60)),
            (0.12, 0.44, 0.16, 0.30, rgb(60, 40, 28), rgb(112, 74, 48)),
        ]
        for (start, first, second, end, low, high) in slopes {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: 0))
            path.line(to: NSPoint(x: 0, y: size.height * start))
            path.curve(to: NSPoint(x: size.width, y: size.height * end), controlPoint1: NSPoint(x: size.width * 0.34, y: size.height * first),
                       controlPoint2: NSPoint(x: size.width * 0.66, y: size.height * second))
            path.line(to: NSPoint(x: size.width, y: 0))
            path.close()
            NSGradient(starting: low, ending: high)?.draw(in: path, angle: 90)
        }
        // Rocks and pale stones, so that there is something sharp to blur.
        var seed: UInt64 = 7
        func next() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return CGFloat(seed >> 40) / CGFloat(1 << 24)
        }
        for index in 0..<90 {
            let x = next() * size.width, y = size.height - 40 - next() * 170, side = 3 + next() * next() * 18
            let color = index % 3 == 0 ? rgb(240, 222, 196, 0.9) : rgb(74, 46, 30, 0.8)
            fill(color, NSRect(x: x, y: y, width: side * (1.1 + next() * 0.7), height: side), radius: side / 2)
        }
    }

    /// A desktop to stand the notch on: a dark window on a dark wallpaper, a window partly over
    /// a picture, or a white page. All of the text is sharp, so that the glass has to blur it.
    static func backdrop(_ kind: Backdrop, _ size: NSSize, menuHeight: CGFloat) -> CGImage {
        draw(size) {
            let all = NSRect(origin: .zero, size: size)
            let top = size.height - menuHeight - 5
            switch kind {
            case .dark:
                NSGradient(colors: [rgb(8, 12, 24), rgb(24, 32, 56), rgb(14, 18, 34)])?.draw(in: all, angle: 20)
                appWindow(NSRect(x: size.width * 0.07, y: -40, width: size.width * 0.86, height: top + 40),
                          paper: rgb(24, 25, 28), bar: rgb(42, 43, 47), ink: rgb(222, 224, 228), title: "Field Notes")
            case .color:
                if let wallpaper, wallpaper.size.width > 0 {
                    // The middle of the picture, where its colors meet, is what stands behind the notch.
                    // A tall picture takes more of it, so that none of the scenery is bare.
                    let aspect = wallpaper.size.height / wallpaper.size.width
                    let width = max(size.width, size.height / 0.6 / aspect), height = width * aspect
                    wallpaper.draw(in: NSRect(x: (size.width - width) / 2, y: size.height - height * 0.6, width: width, height: height))
                } else {
                    NSGradient(colors: [rgb(20, 92, 170), rgb(120, 62, 170), rgb(232, 88, 110), rgb(250, 160, 70)])?.draw(in: all, angle: 8)
                }
                appWindow(NSRect(x: size.width * 0.56, y: -40, width: size.width * 0.36, height: top + 16),
                          paper: rgb(250, 250, 251), bar: rgb(232, 232, 235), ink: rgb(40, 42, 48), title: "Reading List")
            case .warm:
                dunes(size)
            case .light:
                fill(rgb(214, 220, 228), all)
                appWindow(NSRect(x: size.width * 0.05, y: -40, width: size.width * 0.9, height: top + 40),
                          paper: rgb(255, 255, 255), bar: rgb(244, 244, 246), ink: rgb(30, 32, 38), title: "Seminar")
            }
            // The menu bar, with nobody's own menus in it.
            fill(kind == .light ? rgb(246, 246, 248, 0.92) : rgb(10, 12, 18, 0.45), NSRect(x: 0, y: size.height - menuHeight, width: size.width, height: menuHeight))
            let ink = kind == .light ? NSColor.black : NSColor.white
            func label(_ text: String, _ x: CGFloat, _ weight: NSFont.Weight = .regular) {
                (text as NSString).draw(at: NSPoint(x: x, y: size.height - menuHeight / 2 - 8), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: ink])
            }
            // A picture of one pop-up is too narrow for both ends of a menu bar.
            guard size.width > 900 else { return }
            var x: CGFloat = 22
            for (index, title) in ["Notes", "File", "Edit", "Format", "View", "Window", "Help"].enumerated() {
                label(title, x, index == 0 ? .bold : .regular)
                x += NotchTile.width(title, .systemFont(ofSize: 13, weight: index == 0 ? .bold : .regular)) + 20
            }
            label("Fri 25 Dec  10:24", size.width - 130)
        }
    }

    static func save(_ image: CGImage, _ folder: URL, _ name: String) {
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try! data.write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// A window for pictures of parts that are not the notch panel itself.
    static func window(_ size: NSSize, backdrop: CGImage) -> NSPanel {
        let panel = NotchGlassPanel(contentRect: NSRect(x: -9000, y: 100, width: size.width, height: size.height),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 20)
        panel.collectionBehavior = [.ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named: .darkAqua)
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.contents = backdrop
        panel.contentView = content
        panel.orderFrontRegardless()
        hide(panel)
        panel.alphaValue = 1
        return panel
    }
}

extension NotchPieceChecks {
    private struct GlassScene {
        var left: [NSTouchBarItem] = []
        var middle: [NSTouchBarItem] = []
        var right: [NSTouchBarItem] = []
    }

    private static func sample(_ id: String, _ type: ItemType, _ kind: NotchReadout.Kind, name: String? = nil, detail: String? = nil) -> SampleItem {
        SampleItem("glass.\(id)", readout(type, kind, name: name, detail: detail))
    }
    private static func button(_ id: String, _ title: String, _ symbol: String, fill: NSColor? = nil) -> SampleItem {
        SampleItem("glass.\(id)", NotchReadout(symbol: symbol, image: nil, name: title, tint: .accent, kind: .action, detail: nil, fill: fill))
    }
    private static let song = NotchReadout.Kind.media(title: "Moon Harbor", artist: "The Paper Lanterns", artwork: artwork, progress: 0.42, isPlaying: true)
    private static let weather = ItemType.weather(interval: 600, units: "", api_key: "", icon_type: "", city: "")

    private static func slider(_ volume: Bool, _ id: String, at value: Float) -> NSTouchBarItem {
        if volume {
            let item = VolumeViewController(identifier: .init("pieces.glass.\(id)"), glass: true)
            item.sliderItem.floatValue = value
            return item
        }
        let item = BrightnessViewController(identifier: .init("pieces.glass.\(id)"), refreshInterval: 600, glass: true)
        item.sliderItem.isEnabled = true
        item.sliderItem.floatValue = value
        return item
    }

    private static func glassScene(_ name: String) -> GlassScene {
        let airDrop = { NotchAirDropBarItem(identifier: .init("pieces.glass.\(name).airdrop")) }
        let shelf = { NotchFileShelfBarItem(identifier: .init("pieces.glass.\(name).shelf")) }
        let pin = sample("\(name).pin", .notchPin, .toggle(isOn: false), detail: "Keep the notch open")
        let mirror = sample("\(name).mirror", .notchMirror, .action)
        let music = sample("\(name).music", .music(interval: 5, disableMarquee: false), song, detail: "Moon Harbor · The Paper Lanterns")
        let focus = sample("\(name).focus", .dnd, .toggle(isOn: true))
        let dark = sample("\(name).dark", .darkMode, .toggle(isOn: true))
        let sky = sample("\(name).weather", weather, .value("19°"), detail: "Partly cloudy")
        sky.sample.note = "Partly Cloudy"
        let battery = sample("\(name).battery", .battery, .gauge(value: "82", progress: 0.82))
        battery.sample.note = "4:36 left"
        let awake = sample("\(name).awake", .notchKeepAwake, .toggle(isOn: false))
        let timer = sample("\(name).timer", .pomodoro(workTime: 1500, restTime: 300), .gauge(value: "17:42", progress: 0.71), detail: "Time to focus")
        let monitor = sample("\(name).monitor", .systemMonitor(metrics: []), .gauges([.init(symbol: "cpu.fill", name: "CPU", value: "23", progress: 0.23),
                                                                                      .init(symbol: "memorychip.fill", name: "Memory", value: "64", progress: 0.64),
                                                                                      .init(symbol: "display", name: "GPU", value: "12", progress: 0.12)]))
        let clock = sample("\(name).clock", .timeButton(formatTemplate: "HH:mm", timeZone: nil, locale: nil), .value("10:24"), name: "Fri 25 Dec")
        let output = sample("\(name).output", .audioOutput, .value("AirPods Pro"))
        let meeting = sample("\(name).meeting", .notchMeetingMode, .value("in 12 min"), name: "Design review")
        let network = sample("\(name).network", .network(flip: false, units: "dynamic"), .rows([("arrow.down", "12.4 MB/s"), ("arrow.up", "840 KB/s")]))
        let mic = sample("\(name).mic", .micMute, .toggle(isOn: false))
        switch name {
        case "busy":
            return GlassScene(left: [pin, mirror, mic, button("\(name).color", "Color", "eyedropper")],
                              middle: [music, focus, dark, awake, sky, timer, battery, monitor, output, meeting, network, clock, slider(true, "\(name).volume", at: 45),
                                       button("\(name).words", "Study", ""), button("\(name).convert", "Convert", "arrow.left.arrow.right")],
                              right: [shelf(), airDrop(), sample("\(name).clips", .notchClipboard, .value("24"))])
        case "overflow":
            let many = (0..<20).map { sample("\(name).\($0)", .notchKeepAwake, .toggle(isOn: $0 % 7 == 3)) }
            return GlassScene(left: [pin], middle: many, right: [battery])
        case "studio":
            return GlassScene(left: [pin, mirror], middle: [music, focus, dark, sky, timer])
        case "sliders":
            let group = sample("\(name).group", .group(items: []), .action, name: "More")
            let dock = AppScrubberTouchBarItem(identifier: .init("pieces.glass.\(name).dock"), autoResize: true,
                                               explicitApps: ["com.apple.finder", "com.apple.mail", "com.apple.Notes", "com.apple.iCal", "com.apple.Music", "com.apple.Photos", "com.apple.Maps"])
            return GlassScene(left: [group], middle: [slider(true, "\(name).volume", at: 62), slider(false, "\(name).brightness", at: 80), dock], right: [clock])
        default:
            // No more than fits with every module at its first width.
            return GlassScene(left: [pin, mirror], middle: [music, focus, dark, slider(true, "\(name).volume", at: 55)], right: [shelf(), airDrop(), battery])
        }
    }

    static func renderGlass(to path: String) {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // As a menu bar app: windows are composited, and it never comes forward.
        NSApplication.shared.setActivationPolicy(.accessory)
        StudioSimulator.renderShift = 9000
        HiddenTestWindows.picturesOffScreen = true
        defer {
            StudioSimulator.renderShift = 0
            HiddenTestWindows.picturesOffScreen = false
        }
        withPanel { panel in
            panel.collectionBehavior = [.ignoresCycle]
            panel.hasShadow = false
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.pointerLocation = { NSPoint(x: -99999, y: -99999) }
            AppSettings.notchLook = NotchLook.glass.rawValue
            let savedAmount = AppSettings.glassAmount
            AppSettings.glassAmount = nil
            NotchGlass.applyAmount()
            NotchShelfStore.shared.setItems(sampleFiles(), from: panel)
            defer {
                NotchShelfStore.shared.setItems([], from: panel)
                AppSettings.glassAmount = savedAmount
                NotchGlass.applyAmount()
            }
            print("macOS Liquid Glass amount: \(NotchGlass.systemAmount); accent \(NotchGlass.accentHex)")

            let stand = CALayer()
            var retained: [GlassScene] = []
            func open(_ name: String, over kind: NotchGlassStage.Backdrop, edit: Bool = false) {
                panel.collapseNotch(animated: false)
                panel.setStudioKeepOpen(edit)
                let scene = glassScene(name)
                retained.append(scene)
                panel.setWingItems(left: scene.left, right: scene.right)
                let views = scene.middle.compactMap(\.view)
                let frames = views.indices.map { CGRect(x: CGFloat($0) * 90, y: 0, width: 84, height: 30) }
                panel.show(StudioPositionedView(views: views, frames: frames, frameProvider: { _ in frames }), keepStrip: false)
                panel.expandNotch(animated: false)
                panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 20)
                NotchGlassStage.hide(panel)
                // Every order to the front hides a self-test's window again.
                panel.alphaValue = 1
                behind(kind)
                settleGlass()
            }
            func behind(_ kind: NotchGlassStage.Backdrop) {
                let surface = panel.contentView!
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                stand.frame = surface.bounds
                stand.contents = NotchGlassStage.backdrop(kind, surface.bounds.size, menuHeight: panel.pieces.metrics.menuHeight)
                if stand.superlayer == nil { surface.layer?.insertSublayer(stand, at: 0) }
                CATransaction.commit()
            }
            func settleGlass() {
                panel.pieces.layoutPieces()
                panel.contentView!.layoutSubtreeIfNeeded()
                panel.contentView!.displayIfNeeded()
                NotchGlassStage.wait(0.3)
                panel.pieces.layoutPieces()
                NotchGlassStage.hide(panel)
                panel.alphaValue = 1
            }
            /// Only the part of the panel the notch is in, unless a taller part is asked for.
            func shot(_ name: String, height: CGFloat? = nil) {
                let image = NotchGlassStage.capture(panel)
                let tall = height ?? panel.pieces.metrics.menuHeight + NotchPieceLayout.height + 98
                NotchGlassStage.save(image.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: min(CGFloat(image.height), tall * 2)))!, folder, name)
            }
            func parts(_ name: String) {
                let image = NotchGlassStage.capture(panel, after: 0.2)
                let pieces = panel.pieces
                for (part, piece) in [("left", pieces.left), ("middle", pieces.middle), ("right", pieces.right)] {
                    let frame = piece.frame.insetBy(dx: -14, dy: -14)
                    let crop = CGRect(x: frame.minX * 2, y: (pieces.bounds.height - frame.maxY) * 2, width: frame.width * 2, height: frame.height * 2)
                    if let image = image.cropping(to: crop) { NotchGlassStage.save(image, folder, "\(name)-\(part)") }
                }
            }

            for kind in [NotchGlassStage.Backdrop.dark, .color, .light, .warm] {
                open("everyday", over: kind)
                shot("everyday-\(kind.rawValue)")
                parts("everyday-\(kind.rawValue)")
            }
            print("Panel \(panel.frame.size); pieces \([panel.pieces.left, panel.pieces.middle, panel.pieces.right].map { $0.frame.width })")

            for amount in [0.0, 0.5, 1.0] {
                open("everyday", over: .light)
                AppSettings.glassAmount = amount
                NotchGlass.applyAmount()
                NotchGlassStage.wait(0.6)
                shot("tint-\(Int(amount * 100))")
                open("everyday", over: .color)
                shot("tint-\(Int(amount * 100))-color")
                open("everyday", over: .dark)
                shot("tint-\(Int(amount * 100))-dark")
                AppSettings.glassAmount = nil
                NotchGlass.applyAmount()
            }

            open("busy", over: .color)
            shot("busy")
            // More than there is room for: at rest, then scrolled to the end.
            open("overflow", over: .color)
            shot("overflow")
            _ = panel.pieces.middle.nudge(by: 4000)
            panel.pieces.layoutPieces()
            shot("overflow-scrolled")

            open("studio", over: .color, edit: true)
            if let music = retained.last?.middle.first as? SampleItem { music.isNotchSelected = true }
            panel.pieces.gap = .init(zone: 1, index: 2, size: NotchTile.Size(ideal: NotchGlass.span(2), minimum: NotchGlass.span(2)))
            panel.pieces.outlinesGap = true
            settleGlass()
            shot("studio")
            // The same spot with a widget in hand over it.
            panel.pieces.gap = .init(zone: 1, index: 2, size: NotchTile.Size(ideal: NotchGlass.span(2), minimum: NotchGlass.span(2)))
            panel.pieces.outlinesGap = true
            settleGlass()
            if let spot = panel.pieces.gapFrame {
                let over = panel.convertPoint(toScreen: panel.pieces.convert(NSPoint(x: spot.midX + 44, y: spot.midY - 22), to: nil))
                let ghost = NotchGhost(image: nil, size: spot.size, module: NotchGlass.module(for: readout(.battery, .gauge(value: "82", progress: 0.82))),
                                       from: nil, pointer: over, over: panel)
                NotchGlassStage.hide(ghost.window)
                ghost.window.alphaValue = 1
                let image = NotchGlassStage.capture(together: [ghost.window, panel])
                let tall = panel.pieces.metrics.menuHeight + NotchPieceLayout.height + 98
                // The ghost's window may reach past the panel on any side.
                let inside = CGRect(x: (panel.frame.minX - min(panel.frame.minX, ghost.window.frame.minX)) * 2,
                                    y: (max(panel.frame.maxY, ghost.window.frame.maxY) - panel.frame.maxY) * 2,
                                    width: panel.frame.width * 2, height: tall * 2)
                NotchGlassStage.save(image.cropping(to: inside)!, folder, "carry")
                ghost.window.orderOut(nil)
            }
            panel.pieces.gap = nil
            panel.pieces.outlinesGap = false

            open("sliders", over: .color)
            NotchGlassStage.wait(0.4)
            settleGlass()
            // A locked Mac reports no display brightness.
            for case let item as BrightnessViewController in retained.last?.middle ?? [] {
                item.sliderItem.isEnabled = true
                item.sliderItem.floatValue = 80
            }
            shot("sliders-dock")
            open("sliders", over: .dark)
            NotchGlassStage.wait(0.4)
            settleGlass()
            // A locked Mac reports no display brightness.
            for case let item as BrightnessViewController in retained.last?.middle ?? [] {
                item.sliderItem.isEnabled = true
                item.sliderItem.floatValue = 80
            }
            shot("sliders-dock-dark")

            open("everyday", over: .color)
            if let pin = retained.last?.left.first?.view {
                let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                   context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
                pin.mouseEntered(with: enter)
                NotchGlassStage.wait(0.7)
                // Unseen, its fade is slow to finish.
                NotchGlassStage.wait(1)
                shot("hover")
                pin.mouseExited(with: enter)
            }

            // Real frames of the real animations, held still one moment at a time.
            for (index, time) in [0.03, 0.07, 0.11, 0.16, 0.21, 0.4].enumerated() {
                open("everyday", over: .color)
                panel.collapseNotch(animated: false)
                NotchGlassStage.wait(0.3)
                let start = CACurrentMediaTime()
                panel.expandNotch(animated: true)
                panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 20)
                NotchGlassStage.hide(panel)
                panel.alphaValue = 1
                behind(.color)
                panel.pieces.holdOpening(at: time, since: start)
                shot("opening-\(index + 1)")
                panel.pieces.holdOpening(at: nil, since: start)
            }

            // The stand-in's material blurs what is behind its window, but the window server gives a
            // flat gray for that in a space nobody sees. So the pictures use the same material
            // blurring within the window, over the scenery in that window.
            NotchGlass.forcesFallback = true
            func standingIn(_ name: String, over kind: NotchGlassStage.Backdrop, tall: CGFloat? = nil, after: () -> Void = {}) {
                open("everyday", over: kind)
                NotchGlass.remove(from: panel.pieces)
                settleGlass()
                after()
                shot(name, height: tall)
            }
            standingIn("fallback", over: .color)
            standingIn("fallback-light", over: .light)
            var pointed: (NSView, NSEvent)?
            standingIn("fallback-label", over: .color) {
                guard let pin = retained.last?.left.first?.view else { return }
                let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                   context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
                pin.mouseEntered(with: enter)
                pointed = (pin, enter)
                NotchGlassStage.wait(1.7)
            }
            if let (pin, event) = pointed { pin.mouseExited(with: event) }
            standingIn("fallback-tray", over: .color, tall: panel.pieces.metrics.menuHeight + NotchPieceLayout.trayHeight + 86) {
                panel.openShelfTray()
                NotchGlassStage.wait(0.8)
                settleGlass()
            }
            NotchGlass.forcesFallback = false

            open("everyday", over: .color)
            panel.openShelfTray()
            NotchGlassStage.wait(0.8)
            settleGlass()
            behind(.color)
            shot("tray", height: panel.pieces.metrics.menuHeight + NotchPieceLayout.trayHeight + 86)

            panel.collapseNotch(animated: false)
            stand.removeFromSuperlayer()
            withExtendedLifetime(retained) {}
        }
        renderStates(to: folder)
        renderPopovers(to: folder)
        renderComparison(to: folder)
        print("Glass pictures are in \(folder.path)")
    }

    /// The shelf with piles on real glass, in a window that is never on a screen.
    static func renderGlassShelf(to folder: URL) {
        NSApplication.shared.setActivationPolicy(.accessory)
        StudioSimulator.renderShift = 9000
        HiddenTestWindows.picturesOffScreen = true
        defer {
            StudioSimulator.renderShift = 0
            HiddenTestWindows.picturesOffScreen = false
        }
        withPanel { panel in
            panel.collectionBehavior = [.ignoresCycle]
            panel.hasShadow = false
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.pointerLocation = { NSPoint(x: -99999, y: -99999) }
            AppSettings.notchLook = NotchLook.glass.rawValue
            let scene = glassScene("everyday")
            defer { withExtendedLifetime(scene) {} }
            panel.setWingItems(left: scene.left, right: scene.right)
            let views = scene.middle.compactMap(\.view)
            let frames = views.indices.map { CGRect(x: CGFloat($0) * 90, y: 0, width: 84, height: 30) }
            panel.show(StudioPositionedView(views: views, frames: frames, frameProvider: { _ in frames }), keepStrip: false)
            panel.expandNotch(animated: false)
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 20)
            NotchGlassStage.hide(panel)
            panel.alphaValue = 1
            let surface = panel.contentView!
            let stand = CALayer()
            stand.frame = surface.bounds
            stand.contents = NotchGlassStage.backdrop(.color, surface.bounds.size, menuHeight: panel.pieces.metrics.menuHeight)
            surface.layer?.insertSublayer(stand, at: 0)
            defer { stand.removeFromSuperlayer() }
            renderShelfPiles(panel, pop: { controller, name in
                NotchGlassStage.save(picture(of: controller, over: .color), folder, "shelf-glass-\(name)")
            }) { name in
                NotchGlassStage.hide(panel)
                panel.alphaValue = 1
                let image = NotchGlassStage.capture(panel)
                let tall = panel.pieces.metrics.menuHeight + NotchPieceLayout.trayHeight + 86
                NotchGlassStage.save(image.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: min(CGFloat(image.height), tall * 2)))!,
                                     folder, "shelf-glass-\(name)")
            }
        }
    }

    /// Real pop-ups, but only while the screen is locked and with their windows off every display.
    private static var screenIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    private static func appIcon(_ paths: [String]) -> NSImage {
        let path = paths.first { FileManager.default.fileExists(atPath: $0) } ?? paths[0]
        return NSWorkspace.shared.icon(forFile: path)
    }

    private static func renderPopovers(to folder: URL) {
        let look = AppSettings.notchLook
        AppSettings.notchLook = NotchLook.glass.rawValue
        NotchNowPlayingPopoverViewController.checksKeepOffline = true
        defer { AppSettings.notchLook = look }
        let icons = [["/System/Applications/Music.app"], ["/System/Cryptexes/App/System/Applications/Safari.app", "/Applications/Safari.app"],
                     ["/System/Applications/FaceTime.app"]].map(appIcon)
        let apps = ["Music", "Safari", "FaceTime"].enumerated().map { index, name in
            AudioAppEntry(pid: pid_t(100 + index), name: name, bundleID: "example.app\(index)", icon: icons[index],
                          supportsVolumeSlider: true, volume: [0.8, 0.45, 0.6][index], isMuted: index == 2, audioProcessObjectIDs: [])
        }
        let now = Date()
        var popovers: [(String, () -> NSViewController)] = [
            ("mixer", { NotchAppVolumePopoverViewController(master: (0.7, false), apps: apps, initialNote: nil) }),
            ("busy-apps", {
                let readings = ["Safari", "Music", "FaceTime"].enumerated().map { index, name in
                    RunawayAppReading(pid: pid_t(900 + index), name: name, bundleID: "example.cpu\(index)", icon: icons[[1, 0, 2][index]],
                                      cpuPercent: [184.0, 62, 41][index], energyImpact: index < 1 ? .high : .medium,
                                      isSustainedSpike: index == 0, runningApp: nil, launchDate: nil)
                }
                return RunawayAppsPopoverViewController(readings: readings, sampledAt: now,
                    health: .init(thermalLabel: "Very Hot", thermalColor: .systemRed, memoryLabel: "Elevated", memoryColor: .systemYellow),
                    onQuit: { _ in false }, onForceQuit: { _ in false }, onRefreshRequested: {}, onAllowlistChanged: {})
            }),
        ]
        let samples = NotchPopoverChecks.samples()
        for (name, sample) in [("battery", "battery-typical"), ("meeting", "meeting-typical"), ("clipboard", "clipboard-typical"),
                               ("scratchpad", "scratchpad-checklist"), ("keep-awake", "keep-awake-active"), ("weather", "weather-empty"),
                               ("forecast", "weather-forecast"), ("forecast-loading", "weather-loading"), ("forecast-failure", "weather-failure"),
                               ("forecast-long", "weather-forecast-long"),
                               ("sound-output", "audio-typical"), ("now-playing", "now-playing-typical"), ("shelf-preview", "shelf-text"),
                               ("color-picker", "color-typical"), ("convert", "convert-result"), ("recents", "recent-typical"),
                               ("mirror", "mirror-denied")] {
            popovers.append((name, samples.first { $0.name == sample }!.make))
        }
        print(screenIsLocked ? "Screen is locked: real pop-ups" : "Screen is not locked: stand-ins for the pop-ups")
        var all: [(String, CGImage)] = []
        for (name, make) in popovers {
            let light = ["mixer", "battery", "meeting", "forecast"].contains(name)
            for (suffix, kind) in [("", NotchGlassStage.Backdrop.color)] + (light ? [("-light", .light)] : []) {
                let image = picture(of: make(), over: kind)
                NotchGlassStage.save(image, folder, "popover-" + name + suffix)
                if suffix.isEmpty { all.append((name, image)) }
            }
            // With "Show More" opened.
            if ["keep-awake", "meeting", "mixer", "battery", "color-picker"].contains(name) {
                let controller = make()
                let rows = NotchPopoverChecks.descendants(controller.view).compactMap { $0 as? NotchShowMore }.filter { !$0.isExpanded }
                rows.forEach { $0.button.performClick(nil) }
                NotchGlassStage.save(picture(of: controller, over: .color), folder, "popover-" + name + "-more")
                // What was chosen is remembered, and the next picture is of it closed.
                rows.forEach { $0.button.performClick(nil) }
            }
            // One row as it is under the pointer.
            if ["recents", "busy-apps"].contains(name) {
                let controller = make()
                let rows = NotchPopoverChecks.descendants(controller.view).compactMap { $0 as? NotchQuietRow }
                rows.dropFirst().first?.isPointedAt = true
                NotchGlassStage.save(picture(of: controller, over: .color), folder, "popover-" + name + "-hover")
            }
        }
        sheet(all, to: folder)
    }

    static func picture(of controller: NSViewController, over kind: NotchGlassStage.Backdrop) -> CGImage {
        _ = controller.view
        for case let label as NSTextField in NotchPopoverChecks.descendants(controller.view) where label.toolTip?.hasPrefix("Active output device:") == true {
            label.stringValue = "MacBook Pro Speakers"
        }
        let preferred = controller.preferredContentSize
        let size = preferred.width > 1 && preferred.height > 1 ? preferred : controller.view.frame.size
        let canvas = NSSize(width: size.width + 80, height: size.height + 90)
        let window = NotchGlassStage.window(canvas, backdrop: NotchGlassStage.backdrop(kind, canvas, menuHeight: 24))
        defer { window.orderOut(nil) }
        guard screenIsLocked else {
            if #available(macOS 26.0, *) {
                // The frame a pop-up is drawn in, by itself: the system's glass comes with it.
                let frame = (NSClassFromString("NSPopoverFrame") as! NSView.Type).init(frame: NSRect(x: 40, y: 34, width: size.width, height: size.height))
                frame.appearance = NSAppearance(named: .darkAqua)
                controller.view.frame = NSRect(origin: .zero, size: size)
                frame.addSubview(controller.view)
                window.contentView?.addSubview(frame)
                NotchGlassStage.wait(0.3)
                precondition(frame.subviews.contains { $0 is NSGlassEffectView && $0.isHidden }, "The pop-up's own glass must give way")
                precondition(controller.view.subviews.allSatisfy { !($0 is NotchGlassView) || $0.frame == controller.view.bounds }, "A pop-up's glass must cover all of it")
            }
            return NotchGlassStage.capture(window, after: 1)
        }
        let popover = NSPopover()
        popover.animates = false
        popover.behavior = .applicationDefined
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = controller
        popover.contentSize = size
        NotchPopoverStyle.dress(popover)
        let anchor = NSRect(x: canvas.width / 2 - 1, y: canvas.height - 26, width: 2, height: 2)
        popover.show(relativeTo: anchor, of: window.contentView!, preferredEdge: .minY)
        guard let shown = controller.view.window else { fatalError("The pop-up did not open") }
        defer { popover.close() }
        // Off every display at once, under the menu bar of its picture, then into the hidden space.
        shown.setFrameOrigin(NSPoint(x: window.frame.midX - shown.frame.width / 2, y: window.frame.maxY - 26 - shown.frame.height))
        NotchGlassStage.hide(shown)
        NotchGlassStage.wait(0.8)
        NotchGlassStage.hide(shown)
        // A self-test's windows are ordered to the front unseen.
        shown.alphaValue = 1
        let both = NotchGlassStage.capture(together: [shown, window])
        // The pop-up's window has room for its shadow, which may reach past the scenery.
        let inside = CGRect(x: (window.frame.minX - min(window.frame.minX, shown.frame.minX)) * 2,
                            y: (max(window.frame.maxY, shown.frame.maxY) - window.frame.maxY) * 2,
                            width: canvas.width * 2, height: canvas.height * 2)
        return both.cropping(to: inside)!
    }

    /// Every pop-up on one page.
    private static func sheet(_ pictures: [(String, CGImage)], to folder: URL) {
        let columns = 4, gap: CGFloat = 14, caption: CGFloat = 20
        let column = pictures.map { CGFloat($0.1.width) / 2 }.max()! + gap
        var heights = [CGFloat](repeating: gap, count: columns)
        var places: [(String, CGImage, CGPoint)] = []
        for (name, image) in pictures {
            let slot = heights.indices.min { heights[$0] < heights[$1] }!
            places.append((name, image, CGPoint(x: gap + CGFloat(slot) * column, y: heights[slot])))
            heights[slot] += caption + CGFloat(image.height) / 2 + gap
        }
        let size = NSSize(width: gap + CGFloat(columns) * column, height: heights.max()!)
        NotchGlassStage.save(NotchGlassStage.draw(size) {
            NSColor(white: 0.16, alpha: 1).setFill()
            NSRect(origin: .zero, size: size).fill()
            for (name, image, origin) in places {
                (name as NSString).draw(at: NSPoint(x: origin.x, y: size.height - origin.y - caption + 4),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white])
                NSGraphicsContext.current?.cgContext.draw(image, in: CGRect(x: origin.x, y: size.height - origin.y - caption - CGFloat(image.height) / 2,
                                                                          width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2))
            }
        }, folder, "popovers-all")
    }

    /// Each state as a circle and as a capsule, where it comes in both.
    private static func renderStates(to folder: URL) {
        typealias Cell = (name: String, module: NotchGlassModule, widths: [CGFloat])
        let circle = NotchGlass.unit, capsule = NotchGlass.span(2)
        func module(_ type: ItemType, _ kind: NotchReadout.Kind, _ change: (inout NotchReadout) -> Void = { _ in }) -> NotchGlassModule {
            var readout = self.readout(type, kind, name: nil, detail: nil)
            change(&readout)
            return NotchGlass.module(for: readout)
        }
        func colored(_ title: String, _ symbol: String, _ color: NSColor) -> NotchGlassModule {
            NotchGlass.module(for: NotchReadout(symbol: symbol, image: nil, name: title, tint: .accent, kind: .action, detail: nil, fill: color))
        }
        func battery(_ level: Int, _ note: String, _ change: (inout NotchReadout) -> Void = { _ in }) -> NotchGlassModule {
            module(.battery, .gauge(value: "\(level)", progress: Double(level) / 100)) { $0.note = note; change(&$0) }
        }
        var hovered = module(.dnd, .toggle(isOn: false))
        hovered.hovered = true
        let gauges = [NotchReadout.Gauge(symbol: "cpu.fill", name: "CPU", value: "23", progress: 0.23),
                      .init(symbol: "memorychip.fill", name: "Memory", value: "64", progress: 0.64),
                      .init(symbol: "thermometer.medium", name: "Board", value: "54", progress: 0.54)]
        let cells: [Cell] = [
            ("Off", module(.dnd, .toggle(isOn: false)), [circle, capsule]),
            ("On", module(.dnd, .toggle(isOn: true)), [circle, capsule]),
            ("On, any lone circle", module(.notchKeepAwake, .toggle(isOn: true)), [circle]),
            ("Pointer over it", hovered, [circle, capsule]),
            ("Muted", module(.micMute, .value("Muted")), [circle, capsule]),
            ("Battery", battery(82, "4:36 left"), [circle, capsule]),
            ("Battery, low", battery(8, "0:14 left") { $0.tint = .red }, [circle, capsule]),
            ("Battery, charging", battery(56, "Full in 1:10") { $0.symbol = "battery.100percent.bolt" }, [circle, capsule]),
            ("Timer running", module(.pomodoro(workTime: 1500, restTime: 300), .gauge(value: "17:42", progress: 0.71)), [circle, capsule]),
            ("Busy app", module(.notchRunawayAlert, .value("Safari")), [circle, capsule]),
            ("Your color", colored("Build", "hammer.fill", .systemOrange), [circle]),
            ("Your color, words", colored("Study", "", .systemTeal), [circle, capsule]),
            ("Gauges", NotchGlass.module(for: self.readout(.systemMonitor(metrics: []), .gauges([gauges[0]]), name: nil, detail: nil)), [circle]),
            ("Two gauges", NotchGlass.module(for: self.readout(.systemMonitor(metrics: []), .gauges(Array(gauges.prefix(2))), name: nil, detail: nil)), [capsule]),
            ("Three gauges", NotchGlass.module(for: self.readout(.systemMonitor(metrics: []), .gauges(gauges), name: nil, detail: nil)), [NotchGlass.span(3)]),
        ]
        let columns = 3, column: CGFloat = 250, row: CGFloat = 104
        let size = NSSize(width: CGFloat(columns) * column + 20, height: CGFloat((cells.count + columns - 1) / columns) * row + 20)
        let window = NotchGlassStage.window(size, backdrop: NotchGlassStage.backdrop(.color, size, menuHeight: 0))
        defer { window.orderOut(nil) }
        if let blur = NotchGlassBlur() {
            window.contentView?.addSubview(blur)
            blur.cover(NSRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40), below: size.height + 80)
        }
        for (index, cell) in cells.enumerated() {
            let x = 20 + CGFloat(index % columns) * column, top = size.height - 14 - CGFloat(index / columns) * row
            let label = NSTextField(labelWithString: cell.name)
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = .white
            label.wantsLayer = true
            label.shadow = { let shadow = NSShadow(); shadow.shadowColor = .black; shadow.shadowBlurRadius = 3; return shadow }()
            label.frame = NSRect(x: x, y: top - 18, width: column - 20, height: 18)
            window.contentView?.addSubview(label)
            var left = x
            for width in cell.widths {
                let view = NotchGlassView(cell.module)
                view.frame = NSRect(x: left, y: top - 24 - NotchGlass.unit, width: width, height: NotchGlass.unit)
                window.contentView?.addSubview(view)
                left += width + NotchGlass.gap
            }
        }
        NotchGlassStage.save(NotchGlassStage.capture(window, after: 1), folder, "states")
    }

    /// Our modules where Control Center has its own, over a sharp page like the one behind it,
    /// blurred as the notch blurs, and each beside the real one.
    private static func renderComparison(to folder: URL) {
        let environment = ProcessInfo.processInfo.environment
        for (key, name, overColor) in [("GLASS_REFERENCE", "compare-cc", false), ("GLASS_REFERENCE_2", "compare-cc-2", true)] {
            guard let reference = environment[key].flatMap(NSImage.init(contentsOfFile:))?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                print("No reference picture given; skipped \(name)")
                continue
            }
            compare(reference, overColor: overColor, to: folder, name)
        }
    }

    /// The screenshot's own backdrop behind our modules: for each module of Control Center's, the
    /// row of bare pixels just above it and the one just below, as they are, faded into one another
    /// over its height. Positions are in the screenshot's pixels, from the top.
    private static func paint(_ reference: CGImage, box: CGRect, rows: (above: Int, below: Int), into target: CGRect, of height: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        func strip(_ row: Int) -> CGImage { reference.cropping(to: CGRect(x: box.minX, y: CGFloat(row), width: box.width, height: 1))! }
        // A little past the module, for what its glass bends in from around it.
        let rect = CGRect(x: target.minX - 6, y: height - target.maxY - 6, width: target.width + 12, height: target.height + 12)
        context.saveGState()
        context.interpolationQuality = .high
        context.draw(strip(rows.above), in: rect)
        let steps = 32
        for step in 0..<steps {
            context.saveGState()
            context.clip(to: CGRect(x: rect.minX, y: rect.maxY - rect.height * CGFloat(step + 1) / CGFloat(steps), width: rect.width, height: rect.height / CGFloat(steps)))
            context.setAlpha(CGFloat(step) / CGFloat(steps - 1))
            context.draw(strip(rows.below), in: rect)
            context.restoreGState()
        }
        context.restoreGState()
    }

    private static func compare(_ reference: CGImage, overColor: Bool, to folder: URL, _ name: String) {
        let screenshot = NSSize(width: CGFloat(reference.width) / 2, height: CGFloat(reference.height) / 2)
        // Ours has no one-row song to stand where theirs is square, so it goes under the rest.
        let size = NSSize(width: screenshot.width + 6, height: screenshot.height + (overColor ? 76 : 0))
        // Positions in points from the top left, as Control Center has them in the screenshot.
        func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: x - 5, y: y + 2, width: width, height: height) }
        let wifiAt = place(0, 0, 140, 64), circleAt = place(228, 152, 64, 64), discAt = place(0, 228, 64, 64), focusAt = place(152, 228, 140, 64)
        let displayAt = place(0, 304, 292, 64), soundAt = place(0, 380, 292, 64)
        let songTheirs = place(152, 0, 140, 140), songAt = overColor ? place(5, 456, 292, 64) : place(5, 304, 292, 64)
        // What is behind each of theirs, and behind ours in its place.
        // The song's is the bare beige beside it, as its rows run into a white strip, and Do Not
        // Disturb's the brown under it, as a black shape lies above.
        let beige = CGRect(x: 573, y: 0, width: 2, height: 1)
        let bench: [(theirs: CGRect, ours: CGRect, bare: CGRect?, rows: (above: Int, below: Int))] = [
            (wifiAt, wifiAt, nil, (2, 145)), (songTheirs, songAt, beige, (150, 150)), (circleAt, circleAt, nil, (297, 448)),
            (discAt, discAt, nil, (448, 598)), (focusAt, focusAt, nil, (598, 598)), (displayAt, displayAt, nil, (598, 752)),
            (soundAt, soundAt, nil, (752, 895)),
        ]
        func pixels(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX * 2, y: rect.minY * 2, width: rect.width * 2, height: rect.height * 2) }
        let behind = NotchGlassStage.draw(size) {
            let all = NSRect(origin: .zero, size: size)
            if overColor {
                NotchGlassStage.rgb(30, 35, 47, 1).setFill()
                all.fill()
                let whole = CGRect(x: 0, y: 0, width: reference.width, height: reference.height)
                for part in bench { paint(reference, box: part.bare ?? pixels(part.theirs).intersection(whole), rows: part.rows, into: part.ours, of: size.height) }
            } else {
                NSColor.black.setFill()
                all.fill()
                NotchGlassStage.words(in: NSRect(x: 2, y: 0, width: size.width - 2, height: size.height - 62), NSColor(white: 0.92, alpha: 1), weight: .semibold)
            }
        }
        let window = NotchGlassStage.window(size, backdrop: behind)
        defer { window.orderOut(nil) }
        if let blur = NotchGlassBlur() {
            window.contentView?.addSubview(blur)
            blur.cover(NSRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40), below: size.height + 80)
        }
        let wifi = NotchReadout(symbol: "wifi", image: nil, name: "Beach House", tint: .accent, kind: .value("Wi-Fi"), detail: nil)
        var onWifi = NotchGlass.module(for: wifi)
        onWifi.on = true
        var circle = NotchGlass.module(for: NotchReadout(symbol: "rectangle.on.rectangle", image: nil, name: "", tint: .accent, kind: .action, detail: nil))
        circle.on = false
        let onCircle = NotchGlass.module(for: readout(.darkMode, .toggle(isOn: true)))
        let focus = NotchGlass.module(for: readout(.dnd, .toggle(isOn: true)))
        let media = NotchGlass.module(for: readout(.music(interval: 5, disableMarquee: false),
                                                   .media(title: "Moon Man", artist: "Balu Brigada – I Should Have Known", artwork: artwork, progress: 0.2, isPlaying: false)))
        var sound = NotchGlassModule(.slider(title: "Sound", value: 0.5, low: "speaker.fill", high: "speaker.wave.3.fill"))
        var modules: [(NotchGlassModule, CGRect)] = [(onWifi, wifiAt), (media, songAt), (circle, circleAt), (onCircle, discAt), (focus, focusAt)]
        // Their Display stands where the song was; over color there is room for ours.
        if overColor { modules.append((NotchGlassModule(.slider(title: "Display", value: 0, low: "sun.min.fill", high: "sun.max.fill")), displayAt)) }
        modules.append((sound, soundAt))
        // Control Center has no one-row song, so ours is shown beside its square one.
        let theirs = [1: songTheirs]
        for (module, frame) in modules {
            let view = NotchGlassView(module)
            view.frame = NSRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height)
            window.contentView?.addSubview(view)
        }
        let ours = NotchGlassStage.capture(window, after: 1)
        if overColor { report(reference, ours, bench: bench.map { (pixels($0.theirs), pixels($0.ours)) }) }
        // Two columns, Control Center on the left, at the same size.
        let rows = modules.enumerated().map { index, module in
            (theirs: (theirs[index] ?? module.1).intersection(CGRect(origin: .zero, size: screenshot)), ours: module.1.intersection(CGRect(origin: .zero, size: size)))
        }
        let column = rows.map(\.theirs.width).max()!
        let canvas = NSSize(width: column + rows.map(\.ours.width).max()! + 42, height: rows.reduce(20) { $0 + max($1.theirs.height, $1.ours.height) + 14 } + 14)
        let sheet = NotchGlassStage.draw(canvas) {
            NSColor(white: 0.16, alpha: 1).setFill()
            NSRect(origin: .zero, size: canvas).fill()
            let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white]
            ("Control Center" as NSString).draw(at: NSPoint(x: 14, y: canvas.height - 20), withAttributes: label)
            ("Brim" as NSString).draw(at: NSPoint(x: column + 28, y: canvas.height - 20), withAttributes: label)
            var top = canvas.height - 26
            for row in rows {
                for (x, source, rect) in [(CGFloat(14), reference, row.theirs), (column + 28, ours, row.ours)] {
                    let crop = CGRect(x: rect.minX * 2, y: rect.minY * 2, width: rect.width * 2, height: rect.height * 2)
                    if let part = source.cropping(to: crop) {
                        NSGraphicsContext.current?.cgContext.draw(part, in: CGRect(x: x, y: top - rect.height, width: rect.width, height: rect.height))
                    }
                }
                top -= max(row.theirs.height, row.ours.height) + 14
            }
        }
        NotchGlassStage.save(sheet, folder, name)
    }

    /// The same spots of bare glass on theirs and ours, over the same pixels, in numbers.
    private static func report(_ theirs: CGImage, _ ours: CGImage, bench: [(theirs: CGRect, ours: CGRect)]) {
        func color(_ image: CGImage, _ point: CGPoint) -> String {
            var data = [UInt8](repeating: 0, count: 4 * 36)
            let context = CGContext(data: &data, width: 6, height: 6, bitsPerComponent: 8, bytesPerRow: 24,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cropping(to: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))!, in: CGRect(x: 0, y: 0, width: 6, height: 6))
            return (0..<3).map { channel in String((0..<36).reduce(0) { $0 + Int(data[$1 * 4 + channel]) } / 36) }.joined(separator: ",")
        }
        // Which module of the bench, and where on theirs.
        // Only where what is behind theirs is bare beside the module too, and so the same behind ours.
        for (part, spot) in [(4, CGPoint(x: 512, y: 520)), (5, CGPoint(x: 500, y: 640)), (5, CGPoint(x: 200, y: 640)),
                             (6, CGPoint(x: 500, y: 790)), (6, CGPoint(x: 250, y: 790))] {
            let from = bench[part].theirs, to = bench[part].ours
            let there = CGPoint(x: to.minX + (spot.x - from.minX) / from.width * to.width, y: to.minY + (spot.y - from.minY) / from.height * to.height)
            print("Same backdrop at \(Int(spot.x)),\(Int(spot.y)): Control Center \(color(theirs, spot)), Brim \(color(ours, there))")
        }
    }
}
#endif
