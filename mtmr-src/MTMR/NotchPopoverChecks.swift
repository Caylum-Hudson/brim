//
//  NotchPopoverChecks.swift
//  MTMR
//
//  Draws every notch pop-up offscreen, with made-up data, and checks that it stays on
//  screen, clips nothing and keeps every control. Runs with --render-native-audit.
//

#if STUDIO_SELF_TEST
import Cocoa

enum NotchPopoverChecks {
    struct Sample {
        let name: String
        let make: () -> NSViewController
    }

    private struct Rendered {
        let name: String
        let size: NSSize
        let image: NSBitmapImageRep
    }

    private static var hasRun = false

    /// The audit asks for each fixture once per palette; the checks only need one pass.
    static func runOnce() {
        guard !hasRun else { return }
        hasRun = true
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--render-native-audit"), arguments.count > index + 1 else { return }
        run(to: URL(fileURLWithPath: arguments[index + 1], isDirectory: true).appendingPathComponent("popovers"))
    }

    /// The smallest screens Brim supports, with the Dock showing.
    private static let screens: [(name: String, frame: NSRect, visible: NSRect)] = [
        ("1280×800", NSRect(x: 0, y: 0, width: 1280, height: 800), NSRect(x: 0, y: 80, width: 1280, height: 695)),
        ("1440×900", NSRect(x: 0, y: 0, width: 1440, height: 900), NSRect(x: 0, y: 80, width: 1440, height: 795)),
        ("1512×982", NSRect(x: 0, y: 0, width: 1512, height: 982), NSRect(x: 0, y: 80, width: 1512, height: 864)),
    ]

    static func run(to folder: URL) {
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NotchNowPlayingPopoverViewController.checksKeepOffline = true
        let defaults = UserDefaults.standard
        let touched = [NotchScratchpadBarItem.padDefaultsKey(for: 0), NotchScratchpadBarItem.activePadDefaultsKey,
                       "brim.checks.scratchpad"]
        let saved = touched.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(touched, saved) { defaults.set(value, forKey: key) }
            NotchPopoverStyle.checksScreen = nil
            NotchShowMore.checksForgetChoices()
        }

