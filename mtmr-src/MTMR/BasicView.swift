//
//  BasicView.swift
//  MTMR
//
//  Created by Fedor Zaitsev on 3/29/20.
//  Copyright © 2020 Anton Palgunov. All rights reserved.
//

import Foundation


class BasicView: NSCustomTouchBarItem, NSGestureRecognizerDelegate {

    // legacy gesture positions
    // by legacy I mean gestures to increse/decrease volume/brigtness which can be checked from app menu
    var legacyPrevPositions: [Int: CGFloat] = [2:0, 3:0, 4:0]
    var legacyGesturesEnabled = false

    init(identifier: NSTouchBarItem.Identifier, items: [NSTouchBarItem], frames: [CGRect]? = nil, frameProvider: (([Int: CGFloat]) -> [CGRect])? = nil) {
        super.init(identifier: identifier)
        let views = items.compactMap { $0.view }
        if let frames = frames, let frameProvider = frameProvider {
            view = StudioPositionedView(views:views,frames:frames,frameProvider:frameProvider)
        } else {
            let stackView = NSStackView(views: views)
            stackView.spacing = 8
            stackView.orientation = .horizontal
            view = stackView
        }

        let twofingers = NSPanGestureRecognizer(target: self, action: #selector(twofingersHandler(_:)))
        twofingers.numberOfTouchesRequired = 2
        twofingers.allowedTouchTypes = .direct
        view.addGestureRecognizer(twofingers)

        let threefingers = NSPanGestureRecognizer(target: self, action: #selector(threefingersHandler(_:)))
        threefingers.numberOfTouchesRequired = 3
        threefingers.allowedTouchTypes = .direct
        view.addGestureRecognizer(threefingers)

        let fourfingers = NSPanGestureRecognizer(target: self, action: #selector(fourfingersHandler(_:)))
        fourfingers.numberOfTouchesRequired = 4
        fourfingers.allowedTouchTypes = .direct
        view.addGestureRecognizer(fourfingers)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func gestureHandler(position: CGFloat, fingers: Int, state: NSGestureRecognizer.State) {
        switch state {
        case .began:
            legacyPrevPositions[fingers] = position
        case .changed:
            if self.legacyGesturesEnabled {
                if fingers == 2 {
                    let prevPos = legacyPrevPositions[fingers] ?? position
                    if ((position - prevPos) > 10) || ((prevPos - position) > 10) {
                        if position > prevPos {
                            HIDPostAuxKey(NX_KEYTYPE_SOUND_UP)
                        } else if position < prevPos {
                            HIDPostAuxKey(NX_KEYTYPE_SOUND_DOWN)
                        }
                        legacyPrevPositions[fingers] = position
                    }
                }
                if fingers == 3 {
                    let prevPos = legacyPrevPositions[fingers] ?? position
                    if ((position - prevPos) > 15) || ((prevPos - position) > 15) {
                        if position > prevPos {
                            HIDPostAuxKey(NX_KEYTYPE_BRIGHTNESS_UP)
                        } else if position < prevPos {
                            HIDPostAuxKey(NX_KEYTYPE_BRIGHTNESS_DOWN)
                        }
                        legacyPrevPositions[fingers] = position
                    }
                }
            }
        default:
            break
        }
    }

    @objc func twofingersHandler(_ sender: NSGestureRecognizer?) {
        guard let sender else { return }
        let position = sender.location(in: sender.view).x
        self.gestureHandler(position: position, fingers: 2, state: sender.state)
    }

    @objc func threefingersHandler(_ sender: NSGestureRecognizer?) {
        guard let sender else { return }
        let position = sender.location(in: sender.view).x
        self.gestureHandler(position: position, fingers: 3, state: sender.state)
    }

    @objc func fourfingersHandler(_ sender: NSGestureRecognizer?) {
        guard let sender else { return }
        let position = sender.location(in: sender.view).x
        self.gestureHandler(position: position, fingers: 4, state: sender.state)
    }
}
