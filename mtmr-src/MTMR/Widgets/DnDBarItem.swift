//
//  DnDBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 29/08/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

class DnDBarItem: CustomButtonTouchBarItem {
    private var dndObserver: NSObjectProtocol?
    private var openObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        isBordered = false
        setWidth(value: 38)

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in self?.DnDToggle() })

        dndObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(DoNotDisturb.notificationName),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let dndObserver {
            DistributedNotificationCenter.default().removeObserver(dndObserver)
            self.dndObserver = nil
        }
        if let openObserver {
            NotificationCenter.default.removeObserver(openObserver)
            self.openObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func DnDToggle() {
        DoNotDisturb.isEnabled = !DoNotDisturb.isEnabled
        refresh()
    }

    @objc func refresh() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refresh() }
            return
        }
        let enabled = DoNotDisturb.isEnabled
        let symbolName = enabled ? "bell.slash.fill" : "bell"
        let fallbackName = enabled ? "dnd-on" : "dnd-off"
        if let symbolImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: enabled ? "Do Not Disturb On" : "Do Not Disturb Off") {
            symbolImage.size = NSSize(width: 20, height: 20)
            symbolImage.isTemplate = true
            image = symbolImage
        } else {
            image = StudioControlStyle.image("dnd", fallback: NSImage(named: fallbackName))
        }
    }
}

public struct DoNotDisturb {
    private static let appId = "com.apple.notificationcenterui" as CFString
    fileprivate static let notificationName = "com.apple.notificationcenterui.dndprefs_changed"

    private static func set(_ key: String, value: CFPropertyList?) {
        CFPreferencesSetValue(key as CFString, value, appId, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    private static func commitChanges() {
        CFPreferencesSynchronize(appId, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name(notificationName),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        if #unavailable(macOS 12.0) {
            NSRunningApplication.runningApplications(withBundleIdentifier: appId as String).first?.terminate()
        }
    }

    private static func enable() {
        set("dndStart", value: nil)
        set("dndEnd", value: nil)
        set("doNotDisturb", value: true as CFPropertyList)
        set("doNotDisturbDate", value: Date() as CFPropertyList)
        commitChanges()
    }

    private static func disable() {
        set("dndStart", value: nil)
        set("dndEnd", value: nil)
        set("doNotDisturb", value: false as CFPropertyList)
        set("doNotDisturbDate", value: nil)
        commitChanges()
    }

    static var isEnabled: Bool {
        get {
            var keyExistsAndHasValidFormat = DarwinBoolean(false)
            let value = CFPreferencesGetAppBooleanValue("doNotDisturb" as CFString, appId, &keyExistsAndHasValidFormat)
            return keyExistsAndHasValidFormat.boolValue ? value : false
        }
        set {
            newValue ? enable() : disable()
        }
    }
}
