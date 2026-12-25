//
//  NightShiftBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 28/08/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

class NightShiftBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.kind = .toggle(isOn: isNightShiftEnabled)
        return readout
    }

    private let nsclient = CBBlueLightClient()
    private var openObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    private var blueLightStatus: Status {
        var status = Status()
        nsclient.getBlueLightStatus(&status)
        return status
    }

    private var isNightShiftEnabled: Bool {
        return blueLightStatus.enabled.boolValue
    }

    private func setNightShift(state: Bool) {
        _ = nsclient.setEnabled(state)
    }

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        isBordered = false
        setWidth(value: 38)

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in self?.nightShiftAction() })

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
        if let openObserver {
            NotificationCenter.default.removeObserver(openObserver)
            self.openObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func nightShiftAction() {
        setNightShift(state: !isNightShiftEnabled)
        refresh()
    }

    @objc func refresh() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refresh() }
            return
        }
        let enabled = isNightShiftEnabled
        let symbolName = enabled ? "moon.stars.fill" : "moon.stars"
        let fallbackName = enabled ? "nightShiftOn" : "nightShiftOff"
        if let symbolImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: enabled ? "Night Shift On" : "Night Shift Off") {
            symbolImage.size = NSSize(width: 20, height: 20)
            symbolImage.isTemplate = true
            image = symbolImage
        } else {
            image = StudioControlStyle.image("nightShift", fallback: NSImage(named: fallbackName))
        }
    }
}
