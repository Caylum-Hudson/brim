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

class AppDelegate: NSObject, NSApplicationDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var isBlockedApp: Bool = false
    private var mainTouchBarToggle: NSMenuItem?
    private var pomodoroStatusObserver: NSObjectProtocol?


    func applicationDidFinishLaunching(_: Notification) {
        NSLog("MTMR 2026: App Starting Up...")
        _ = BrimActivityGate.shared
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
        let mainMenu = NSMenu()
        let appMenu = NSMenu(title:"Brim")
        appMenu.addItem(withTitle:"Open Studio",action:#selector(openDesigner(_:)),keyEquivalent:"0").target = self
        let touchBarToggle = NSMenuItem(title:"",action:#selector(toggleCustomTouchBar(_:)),keyEquivalent:"")
        touchBarToggle.target = self
        appMenu.addItem(touchBarToggle)
        mainTouchBarToggle = touchBarToggle
        let services = NSMenuItem(title:"Services",action:nil,keyEquivalent:"")
        services.submenu = NSMenu(title:"Services")
        appMenu.addItem(withTitle:"Keyboard Control Permission…",action:#selector(openKeyboardPermissionSettings(_:)),keyEquivalent:"").target = self
        appMenu.addItem(services)
        NSApp.servicesMenu = services.submenu
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"Quit Brim",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let appEntry = NSMenuItem(title:"Brim",action:nil,keyEquivalent:"")
        appEntry.submenu = appMenu
        mainMenu.addItem(appEntry)
        let editMenu = NSMenu(title:"Edit")
        for (title, selector, key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            editMenu.addItem(withTitle:title,action:Selector(selector),keyEquivalent:key)
        }
        let editEntry = NSMenuItem(title:"Edit",action:nil,keyEquivalent:"")
        editEntry.submenu = editMenu
        mainMenu.addItem(editEntry)
        NSApp.mainMenu = mainMenu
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
        // 6. Auto-open the Designer window on launch
        DispatchQueue.main.async {
            NSLog("MTMR 2026: Opening Designer window...")
            DesignerWindowController.shared.showWindow()
        }

        NSLog("MTMR 2026: Startup complete.")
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
        menu.addItem(withTitle: "Open Studio", action: #selector(openDesigner(_:)), keyEquivalent: "D")
        menu.addItem(.separator())

        let startAtLogin = NSMenuItem(title: "Start at login", action: #selector(toggleStartAtLogin(_:)), keyEquivalent: "L")
        startAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off

        if isOnScreenMode {
            menu.addItem(startAtLogin)
        } else {
            let toggleBlackList = NSMenuItem(title: "Use native bar in current app", action: #selector(toggleBlackListedApp(_:)), keyEquivalent: "B")
            toggleBlackList.state = isBlockedApp ? .on : .off

            let keepControlStrip = NSMenuItem(title: "Keep macOS Control Strip", action: #selector(toggleControlStrip(_:)), keyEquivalent: "T")
            keepControlStrip.state = AppSettings.showControlStripState ? .on : .off

            let hapticFeedback = NSMenuItem(title: "Haptic Feedback", action: #selector(toggleHapticFeedback(_:)), keyEquivalent: "H")
            hapticFeedback.state = AppSettings.hapticFeedbackState ? .on : .off

            let multitouchGestures = NSMenuItem(title: "Volume/Brightness gestures", action: #selector(toggleMultitouch(_:)), keyEquivalent: "")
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
