//
//  AppDelegate.swift
//  MTMR
//
//  Created by Anton Palgunov on 16/03/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import ServiceManagement



enum BrimIcon {
    static func template(size: CGFloat) -> NSImage {
        // Copy before sizing so the menu, profile and Control Strip stay independent.
        let icon = #imageLiteral(resourceName: "StatusImage").copy() as! NSImage
        icon.size = NSSize(width: size, height: size)
        icon.isTemplate = true
        return icon
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var isBlockedApp: Bool = false
    private var mainTouchBarToggle: NSMenuItem?
    private var pomodoroStatusObserver: NSObjectProtocol?
    private var hasLaunched = false

    /// A brim:// link. It can be what launches Brim, and then arrives before launching is done.
    func application(_: NSApplication, open urls: [URL]) {
        // Every one is offered; the last is the one kept.
        guard !urls.filter(WebsiteNotch.receive).isEmpty, hasLaunched else { return }
        DesignerWindowController.shared.showWebsiteNotch()
    }


    func applicationDidFinishLaunching(_: Notification) {
        // The launch event is only available here.
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let openedAtLogin = launchEvent?.eventID == kAEOpenApplication
            && launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        NSLog("MTMR 2026: App Starting Up...")
        _ = BrimActivityGate.shared
        NotchGlass.applyAmount()
        if CommandLine.arguments.contains("--show-simulator") {
            AppSettings.enableSimulatorForSessionOnly()
        }
        PomodoroBarItem.restoreTimersAtLaunch()
        NotchMeetingModeBarItem.restoreCrashedSafeModeIfNeeded()

        // 1. Status bar icon FIRST — this must succeed before anything risky
        NSLog("MTMR 2026: Creating Status Bar Item...")
        if let button = statusItem.button {
            button.image = BrimIcon.template(size: 20)
            button.imagePosition = .imageLeading
            button.toolTip = "Brim"
            button.setAccessibilityLabel("Brim")
            NSLog("MTMR 2026: Status Item Button Image Set.")
        } else {
            NSLog("MTMR 2026: ERROR — Status Item Button is nil!")
        }
        pomodoroStatusObserver = NotificationCenter.default.addObserver(
            forName: PomodoroBarItem.menuBarStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, let button = self.statusItem.button else { return }
            if let text = note.userInfo?["text"] as? String, !text.isEmpty {
                self.statusItem.length = NSStatusItem.variableLength
                button.attributedTitle = NSAttributedString(
                    string: text,
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
                        .foregroundColor: NSColor.labelColor,
                    ]
                )
            } else {
                button.title = ""
                self.statusItem.length = NSStatusItem.squareLength
            }
        }
        PomodoroTimerCoordinator.shared.refreshMenuBarStatus()
        installMainMenu()
        createMenu()
        NSLog("MTMR 2026: Menu Created.")

        // Permission status is checked silently; never prompt on launch.
        NSLog("Brim: Keyboard permission: %@", StudioPermissions.keyboardAccess ? "granted" : "not granted")

        // 4. Touch Bar setup (deferred — uses private APIs that may fail)
        DispatchQueue.main.async {
            NSLog("MTMR 2026: Setting up Touch Bar Control Strip...")
            TouchBarController.shared.setupControlStripPresence()
            NSLog("MTMR 2026: Control Strip Presence Setup Complete.")
        }

        // 5. File watching and notifications
        // Studio saves trigger explicit runtime reloads; legacy presets stay untouched.
        NSLog("MTMR 2026: Default Config Watcher Started.")

        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateIsBlockedApp), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateIsBlockedApp), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateIsBlockedApp), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        TouchBarController.runsLiveWidgets = true
        TouchBarController.shared.syncLiveWidgets()

        // 6. Open Studio when the user opens Brim, but stay out of the way at login.
        hasLaunched = true
        if !openedAtLogin || WebsiteNotch.pending != nil {
            DispatchQueue.main.async {
                DesignerWindowController.shared.showWindow()
            }
        }

        NSLog("MTMR 2026: Startup complete.")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let studio = DesignerWindowController.shared
        guard studio.hasUnsavedChanges else { return .terminateNow }
        studio.showWindow()
        studio.confirmDiscardingChanges { sender.reply(toApplicationShouldTerminate: $0) }
        return .terminateLater
    }

    func applicationWillTerminate(_: Notification) {
        if let pomodoroStatusObserver {
            NotificationCenter.default.removeObserver(pomodoroStatusObserver)
            self.pomodoroStatusObserver = nil
        }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        TouchBarController.shared.clearSimulatorIfPresent()
        _ = StudioDismissAnyCompactOverlay()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DesignerWindowController.shared.showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    @objc func openDesigner(_: Any?) {
        DesignerWindowController.shared.showWindow()
    }

    @objc func openSettings(_: Any?) { DesignerWindowController.shared.showWindow(tab: "Settings") }
    @objc func openHelp(_: Any?) { DesignerWindowController.shared.showWindow(tab: "Tips") }
    @objc func openGitHub(_: Any?) { NSWorkspace.shared.open(URL(string: "https://github.com/Caylum-Hudson/brim")!) }
    @objc func applyChanges(_: Any?) { DesignerWindowController.shared.save() }
    @objc func undoChange(_: Any?) { undoOrRedo("undo:") }
    @objc func redoChange(_: Any?) { undoOrRedo("redo:") }

    private func undoOrRedo(_ action: String) {
        if DesignerWindowController.shared.isKeyWindow {
            DesignerWindowController.shared.undo(redo: action == "redo:")
        } else {
            NSApp.sendAction(Selector(action), to: nil, from: nil)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(applyChanges(_:)):
            return DesignerWindowController.shared.isKeyWindow && DesignerWindowController.shared.canSave
        case #selector(undoChange(_:)):
            return DesignerWindowController.shared.isKeyWindow || NSApp.target(forAction: Selector(("undo:"))) != nil
        case #selector(redoChange(_:)):
            return DesignerWindowController.shared.isKeyWindow || NSApp.target(forAction: Selector(("redo:"))) != nil
        default:
            return true
        }
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let menu = NSMenu(title: title)
            let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            entry.submenu = menu
            mainMenu.addItem(entry)
            return menu
        }
        @discardableResult
        func add(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil, to menu: NSMenu) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }

        let app = submenu("Brim")
        add("About Brim", #selector(showAbout(_:)), target: self, to: app)
        app.addItem(.separator())
        add("Settings…", #selector(openSettings(_:)), ",", target: self, to: app)
        app.addItem(.separator())
        mainTouchBarToggle = add("", #selector(toggleCustomTouchBar(_:)), target: self, to: app)
        add("Keyboard Control Permission…", #selector(openKeyboardPermissionSettings(_:)), target: self, to: app)
        app.addItem(.separator())
        let services = NSMenu(title: "Services")
        app.addItem(withTitle: "Services", action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
        app.addItem(.separator())
        add("Hide Brim", #selector(NSApplication.hide(_:)), "h", to: app)
        add("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], to: app)
        add("Show All", #selector(NSApplication.unhideAllApplications(_:)), to: app)
        app.addItem(.separator())
        add("Quit Brim", #selector(NSApplication.terminate(_:)), "q", to: app)

        let file = submenu("File")
        add("Open Studio", #selector(openDesigner(_:)), "0", target: self, to: file)
        file.addItem(.separator())
        add("Close Window", #selector(NSWindow.performClose(_:)), "w", to: file)
        add("Apply", #selector(applyChanges(_:)), "s", target: self, to: file)

        let edit = submenu("Edit")
        add("Undo", #selector(undoChange(_:)), "z", target: self, to: edit)
        add("Redo", #selector(redoChange(_:)), "z", [.command, .shift], target: self, to: edit)
        edit.addItem(.separator())
        for (title, selector, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            add(title, Selector(selector), key, to: edit)
        }

        let view = submenu("View")
        add("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], to: view)

        let window = submenu("Window")
        add("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", to: window)
        add("Zoom", #selector(NSWindow.performZoom(_:)), to: window)
        window.addItem(.separator())
        add("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), to: window)
        NSApp.windowsMenu = window

        let help = submenu("Help")
        add("Brim Tips", #selector(openHelp(_:)), "?", target: self, to: help)
        add("Brim on GitHub", #selector(openGitHub(_:)), target: self, to: help)
        NSApp.helpMenu = help
        NSApp.mainMenu = mainMenu
    }

    @objc func showAbout(_: Any?) {
        let credits = NSMutableAttributedString()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 12),
            .foregroundColor: NSColor.labelColor,
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        func link(_ text: String, _ urlString: String) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.linkColor,
                .link: URL(string: urlString)!,
                .cursor: NSCursor.pointingHand,
            ])
        }

        credits.append(NSAttributedString(string: "Brim", attributes: titleAttrs))
        credits.append(NSAttributedString(string: "\n", attributes: bodyAttrs))
        credits.append(link("github.com/Caylum-Hudson/brim", "https://github.com/Caylum-Hudson/brim"))
        credits.append(NSAttributedString(string: "\n\nBuilt on MTMR Designer by Jose (", attributes: bodyAttrs))
        credits.append(link("github.com/josmanvis", "https://github.com/josmanvis"))
        credits.append(NSAttributedString(string: ") and MTMR by Anton Palgunov (", attributes: bodyAttrs))
        credits.append(link("github.com/Toxblh/MTMR", "https://github.com/Toxblh/MTMR"))
        credits.append(NSAttributedString(string: ")", attributes: bodyAttrs))

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center
        credits.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: credits.length))

        let options: [NSApplication.AboutPanelOptionKey: Any] = [
            .credits: credits,
            .applicationVersion: Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "",
        ]
        NSApp.orderFrontStandardAboutPanel(options: options)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func updateIsBlockedApp() {
        let nextBlocked: Bool
        if let frontmostAppId = TouchBarController.shared.frontmostApplicationIdentifier {
            nextBlocked = AppSettings.blacklistedAppIds.contains(frontmostAppId)
        } else {
            nextBlocked = false
        }
        guard nextBlocked != isBlockedApp else { return }
        isBlockedApp = nextBlocked
        createMenu()
    }

    @objc func toggleControlStrip(_ item: NSMenuItem) {
        item.state = item.state == .on ? .off : .on
        do {
            try StudioStore.shared.setKeepControlStrip(item.state == .on)
            TouchBarController.shared.resetControlStrip()
        } catch {
            NSLog("Could not save Control Strip preference: %@", error.localizedDescription)
            item.state = AppSettings.showControlStripState ? .on : .off
        }
    }

    @objc func toggleBlackListedApp(_: Any?) {
        if let appIdentifier = TouchBarController.shared.frontmostApplicationIdentifier {
            if let index = TouchBarController.shared.blacklistAppIdentifiers.firstIndex(of: appIdentifier) {
                TouchBarController.shared.blacklistAppIdentifiers.remove(at: index)
            } else {
                TouchBarController.shared.blacklistAppIdentifiers.append(appIdentifier)
            }
            
            AppSettings.blacklistedAppIds = TouchBarController.shared.blacklistAppIdentifiers
            TouchBarController.shared.updateActiveApp()
            updateIsBlockedApp()
        }
    }

    @objc func toggleHapticFeedback(_ item: NSMenuItem) {
        item.state = item.state == .on ? .off : .on
        AppSettings.hapticFeedbackState = item.state == .on
    }

    @objc func toggleMultitouch(_ item: NSMenuItem) {
        item.state = item.state == .on ? .off : .on
        AppSettings.multitouchGestures = item.state == .on
        TouchBarController.shared.basicView?.legacyGesturesEnabled = item.state == .on
    }

    @objc func toggleStartAtLogin(_: Any?) {
        do {
            let service = SMAppService.mainApp
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch { NSApp.presentError(error) }
        createMenu()
    }

    @objc func openKeyboardPermissionSettings(_: Any?) { _ = StudioPermissions.openSettings() }

    @objc func toggleCustomTouchBar(_: Any?) {
        TouchBarController.shared.setEnabled(!AppSettings.touchBarEnabled)
    }

    func createMenu() {
        let menu = NSMenu()
        let isOnScreenMode = AppSettings.simulatorEnabled
        let isNotch = isOnScreenMode && AppSettings.simulatorMode != "bottom"
        let toggleTitle: String
        if isNotch {
            toggleTitle = AppSettings.touchBarEnabled ? "Turn Brim Notch Off" : "Turn Brim Notch On"
        } else if isOnScreenMode {
            toggleTitle = AppSettings.touchBarEnabled ? "Turn Brim Bar Off" : "Turn Brim Bar On"
        } else {
            toggleTitle = AppSettings.touchBarEnabled ? "Turn Custom Touch Bar Off" : "Turn Custom Touch Bar On"
        }
        mainTouchBarToggle?.title = toggleTitle
        let touchBarToggle = NSMenuItem(title: toggleTitle, action: #selector(toggleCustomTouchBar(_:)), keyEquivalent: "")
        touchBarToggle.target = self
        menu.addItem(touchBarToggle)
        menu.addItem(withTitle: "Open Studio", action: #selector(openDesigner(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        menu.addItem(.separator())

        let startAtLogin = NSMenuItem(title: "Start at Login", action: #selector(toggleStartAtLogin(_:)), keyEquivalent: "")
        startAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off

        if isOnScreenMode {
            menu.addItem(startAtLogin)
        } else {
            let toggleBlackList = NSMenuItem(title: "Use Native Bar in Current App", action: #selector(toggleBlackListedApp(_:)), keyEquivalent: "B")
            toggleBlackList.state = isBlockedApp ? .on : .off

            let keepControlStrip = NSMenuItem(title: "Keep macOS Control Strip", action: #selector(toggleControlStrip(_:)), keyEquivalent: "T")
            keepControlStrip.state = AppSettings.showControlStripState ? .on : .off

            let hapticFeedback = NSMenuItem(title: "Haptic Feedback", action: #selector(toggleHapticFeedback(_:)), keyEquivalent: "H")
            hapticFeedback.state = AppSettings.hapticFeedbackState ? .on : .off

            let multitouchGestures = NSMenuItem(title: "Volume and Brightness Gestures", action: #selector(toggleMultitouch(_:)), keyEquivalent: "")
            multitouchGestures.state = AppSettings.multitouchGestures ? .on : .off

            let settingSeparator = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
            settingSeparator.isEnabled = false

            menu.addItem(settingSeparator)
            menu.addItem(hapticFeedback)
            menu.addItem(keepControlStrip)
            menu.addItem(toggleBlackList)
            menu.addItem(startAtLogin)
            menu.addItem(multitouchGestures)
        }
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "About Brim", action: #selector(showAbout(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Quit Brim", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

}
