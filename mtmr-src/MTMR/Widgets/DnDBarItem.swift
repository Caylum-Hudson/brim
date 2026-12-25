//
//  DnDBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 29/08/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

/// macOS has no public way for an app to read or switch a Focus: the setting
/// older versions used is ignored since macOS 12. The widget therefore opens
/// Focus settings and never claims that Do Not Disturb is on.
class DnDBarItem: CustomButtonTouchBarItem {
    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        isBordered = false
        setWidth(value: 38)
        if let symbol = NSImage(systemSymbolName: "moon", accessibilityDescription: "Focus settings") {
            symbol.size = NSSize(width: 20, height: 20)
            symbol.isTemplate = true
            image = symbol
        } else {
            image = StudioControlStyle.image("dnd", fallback: NSImage(named: "dnd-off"))
        }
        view.toolTip = "Open Focus settings"
        view.setAccessibilityLabel("Open Focus settings")
        actions.append(ItemAction(trigger: .singleTap) { FocusSettings.open() })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

enum FocusSettings {
    static func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
