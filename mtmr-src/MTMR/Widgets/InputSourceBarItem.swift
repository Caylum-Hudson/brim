//
//  InputSourceBarItem.swift
//  MTMR
//
//  Created by Daniel Apatin on 22.04.2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa

class InputSourceBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.image = image
        readout.kind = title.isEmpty ? .action : .value(title)
        return readout
    }

    fileprivate var notificationCenter: CFNotificationCenter
    let buttonSize = NSSize(width: 21, height: 21)

    init(identifier: NSTouchBarItem.Identifier) {
        notificationCenter = CFNotificationCenterGetDistributedCenter()
        super.init(identifier: identifier, title: "⏳")

        observeIputSourceChangedNotification()
        textInputSourceDidChange()
        
        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.switchInputSource()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(notificationCenter, UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()))
    }

    @objc public func textInputSourceDidChange() {
        let currentSource = TISCopyCurrentKeyboardInputSource().takeRetainedValue()

        var iconImage: NSImage?

        if let imageURL = currentSource.iconImageURL,
            let image = NSImage(contentsOf: imageURL) {
            iconImage = image
        } else if let iconRef = currentSource.iconRef {
            iconImage = NSImage(iconRef: iconRef)
        }

        if let iconImage = iconImage {
            iconImage.size = buttonSize
            image = iconImage
            title = ""
        } else {
            title = currentSource.name
        }
    }

    @objc private func switchInputSource() {
        var inputSources: [TISInputSource] = []

        let currentSource = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let inputSourceNSArray = TISCreateInputSourceList(nil, false).takeRetainedValue() as NSArray
        guard let elements = inputSourceNSArray as? [TISInputSource] else { return }

        inputSources = elements.filter({
            $0.category == TISInputSource.Category.keyboardInputSource && $0.isSelectable
        })

        guard inputSources.count > 1 else { return }
        let currentIndex = inputSources.firstIndex { $0.id == currentSource.id } ?? -1
        let nextSource = inputSources[(currentIndex + 1) % inputSources.count]
        TISSelectInputSource(nextSource)
    }

    @objc public func observeIputSourceChangedNotification() {
        let callback: CFNotificationCallback = { _, observer, _, _, _ in
            guard let observer else { return }
            let item = Unmanaged<InputSourceBarItem>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { [weak item] in item?.textInputSourceDidChange() }
        }

        CFNotificationCenterAddObserver(notificationCenter,
                                        UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()),
                                        callback,
                                        kTISNotifySelectedKeyboardInputSourceChanged,
                                        nil,
                                        .deliverImmediately)
    }
}

extension TISInputSource {
    enum Category {
        static var keyboardInputSource: String {
            return kTISCategoryKeyboardInputSource as String
        }
    }

    private func getProperty(_ key: CFString) -> AnyObject? {
        let cfType = TISGetInputSourceProperty(self, key)
        if let cfType {
            return Unmanaged<AnyObject>.fromOpaque(cfType).takeUnretainedValue()
        } else {
            return nil
        }
    }

    var id: String {
        return getProperty(kTISPropertyInputSourceID) as? String ?? ""
    }

    var name: String {
        return getProperty(kTISPropertyLocalizedName) as? String ?? ""
    }

    var category: String {
        return getProperty(kTISPropertyInputSourceCategory) as? String ?? ""
    }

    var isSelectable: Bool {
        return getProperty(kTISPropertyInputSourceIsSelectCapable) as? Bool ?? false
    }

    var sourceLanguages: [String] {
        return getProperty(kTISPropertyInputSourceLanguages) as? [String] ?? []
    }

    var iconImageURL: URL? {
        return getProperty(kTISPropertyIconImageURL) as? URL
    }

    var iconRef: IconRef? {
        return OpaquePointer(TISGetInputSourceProperty(self, kTISPropertyIconRef)) as IconRef?
    }
}
