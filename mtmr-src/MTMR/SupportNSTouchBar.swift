//
//  ExtendNSTouchBar.swift
//  MTMR
//
//  Created by Anton Palgunov on 07/06/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

func presentSystemModal(_ touchBar: NSTouchBar!, systemTrayItemIdentifier identifier: NSTouchBarItem.Identifier!) {
    if StudioPresentCompactOverlay(touchBar, identifier) { return }
    NSTouchBar.presentSystemModalTouchBar(touchBar, systemTrayItemIdentifier: identifier)
}

func presentSystemModal(_ touchBar: NSTouchBar!, placement: Int64, systemTrayItemIdentifier identifier: NSTouchBarItem.Identifier!) {
    _ = StudioDismissAnyCompactOverlay()
    NSTouchBar.presentSystemModalTouchBar(touchBar, placement: placement, systemTrayItemIdentifier: identifier)
}

func minimizeSystemModal(_ touchBar: NSTouchBar!) {
    if StudioMinimizeCompactOverlay(touchBar) { return }
    NSTouchBar.minimizeSystemModalTouchBar(touchBar)
}

func dismissSystemModal(_ touchBar: NSTouchBar!) {
    if StudioDismissCompactOverlay(touchBar) { return }
    NSTouchBar.dismissSystemModalTouchBar(touchBar)
}