        var rendered: [Rendered] = []
        var problems: [String] = []
        func look(_ name: String, _ controller: NSViewController) {
            let (image, size) = draw(controller)
            try! image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("\(name).png"))
            rendered.append(Rendered(name: name, size: size, image: image))
            let found = layoutProblems(controller.view) + screenProblems(size)
            print("POPOVER \(name): \(Int(size.width))×\(Int(size.height))\(found.isEmpty ? "" : "  — " + found.joined(separator: "; "))")
            problems += found.map { "\(name): \($0)" }
        }

        // Every pop-up, on the smallest screen, as it opens and then with Show More open.
        for screen in screens {
            NotchPopoverStyle.checksScreen = (screen.frame, screen.visible)
            let smallest = screen.name == screens[0].name
            for sample in samples() {
                NotchShowMore.checksForgetChoices()
                let controller = sample.make()
                _ = controller.view
                if smallest { look(sample.name, controller) } else { problems += screenProblems(contentSize(controller), on: screen.name) }
                guard let more = showMore(in: controller.view), !more.isExpanded else { continue }
                more.button.performClick(nil)
                precondition(more.isExpanded, "\(sample.name): Show More did not open")
                if smallest { look("\(sample.name)-open", controller) } else { problems += screenProblems(contentSize(controller), on: screen.name) }
            }
        }

        // A very short screen with a very tall Dock: the lists give up height, nothing goes off screen.
        let cramped = (frame: NSRect(x: 0, y: 0, width: 1280, height: 720), visible: NSRect(x: 0, y: 170, width: 1280, height: 525))
        NotchPopoverStyle.checksScreen = cramped
        for sample in samples() where ["app-mixer", "audio", "cpu-guard", "recent", "clipboard", "color"].contains(where: sample.name.hasPrefix) {
            NotchShowMore.checksForgetChoices()
            let controller = sample.make()
            _ = controller.view
            showMore(in: controller.view)?.button.performClick(nil)
            let height = contentSize(controller).height
            if height > NotchPopoverStyle.maxPopoverHeight { problems.append("\(sample.name): \(Int(height)) pt on a cramped screen") }
            let (_, _) = draw(controller)
            problems += layoutProblems(controller.view).map { "\(sample.name) (cramped): \($0)" }
        }

        NotchPopoverStyle.checksScreen = (screens[0].frame, screens[0].visible)
        checkShowMore()
        checkNothingRemoved()
        checkQuietRows()
        checkWidths()
        checkLongNames()
        checkSameNamedApps()
        checkPopoverMotion()
        writeSheet(rendered, to: folder.appendingPathComponent("sheet.png"))
        precondition(problems.isEmpty, "Pop-up layout: " + problems.joined(separator: "\n"))
        print("PASS: \(rendered.count) pop-up states fit 1280×800, 1440×900 and 1512×982 from either end of the notch, clip nothing, and keep every control behind Show More.")
    }

    private static func showMore(in view: NSView) -> NotchShowMore? {
        descendants(view).compactMap { $0 as? NotchShowMore }.first { !$0.isHiddenOrHasHiddenAncestor }
    }

    /// Where the popover would hang: under the notch, pushed sideways to stay on screen.
    private static func screenProblems(_ size: NSSize, on only: String? = nil) -> [String] {
        var problems: [String] = []
        for screen in screens where only == nil || only == screen.name {
            let top = screen.frame.maxY - NotchPopoverStyle.notchDropHeight
            // The far ends of the notch's pop-down can be as wide as the screen.
            for anchor in [screen.frame.minX + 17, screen.frame.midX, screen.frame.maxX - 17] {
                let x = min(max(anchor - size.width / 2, screen.visible.minX), screen.visible.maxX - size.width)
                let frame = NSRect(x: x, y: top - size.height - 13, width: size.width, height: size.height + 13)
                if !screen.visible.contains(frame) || anchor < frame.minX || anchor > frame.maxX {
                    problems.append("\(Int(size.width))×\(Int(size.height)) leaves a \(screen.name) screen from x=\(Int(anchor))")
                }
            }
        }
        return problems
    }

    private static func checkShowMore() {
        func make(_ name: String) -> (NSViewController, NotchShowMore) {
            let controller = samples().first { $0.name == name }!.make()
            _ = controller.view
            return (controller, showMore(in: controller.view)!)
        }
        NotchShowMore.checksForgetChoices()
        for name in ["app-mixer-typical", "battery-typical", "meeting-typical", "keep-awake-off", "color-typical"] {
            let (controller, more) = make(name)
            precondition(!more.isExpanded && more.content.isHidden, "\(name) should open closed")
            precondition(more.button.acceptsFirstMouse(for: nil) && more.button.canBecomeKeyView && !more.button.isAccessibilityExpanded())
            let closed = contentSize(controller).height
            let returnKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                             context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            more.button.keyDown(with: returnKey)
            precondition(more.isExpanded && more.button.isAccessibilityExpanded() && contentSize(controller).height > closed,
                         "\(name): Return should open Show More and grow the pop-up")
            precondition(make(name).1.isExpanded, "\(name): the choice should last while Brim runs")
            let open = contentSize(controller).height
            more.button.performClick(nil)
            precondition(!more.isExpanded && contentSize(controller).height == closed,
                         "\(name): Show Less should put it back (\(closed), \(open), \(contentSize(controller).height))")
            precondition(!make(name).1.isExpanded)
        }
        // Anything hidden that is running or wrong is shown, or named on the row.
        for name in ["app-mixer-ducked", "battery-warning"] { precondition(make(name).1.isExpanded, "\(name) should open expanded") }
        for (name, word) in [("app-mixer-remembering", "Remembering levels"), ("meeting-full", "Auto-pause on · Hotkey on"),
                             ("keep-awake-active", "Stops at 20% · With an app")] {
            let more = make(name).1
            precondition(more.isExpanded || more.button.accessibilityLabel()?.contains(word) == true, "\(name) should name what is on")
        }
    }

    private static func checkNothingRemoved() {
        let expected: [String: [String]] = [
            "app-mixer-typical": ["Master", "Scene", "Lower All", "3 apps", "Remember levels", "Mute"],
            "battery-typical": ["Refresh", "Charge", "Power", "Health", "Cycles", "Temp", "On-demand IOKit read · 0% idle CPU"],
            "meeting-typical": ["Mute", "Turn On", "Join", "Auto-pause Music/Spotify on calls", "Mic-mute hotkey (⌥⇧M)"],
            "keep-awake-off": ["Indefinitely", "15 minutes", "30 minutes", "1 hour", "2 hours", "Stop when battery hits 20%",
                               "Keep awake while app is open:", "Off"],
            "color-typical": ["Pick Color", "Clear", "Copy", "HEX", "RGB", "HSL", "vs White #FFFFFF", "vs Black #000000"],
        ]
        for (name, words) in expected {
            NotchShowMore.checksForgetChoices()
            let controller = samples().first { $0.name == name }!.make()
            _ = controller.view
            showMore(in: controller.view)!.button.performClick(nil)
            let shown = descendants(controller.view).filter { !$0.isHiddenOrHasHiddenAncestor }.compactMap {
                ($0 as? NSPopUpButton)?.titleOfSelectedItem ?? ($0 as? NSButton)?.title ?? ($0 as? NSTextField)?.stringValue
            }
            for word in words { precondition(shown.contains(word), "\(name) lost “\(word)”") }
        }
    }

    /// A glass row rests with one control. The keyboard brings out the others, which VoiceOver
    /// finds all along, and the menu offers them too.
    private static func checkQuietRows() {
        let look = AppSettings.notchLook
        AppSettings.notchLook = NotchLook.glass.rawValue
        defer { AppSettings.notchLook = look }
        for name in ["recent-typical", "cpu-guard-full"] {
            let controller = samples().first { $0.name == name }!.make()
            let window = NSWindow(contentRect: controller.view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.contentView = controller.view
            defer { window.contentView = nil }
            guard let row = descendants(controller.view).compactMap({ $0 as? NotchQuietRow }).first else { preconditionFailure("\(name): no rows") }
            let buttons = descendants(row).compactMap { $0 as? NSButton }
            guard let extra = buttons.first(where: { $0.alphaValue == 0 || $0.superview?.alphaValue == 0 }) else { preconditionFailure("\(name): nothing rests") }
            precondition(!extra.isHiddenOrHasHiddenAncestor && extra.cell?.isAccessibilityElement() == true && !extra.title.isEmpty, "\(name): out of reach")
            precondition(window.makeFirstResponder(extra) && extra.alphaValue == 1, "\(name): the keyboard should bring \(extra.title) out")
            window.makeFirstResponder(nil)
            precondition(extra.alphaValue == 0, "\(name): \(extra.title) should rest again")
            if name == "recent-typical" {
                let event = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
                let items = row.menu(for: event)?.items.map(\.title) ?? []
                precondition(items.contains(extra.title) && items.contains("Pin File"), "\(name): the menu lacks what rests (\(items))")
            }
        }
    }

    /// Very long names (a song, a meeting, an app, a device) are cut at the tail on glass: no
    /// pop-up grows for them.
    private static func checkWidths() {
        let look = AppSettings.notchLook
        AppSettings.notchLook = NotchLook.glass.rawValue
        defer { AppSettings.notchLook = look }
        let long = String(repeating: "A Very Long Name That Really Does Not Fit ", count: 3)
        for sample in samples() {
            NotchShowMore.checksForgetChoices()
            let controller = sample.make()
            _ = controller.view
            let width = contentSize(controller).width
            showMore(in: controller.view)?.button.performClick(nil)
            // Names the made-up data cannot hold: a running app's, and the output device's.
            for case let popup as NSPopUpButton in descendants(controller.view) {
                popup.addItem(withTitle: long)
                popup.select(popup.lastItem)
            }
            for case let label as NSTextField in descendants(controller.view) where label.toolTip?.hasPrefix("Active output device:") == true {
                label.stringValue = long
            }
            // As a pop-up sizes itself: to its content, or to what Auto Layout insists on.
            let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentViewController = controller
            window.layoutIfNeeded()
            let laid = controller.view.frame.width
            window.contentViewController = nil
            precondition(laid == width, "\(sample.name): \(Int(laid)) pt wide, not \(Int(width))")
            if sample.name == "now-playing-full" || sample.name == "meeting-full" {
                let names = descendants(controller.view).compactMap { $0 as? NSTextField }.filter { $0.stringValue.hasPrefix("A Very Long Name") }
                precondition(names.count >= 2 && names.allSatisfy { $0.toolTip == $0.stringValue }, "\(sample.name): a cut name should be readable in full")
            }
        }
    }

    /// A 200-character song, artist, meeting or app name leaves those pop-ups the size a short
    /// one does, in every look, and the whole name is there to point at.
    private static func checkLongNames() {
        let look = AppSettings.notchLook
        defer { AppSettings.notchLook = look }
        let long = String(String(repeating: "Unreasonably Long Name ", count: 10).prefix(200))
        let now = Date()
        let popUps: [(String, (String) -> NSViewController)] = [
            ("Now Playing", { name in
                let vc = NotchNowPlayingPopoverViewController()
                _ = vc.view
                vc.checkShow(title: name, artist: name)
                return vc
            }),
            ("Meeting Mode", { name in
                let meetings = [4.0, 90].map { minutes in
                    UpcomingMeeting(title: name, startDate: now.addingTimeInterval(minutes * 60), endDate: now.addingTimeInterval(minutes * 60 + 1800),
                                    link: ExtractedMeetingLink(url: URL(string: "https://example.com/meet")!, provider: "Zoom"), calendarColor: nil)
                }
                return MeetingModePopoverViewController(
                    hardware: .init(isMicRunning: false, isMicMuted: false, isCameraRunning: false), safeMode: false,
                    calendarAuthorized: true, meetings: meetings, autoPauseMedia: false, micHotkeyEnabled: false,
                    onToggleMicMute: {}, onToggleSafeMode: {}, onToggleAutoPauseMedia: { _ in }, onToggleMicHotkey: { _ in },
                    onRequestCalendar: {}, onJoinMeeting: { _ in })
            }),
            ("Keep Awake", { name in
                // An app that isn't running is listed by the name it was saved under.
                KeepAwakePopoverViewController(isActive: false, activeDurationMinutes: nil, expiresAt: nil, stopAtLowBattery: false,
                                               watchedAppBundleID: name, statusMessage: nil, onPick: { _ in },
                                               onToggleLowBattery: { _ in }, onSelectWatchedApp: { _ in })
            }),
        ]
        /// Sized as a pop-up sizes itself, and what shows that name.
        func laid(_ controller: NSViewController, _ name: String) -> (size: NSSize, named: [NSView], root: NSView) {
            _ = controller.view
            showMore(in: controller.view)?.button.performClick(nil)
            let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentViewController = controller
            window.layoutIfNeeded()
            // What Show More hides joins the view again at the next layout.
            controller.view.layoutSubtreeIfNeeded()
            let size = controller.view.frame.size
            let named = descendants(controller.view).filter {
                ($0 as? NSPopUpButton)?.titleOfSelectedItem == name || !($0 is NSPopUpButton) && ($0 as? NSTextField)?.stringValue == name
            }
            let root = controller.view
            window.contentViewController = nil
            return (size, named, root)
        }
        for chosen in [NotchLook.dials, .blocks, .classic, .glass] {
            AppSettings.notchLook = chosen.rawValue
            for (popUp, make) in popUps {
                NotchShowMore.checksForgetChoices()
                let short = laid(make("Studio"), "Studio")
                NotchShowMore.checksForgetChoices()
                let full = laid(make(long), long)
                precondition(full.size == short.size, "\(popUp), \(chosen): \(full.size) with a long name, \(short.size) with a short one")
                precondition(!full.named.isEmpty && full.named.count == short.named.count, "\(popUp), \(chosen): \(full.named.count) names")
                for view in full.named {
                    let frame = view.convert(view.bounds, to: full.root)
                    precondition(view.toolTip == long && frame.minX >= 0 && frame.maxX <= full.size.width,
                                 "\(popUp), \(chosen): \(view.toolTip ?? "no tooltip") at \(frame)")
                }
                if chosen == .dials, let pictures = ProcessInfo.processInfo.environment["BRIM_WEATHER_RENDER"] {
                    NotchShowMore.checksForgetChoices()
                    let controller = make(long)
                    _ = controller.view
                    showMore(in: controller.view)?.button.performClick(nil)
                    let file = "long-\(popUp.lowercased().replacingOccurrences(of: " ", with: "-")).png"
                    try! draw(controller).0.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: pictures).appendingPathComponent(file))
                }
            }
        }
        NotchShowMore.checksForgetChoices()
    }

    /// Two apps of one name keep a line each, and every line picks its own app.
    private static func checkSameNamedApps() {
        let running = KeepAwakePopoverViewController.runningApps
        defer {
            KeepAwakePopoverViewController.runningApps = running
            NotchShowMore.checksForgetChoices()
        }
        KeepAwakePopoverViewController.runningApps = {
            [("Editor", "example.editor"), ("Off", "example.off"), ("Player", "example.one"), ("Player", "example.two")]
        }
        var picked: [String?] = []
        func open(_ saved: String?) -> (NSViewController, NSPopUpButton) {
            NotchShowMore.checksForgetChoices()
            let controller = KeepAwakePopoverViewController(isActive: false, activeDurationMinutes: nil, expiresAt: nil, stopAtLowBattery: false,
                                                            watchedAppBundleID: saved, statusMessage: nil, onPick: { _ in },
                                                            onToggleLowBattery: { _ in }, onSelectWatchedApp: { picked.append($0) })
            _ = controller.view
            showMore(in: controller.view)?.button.performClick(nil)
            return (controller, descendants(controller.view).compactMap { $0 as? NSPopUpButton }.first!)
        }
        let apps: [String?] = [nil, "example.editor", "example.off", "example.one", "example.two"]
        let lines = ["Off", "Editor", "Off (example.off)", "Player (example.one)", "Player (example.two)"]
        for (index, saved) in apps.enumerated() {
            let (controller, menu) = open(saved)
            precondition(menu.itemTitles == lines, "\(menu.itemTitles)")
            precondition(menu.indexOfSelectedItem == index && menu.toolTip == lines[index], "\(saved ?? "Off"): \(menu.indexOfSelectedItem)")
            withExtendedLifetime(controller) {}
        }
        let (controller, menu) = open(nil)
        for (index, app) in apps.enumerated() {
            menu.selectItem(at: index)
            menu.sendAction(menu.action, to: menu.target)
            precondition(picked.count == index + 1 && picked[index] == app && menu.toolTip == lines[index], "\(index): \(picked)")
        }
        withExtendedLifetime(controller) {}
        // A saved app that isn't running is still listed, and still the one picked.
        let (away, list) = open("example.gone")
        precondition(list.itemTitles == lines + ["example.gone"] && list.titleOfSelectedItem == "example.gone" && list.toolTip == "example.gone")
        list.sendAction(list.action, to: list.target)
        precondition(picked.last == "example.gone")
        withExtendedLifetime(away) {}
    }

    // MARK: - Samples

    static func samples() -> [Sample] {
        var list: [Sample] = []
        func add(_ name: String, _ make: @escaping () -> NSViewController) { list.append(Sample(name: name, make: make)) }
        let long = "A Very Long Name That Really Does Not Fit On One Line Of A Pop-up"

        // App Mixer
        func mixer(_ apps: [AudioAppEntry], note: String? = nil) -> NSViewController {
            let vc = NotchAppVolumePopoverViewController(master: (0.7, false), apps: apps, initialNote: note)
            _ = vc.view
            // Never picture the real output device: it can carry the owner's name.
            for case let label as NSTextField in descendants(vc.view) where label.toolTip?.hasPrefix("Active output device:") == true {
                label.stringValue = "MacBook Pro Speakers"
            }
            return vc
        }
        func app(_ index: Int, _ name: String, slider: Bool = true, muted: Bool = false) -> AudioAppEntry {
            AudioAppEntry(pid: pid_t(100 + index), name: name, bundleID: "example.app\(index)", icon: NSImage(named: NSImage.applicationIconName),
                          supportsVolumeSlider: slider, volume: muted ? 0 : 0.55, isMuted: muted, audioProcessObjectIDs: [])
        }
        let fewApps = [app(1, "Music"), app(2, "Safari"), app(3, "Zoom", slider: false)]
        let manyApps = (0..<10).map { app($0, $0 == 1 ? long : "App \($0 + 1)", slider: $0 % 3 != 2, muted: $0 == 3) }
        add("app-mixer-empty") { mixer([]) }
        add("app-mixer-ducked") {
            AppAudioMixerEngine.shared.setDuckState(active: true, preDuckVolumes: [:])
            defer { AppAudioMixerEngine.shared.clearDuckState() }
            return mixer(fewApps)
        }
        add("app-mixer-remembering") {
            let remembered = AppAudioMixerEngine.shared.rememberVolumes
            AppAudioMixerEngine.shared.rememberVolumes = true
            defer { AppAudioMixerEngine.shared.rememberVolumes = remembered }
            return mixer(fewApps)
        }
        add("app-mixer-typical") { mixer(fewApps) }
        add("app-mixer-full") { mixer(manyApps) }
        add("app-mixer-error") { mixer(fewApps, note: "Allow System Audio Recording to change app volume") }

        // Sound Output
        func device(_ id: UInt32, _ name: String, battery: Int? = nil) -> AudioOutputBarItem.OutputDevice {
            .init(id: id, name: name, transportType: 0, batterySummary: battery.map { "\($0)%" }, batteryPercent: battery)
        }
        add("audio-empty") { AudioOutputPickerViewController(devices: [], activeID: nil, onSelect: { _ in }) }
        add("audio-typical") { AudioOutputPickerViewController(devices: [device(1, "MacBook Pro Speakers"), device(2, "Headphones", battery: 80)], activeID: 1, onSelect: { _ in }) }
        add("audio-full") {
            let devices: [AudioOutputBarItem.OutputDevice] = (1...12).map { number in
                let level: Int? = number == 2 ? 8 : (number == 3 ? 76 : nil)
                return device(UInt32(number), number == 2 ? long : "Speaker \(number)", battery: level)
            }
            return AudioOutputPickerViewController(devices: devices, activeID: 2, onSelect: { _ in })
        }

        // Battery
        func battery(has: Bool = true, adapter: Int? = nil, health: Double? = 91, temperature: Double? = 31.4) -> NSViewController {
            let snapshot = BatteryInspectorSnapshot(hasBattery: has, percent: 64, isACPower: adapter != nil, isCharging: adapter != nil, isCharged: false,
                                                    timeRemainingText: adapter != nil ? "1:12 to full" : "4:36 remaining", wattage: adapter != nil ? 38.2 : -9.4,
                                                    adapterWatts: adapter, healthPercent: health, maxCapacityMah: health.map { _ in 5103 },
                                                    designCapacityMah: health.map { _ in 5608 }, cycleCount: has ? 212 : nil, temperatureCelsius: temperature)
            return BatteryInspectorPopoverViewController(snapshot: snapshot) { snapshot }
        }
        add("battery-none") { battery(has: false, health: nil, temperature: nil) }
        add("battery-typical") { battery() }
        add("battery-charging") { battery(adapter: 96) }
        add("battery-warning") { battery(health: 62, temperature: 44.5) }

        // Now Playing
        func playing(_ title: String, _ artist: String) -> NSViewController {
            let vc = NotchNowPlayingPopoverViewController()
            _ = vc.view
            vc.checkShow(title: title, artist: artist)
            return vc
        }
        add("now-playing-empty") { playing("", "") }
        add("now-playing-typical") { playing("Midnight City", "M83") }
        add("now-playing-full") { playing(long, long) }

        // Meeting Mode
        let now = Date()
        func meeting(_ title: String, in minutes: Double, link: Bool = true) -> UpcomingMeeting {
            UpcomingMeeting(title: title, startDate: now.addingTimeInterval(minutes * 60), endDate: now.addingTimeInterval(minutes * 60 + 1800),
                            link: link ? ExtractedMeetingLink(url: URL(string: "https://example.com/meet")!, provider: "Zoom") : nil, calendarColor: nil)
        }
        func meetingMode(authorized: Bool, meetings: [UpcomingMeeting] = [], muted: Bool = false, safe: Bool = false,
                         autoPause: Bool = false, hotkey: Bool = false, denied: Bool = false,
                         blocked: [String] = [], problem: String? = nil) -> NSViewController {
            let vc = MeetingModePopoverViewController(
                hardware: .init(isMicRunning: muted || safe, isMicMuted: muted, isCameraRunning: safe), safeMode: safe,
                calendarAuthorized: authorized, meetings: meetings, autoPauseMedia: autoPause, micHotkeyEnabled: hotkey,
                safeModeProblem: problem, blockedApps: blocked,
                onToggleMicMute: {}, onToggleSafeMode: {}, onToggleAutoPauseMedia: { _ in }, onToggleMicHotkey: { _ in },
                onRequestCalendar: {}, onJoinMeeting: { _ in })
            _ = vc.view
            if denied { vc.showCalendarDeniedHint() }
            return vc
        }
        add("meeting-empty") { meetingMode(authorized: true) }
        add("meeting-typical") { meetingMode(authorized: true, meetings: [meeting("Design review", in: 45), meeting("Stand-up", in: 120, link: false)]) }
        add("meeting-full") {
            meetingMode(authorized: true, meetings: [meeting(long, in: 4), meeting(long, in: 90), meeting("Lunch", in: 200)],
                        muted: true, safe: true, autoPause: true, hotkey: true)
        }
        add("meeting-denied") { meetingMode(authorized: false, denied: true) }
        add("meeting-music-blocked") {
            meetingMode(authorized: true, meetings: [meeting("Design review", in: 45)], autoPause: true, blocked: ["Spotify"])
        }
        add("meeting-desktop-failed") {
            meetingMode(authorized: true, meetings: [meeting("Design review", in: 45)], problem: ScreenShareSafeModeController.hideProblem)
        }
        add("meeting-both-hints") {
            meetingMode(authorized: true, meetings: [meeting(long, in: 4), meeting(long, in: 90), meeting("Lunch", in: 200)],
                        muted: true, safe: true, autoPause: true, hotkey: true,
                        blocked: ["Spotify", "Music"], problem: ScreenShareSafeModeController.restoreProblem)
        }
        add("meeting-both-hints-denied") {
            meetingMode(authorized: false, autoPause: true, denied: true,
                        blocked: ["Spotify", "Music"], problem: ScreenShareSafeModeController.hideProblem)
        }

        // Keep Awake
        func keepAwake(active: Bool, message: String? = nil, lowBattery: Bool = false, app: String? = nil) -> NSViewController {
            KeepAwakePopoverViewController(isActive: active, activeDurationMinutes: active ? 60 : nil,
                                           expiresAt: active ? now.addingTimeInterval(2400) : nil, stopAtLowBattery: lowBattery,
                                           watchedAppBundleID: app, statusMessage: message, onPick: { _ in },
                                           onToggleLowBattery: { _ in }, onSelectWatchedApp: { _ in })
        }
        add("keep-awake-off") { keepAwake(active: false) }
        add("keep-awake-active") { keepAwake(active: true, lowBattery: true, app: "example.editor") }
        add("keep-awake-stopped") { keepAwake(active: false, message: "Stopped: battery reached 20%", lowBattery: true) }

        // CPU Guard
        func guardList(_ count: Int) -> NSViewController {
            let readings = (0..<count).map { index in
                RunawayAppReading(pid: pid_t(900 + index), name: index == 0 ? long : "App \(index)", bundleID: "example.cpu\(index)",
                                  icon: NSImage(named: NSImage.applicationIconName), cpuPercent: index == 0 ? 184 : 60 - Double(index),
                                  energyImpact: index < 2 ? .high : .medium, isSustainedSpike: index == 0, runningApp: nil, launchDate: nil)
            }
            return RunawayAppsPopoverViewController(readings: readings, sampledAt: count > 0 ? now : nil,
                health: .init(thermalLabel: "Very Hot", thermalColor: .systemRed, memoryLabel: "Elevated", memoryColor: .systemYellow),
                onQuit: { _ in false }, onForceQuit: { _ in false }, onRefreshRequested: {}, onAllowlistChanged: {})
        }
        add("cpu-guard-empty") { guardList(0) }
        add("cpu-guard-typical") { guardList(2) }
        add("cpu-guard-full") { guardList(8) }

        // Recent Files
        func recent(_ count: Int) -> NSViewController {
            let files = (0..<count).map { index -> NotchRecentFile in
                let name = index == 0 ? "\(long).pdf" : (index % 2 == 0 ? "Screenshot \(index).png" : "Notes \(index).txt")
                return NotchRecentFile(url: URL(fileURLWithPath: "/brim-sample/\(name)"), name: name, date: now.addingTimeInterval(Double(-index * 900)),
                                       isScreenshot: index % 2 == 0 && index > 0, isImage: false)
            }
            return NotchRecentTrayPopoverViewController(files: files, onStageToShelf: { _ in }, onDismiss: {})
        }
        add("recent-empty") { recent(0) }
        add("recent-typical") { recent(3) }
        add("recent-full") { recent(12) }

        // Clipboard
        func clipboard(_ entries: [NotchClipEntry], paused: Bool = false) -> NSViewController {
            NotchClipboardPopoverViewController(
                entries: entries, plainTextMode: false, isPaused: paused, persistPinned: false, ignoredBundleIDsProvider: { [] },
                onSelect: { _, _ in }, onCopyString: { _ in }, onTogglePin: { _ in }, onTogglePlainText: { _ in },
                onTogglePause: { _ in }, onTogglePersistPinned: { _ in }, onToggleIgnoredBundleID: { _ in },
                onClearUnpinned: {}, onClearAll: {}, onRequestClose: {})
        }
        add("clipboard-empty") { clipboard([]) }
        add("clipboard-paused") { clipboard([], paused: true) }
        add("clipboard-typical") { clipboard([.init(kind: .text("Review lecture notes")), .init(kind: .link("https://example.com/a?utm_source=x"))]) }
        add("clipboard-full") {
            clipboard([.init(kind: .link("https://example.com/\(long)?utm_source=sample&utm_medium=check"), isPinned: true),
                       .init(kind: .color(hex: "#83F5D6", r: 0.51, g: 0.96, b: 0.84))]
                      + (0..<20).map { .init(kind: .text("Sample clip number \($0 + 1). \(long)")) })
        }

        // Scratchpad
        func scratchpad(_ text: String, checklist: Bool = false) -> NSViewController {
            UserDefaults.standard.set(0, forKey: NotchScratchpadBarItem.activePadDefaultsKey)
            UserDefaults.standard.set(text, forKey: NotchScratchpadBarItem.padDefaultsKey(for: 0))
            let vc = NotchScratchpadPopoverViewController(defaultsKey: "brim.checks.scratchpad")
            _ = vc.view
            if checklist { press("Checklist", in: vc.view) }
            return vc
        }
        add("scratchpad-empty") { scratchpad("") }
        add("scratchpad-full") { scratchpad((1...30).map { "Line \($0): \(long)" }.joined(separator: "\n")) }
        add("scratchpad-checklist") { scratchpad("- [ ] Book the room\n- [x] Send the agenda\n- [ ] \(long)", checklist: true) }
        add("scratchpad-checklist-empty") { scratchpad("", checklist: true) }

        // Color Picker
        let colors = ["#83F5D6", "#DAC0FF", "#FFBD7E", "#12494C", "#101418", "#F4F6F8", "#FF453A", "#32D74B", "#0A84FF", "#FFD60A"]
        func picker(_ count: Int, format: String) -> NSViewController {
            ColorPickerPopoverViewController(selectedFormat: format, historyHex: Array(colors.prefix(count)), initialStatus: nil,
                                             onPickColor: {}, onSelectFormat: { _ in }, onCopyHex: { $0 }, onClearHistory: {})
        }
        add("color-empty") { picker(0, format: "HEX") }
        add("color-typical") { picker(4, format: "HEX") }
        add("color-full") { picker(10, format: "HSL") }

        // Quick Convert
        func convert(_ query: String, clocks: Bool = false) -> NSViewController {
            let vc = QuickConvertPopoverViewController()
            _ = vc.view
            if clocks { press("Clocks", in: vc.view) }
            if !query.isEmpty, let field = descendants(vc.view).compactMap({ $0 as? NSSearchField }).first {
                field.stringValue = query
                vc.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            }
            return vc
        }
        add("convert-empty") { convert("") }
        add("convert-result") { convert("72F to C") }
        add("convert-css") { convert("24px to rem") }
        add("convert-currency") { convert("100 USD to EUR") }
        add("convert-error") { convert("what is this") }
        add("convert-clocks") { convert("", clocks: true) }

        // Camera Mirror (the view alone never touches the camera)
        func mirror(_ message: String, settings: Bool) -> NSViewController {
            let vc = NotchMirrorPopoverViewController()
            _ = vc.view
            vc.showMessage(message, showSettingsButton: settings)
            return vc
        }
        add("mirror-starting") { mirror("Starting camera…", settings: false) }
        add("mirror-denied") { mirror("Camera access is denied.\nEnable it in System Settings → Privacy & Security → Camera.", settings: true) }
        add("mirror-error") { mirror("Camera error: The device is in use by another application.", settings: false) }

        // File Shelf and Weather: drawn and measured here, changed elsewhere.
        func shelf(_ item: NotchShelfItem) -> NSViewController {
            NotchShelfQuickLookPopoverVC(item: item, initialMode: .preview, onCopy: {}, onAirDrop: {}, onRemove: {}, onDismiss: {})
        }
        add("shelf-text") { shelf(.text(id: UUID(), value: (1...40).map { "Line \($0) \(long)" }.joined(separator: "\n"), displayName: "\(long).txt")) }
        add("shelf-missing") {
            shelf(.file(id: UUID(), url: URL(fileURLWithPath: "/brim-sample/gone.pdf"), icon: NSImage(named: NSImage.applicationIconName)!, displayName: "gone.pdf"))
        }
        func weather(_ message: String, access: WeatherLocationAccess) -> NSViewController {
            let vc = WeatherCityViewController()
            _ = vc.view
            vc.showLocationButton(access)
            vc.show(message)
            vc.fit()
            return vc
        }
        func forecast(_ page: WeatherForecastPage) -> NSViewController {
            let vc = WeatherForecastViewController()
            vc.show(page)
            return vc
        }
        let columns = [("3 PM", "cloud.sun.fill", "18°", nil), ("6 PM", "cloud.rain.fill", "17°", "60%"), ("9 PM", "cloud.rain.fill", "15°", "80%"),
                       ("12 AM", "cloud.moon.fill", "14°", "20%"), ("3 AM", "cloud.fog.fill", "12°", nil), ("6 AM", "sun.max.fill", "11°", nil)]
            .map { WeatherForecastPage.Column(time: $0.0, symbol: $0.1, temperature: $0.2, rain: $0.3, spoken: $0.0) }
        let current = WeatherForecastPage.Now(symbol: "cloud.sun.fill", temperature: "18°C", condition: "Partly Cloudy", range: "High 21°  Low 11°", spoken: "Now")
        add("weather-forecast") { forecast(.init(place: "Auckland", now: current, columns: columns)) }
        add("weather-forecast-long") { forecast(.init(place: long, now: current, columns: columns)) }
        add("weather-loading") { forecast(.init(place: "Auckland", message: "Loading…")) }
        add("weather-failure") { forecast(.init(place: "Auckland", message: "Couldn’t reach the weather service.", canRetry: true)) }
        add("weather-stale") { forecast(.init(place: "Auckland", now: current, columns: columns, message: "Couldn’t reach the weather service.", canRetry: true)) }
        add("weather-empty") { weather("", access: .notAsked) }
        add("weather-error") { weather("Couldn’t find “\(long)”. Check the spelling.", access: .denied) }
        return list
    }

    // MARK: - Motion checks

    /// Pop-ups leave nothing running after closing, clicks count immediately without waiting on
    /// press springs, and Reduce Motion keeps pop-ups and buttons from moving or scaling.
    private static func checkPopoverMotion() {
        let savedLook = AppSettings.notchLook
        let savedReduced = NotchMotion.forcesReduced
        defer {
            AppSettings.notchLook = savedLook
            NotchMotion.forcesReduced = savedReduced
        }

        func pump(until done: () -> Bool, limit: TimeInterval = 1.2) {
            let deadline = Date().addingTimeInterval(limit)
            while !done(), Date() < deadline {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
            }
        }

        // Hidden anchor window (HiddenTestWindows keeps alpha at 0 and focus away).
        let host = NSWindow(contentRect: NSRect(x: 200, y: 500, width: 120, height: 44), styleMask: [.borderless], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.ignoresMouseEvents = true
        host.hasShadow = false
        let anchor = NSView(frame: NSRect(x: 20, y: 6, width: 80, height: 32))
        host.contentView?.addSubview(anchor)
        host.orderFront(nil)
        defer { host.orderOut(nil) }

        for look in [NotchLook.glass, .dials] {
            AppSettings.notchLook = look.rawValue
            NotchMotion.forcesReduced = false

            let popover = NotchPopover()
            NotchPopoverStyle.dress(popover)
            popover.behavior = .applicationDefined
            popover.contentViewController = samples().first { $0.name == "keep-awake-active" }!.make()
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            precondition(popover.isShown, "\(look): pop-up should be shown right after show()")
            pump(until: { !popover.isMoving })
            precondition(!popover.isMoving, "\(look): pop-up should settle after opening")

            let popWindow = popover.contentViewController?.view.window
            popover.close()
            precondition(!popover.isShown, "\(look): closing must count at once")
            precondition(popWindow?.ignoresMouseEvents == true, "\(look): leaving pop-up must ignore clicks at once")
            pump(until: { !popover.isMoving && !NotchPopover.anyMoving })
            precondition(!popover.isMoving && !NotchPopover.anyMoving, "\(look): nothing may keep animating after a pop-up closes")

            // Reduce Motion: fades in place without moving the window, glass insets, or content transform.
            NotchMotion.forcesReduced = true
            let reduced = NotchPopover()
            NotchPopoverStyle.dress(reduced)
            reduced.behavior = .applicationDefined
            reduced.contentViewController = samples().first { $0.name == "keep-awake-active" }!.make()
            reduced.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            guard let rWin = reduced.contentViewController?.view.window, let rRoot = reduced.contentViewController?.view else {
                preconditionFailure("\(look): reduced pop-up has no window")
            }
            let startOrigin = rWin.frame.origin
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.04))
            precondition(rWin.frame.origin == startOrigin, "\(look): Reduce Motion moved the pop-up window")
            if let glass = rRoot.subviews.compactMap({ $0 as? NotchGlassView }).first {
                let nonzero = rRoot.constraints.filter { $0.firstItem === glass && $0.constant != 0 }
                precondition(nonzero.isEmpty, "\(look): Reduce Motion inset the pop-up glass")
            }
            if let transform = rWin.contentView?.layer?.transform {
                precondition(CATransform3DIsIdentity(transform), "\(look): Reduce Motion scaled the pop-up")
            }
            reduced.close()
            pump(until: { !reduced.isMoving && !NotchPopover.anyMoving })
            precondition(!reduced.isMoving && !NotchPopover.anyMoving, "\(look): reduced pop-up left animations running")
        }

        // Clicks count immediately without waiting on a press/release spring, and Reduce Motion never scales.
        var clicks = 0
        final class ClickBox: NSObject {
            let fire: () -> Void
            init(_ fire: @escaping () -> Void) { self.fire = fire }
            @objc func go() { fire() }
        }
        let target = ClickBox { clicks += 1 }
        let button = FirstMouseButton(frame: NSRect(x: 10, y: 6, width: 80, height: 28))
        button.title = "Go"
        button.target = target
        button.action = #selector(ClickBox.go)
        host.contentView?.addSubview(button)
        NotchMotion.forcesReduced = false
        NotchPopoverMotion.press(button, true)
        button.performClick(nil)
        precondition(clicks == 1, "A pop-up button click must count at once")
        NotchPopoverMotion.press(button, false)

        NotchMotion.forcesReduced = true
        let reducedButton = FirstMouseButton(frame: NSRect(x: 10, y: 6, width: 80, height: 28))
        reducedButton.wantsLayer = true
        host.contentView?.addSubview(reducedButton)
        NotchPopoverMotion.press(reducedButton, true)
        precondition(reducedButton.layer.map { CATransform3DIsIdentity($0.transform) } ?? true, "Reduce Motion must not scale pressed buttons")
    }

    // MARK: - Helpers

    static func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    private static func press(_ title: String, in view: NSView) {
        guard let button = descendants(view).compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else {
            preconditionFailure("No “\(title)” button")
        }
        button.performClick(nil)
    }

    private static func contentSize(_ controller: NSViewController) -> NSSize {
        let view = controller.view
        let preferred = controller.preferredContentSize
        return preferred.width > 1 && preferred.height > 1 ? preferred : view.frame.size
    }

    /// Lays the pop-up out at its real size in a window that is never put on screen.
    static func draw(_ controller: NSViewController) -> (NSBitmapImageRep, NSSize) {
        _ = controller.view
        let size = contentSize(controller)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let backing = NSView(frame: NSRect(origin: .zero, size: size))
        backing.wantsLayer = true
        backing.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1).cgColor
        window.contentView = backing
        let view = controller.view
        view.translatesAutoresizingMaskIntoConstraints = true
        view.frame = backing.bounds
        backing.addSubview(view)
        backing.layoutSubtreeIfNeeded()
        CATransaction.flush()
        backing.displayIfNeeded()
        let image = backing.bitmapImageRepForCachingDisplay(in: backing.bounds)!
        backing.cacheDisplay(in: backing.bounds, to: image)
        return (image, size)
    }

    /// Controls and labels that stick out of the pop-up, are cut short or sit on each other.
    private static func layoutProblems(_ root: NSView) -> [String] {
        var problems: [String] = []
        var leaves: [(String, NSRect)] = []
        func check(_ view: NSView) {
            let frame = view.convert(view.bounds, to: root)
            var name = (view as? NSButton)?.title ?? (view as? NSTextField)?.stringValue ?? ""
            if name.isEmpty { name = view.toolTip ?? String(describing: type(of: view)) }
            name = String(name.prefix(32))
            if !root.bounds.insetBy(dx: -1, dy: -1).contains(frame) { problems.append("“\(name)” is outside the pop-up \(NSStringFromRect(frame.integral))") }
            if view is NSScrollView, frame.height < 40 { problems.append("a list is only \(Int(frame.height)) pt tall") }
            if let label = view as? NSTextField, !label.isEditable {
                // An ellipsis is fine; text that just stops is not.
                let elided: [NSLineBreakMode] = [.byTruncatingHead, .byTruncatingMiddle, .byTruncatingTail]
                if label.cell?.wraps == true, !elided.contains(label.lineBreakMode),
                   let needed = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.bounds.width, height: 10000)).height,
                   needed > label.bounds.height + 1 {
                    problems.append("“\(name)” is cut off")
                } else if label.cell?.wraps == false, !elided.contains(label.lineBreakMode),
                          label.attributedStringValue.size().width > label.bounds.width + 1 {
                    problems.append("“\(name)” is cut short")
                }
            }
            if let button = view as? NSButton, !button.title.isEmpty, button.cell?.wraps != true,
               button.attributedTitle.size().width + (button.image?.size.width ?? 0) > button.bounds.width + 1,
               button.lineBreakMode != .byTruncatingTail, (button.cell as? NSButtonCell)?.lineBreakMode != .byTruncatingTail,
               button.attributedTitle.attribute(.paragraphStyle, at: 0, effectiveRange: nil) == nil {
                problems.append("“\(name)” is squeezed")
            }
            if view is NSControl { leaves.append((name, frame)) }
        }
        func visit(_ view: NSView) {
            guard !view.isHidden else { return }
            if view is NSControl || view is NSScrollView { check(view) }
            // What scrolls is reachable by scrolling.
            if !(view is NSControl || view is NSScrollView) { view.subviews.forEach(visit) }
        }
        visit(root)
        for (index, first) in leaves.enumerated() {
            for second in leaves.dropFirst(index + 1) {
                let overlap = first.1.intersection(second.1)
                if overlap.width > 2 && overlap.height > 2 { problems.append("“\(first.0)” overlaps “\(second.0)”") }
            }
        }
        return problems
    }

    /// All the pictures on one page, each with its name and size.
    private static func writeSheet(_ rendered: [Rendered], to url: URL) {
        let column: CGFloat = 400, gap: CGFloat = 16, caption: CGFloat = 20
        let columns = 6
        var heights = [CGFloat](repeating: gap, count: columns)
        var places: [(Rendered, NSPoint)] = []
        for item in rendered {
            let slot = heights.indices.min { heights[$0] < heights[$1] }!
            places.append((item, NSPoint(x: gap + CGFloat(slot) * column, y: heights[slot])))
            heights[slot] += caption + item.size.height + gap
        }
        let size = NSSize(width: gap + CGFloat(columns) * column, height: heights.max()!)
        let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
        NSColor(white: 0.32, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        for (item, origin) in places {
            let title = "\(item.name)  \(Int(item.size.width))×\(Int(item.size.height))" as NSString
            title.draw(at: NSPoint(x: origin.x, y: size.height - origin.y - caption + 4),
                       withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white])
            let box = NSRect(x: origin.x, y: size.height - origin.y - caption - item.size.height, width: item.size.width, height: item.size.height)
            item.image.draw(in: box)
            NSColor(white: 1, alpha: 0.5).setStroke()
            NSBezierPath(rect: box.insetBy(dx: -0.5, dy: -0.5)).stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        try! sheet.representation(using: .png, properties: [:])!.write(to: url)
    }
}
#endif
