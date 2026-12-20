//
//  NightShiftBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 28/08/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

class NightShiftBarItem: CustomButtonTouchBarItem {
    private let nsclient = CBBlueLightClient()
    private var timer: Timer?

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

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refresh()
        }

        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
        timer = nil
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
