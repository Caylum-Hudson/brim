//
//  MicMuteBarItem.swift
//  MTMR
//

import Cocoa
import CoreAudio

extension Notification.Name {
    static let brimMicMuteStateDidChange = Notification.Name("BrimMicMuteStateDidChange")
    static let brimMicMuteToggleRequested = Notification.Name("BrimMicMuteToggleRequested")
}

final class MicMuteBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let isMuted = lastKnownMuted == true
        readout.symbol = isMuted ? "mic.slash.fill" : "mic.fill"
        readout.name = isMuted ? "Muted" : "Mic On"
        readout.tint = isMuted ? .red : .accent
        readout.kind = .toggle(isOn: isMuted)
        readout.detail = isMuted ? "Click to unmute" : "Click to mute"
        return readout
    }

    private static let mutedBackgroundColor = NSColor.systemRed.withAlphaComponent(0.75)
    private static let listenerQueue = DispatchQueue(label: "nz.caylum.brim.micMute", qos: .utility)

    private var defaultInputListener: AudioObjectPropertyListenerBlock?
    private var observedDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var lastKnownMuted: Bool?
    private var savedVolumeBeforeMute: Float32 = 1.0
    private var savedVolumeDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var stateObserver: NSObjectProtocol?

    private static let sharedToggleLock = NSLock()
    private static var sharedSavedVolume: Float32 = 1.0
    private static var sharedSavedDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)

    /// Single-entry-point global mic toggle used by the opt-in ⌥⇧M hotkey so multiple
    /// widgets (MicMuteBarItem + NotchMeetingModeBarItem) never double-toggle CoreAudio.
    static func toggleSystemMicMute() {
        listenerQueue.async {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var deviceID = AudioObjectID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID) == noErr,
                  deviceID != AudioObjectID(kAudioObjectUnknown) else {
                DispatchQueue.main.async { NSSound.beep() }
                return
            }

            // Try hardware mute property first.
            for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
                var muteAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyMute,
                    mScope: kAudioDevicePropertyScopeInput,
                    mElement: element
                )
                guard AudioObjectHasProperty(deviceID, &muteAddr) else { continue }
                var muted: UInt32 = 0
                var muteSize = UInt32(MemoryLayout<UInt32>.size)
                guard AudioObjectGetPropertyData(deviceID, &muteAddr, 0, nil, &muteSize, &muted) == noErr else { continue }
                var settable: DarwinBoolean = false
                guard AudioObjectIsPropertySettable(deviceID, &muteAddr, &settable) == noErr, settable.boolValue else { continue }
                var next: UInt32 = (muted == 0) ? 1 : 0
                if AudioObjectSetPropertyData(deviceID, &muteAddr, 0, nil, muteSize, &next) == noErr {
                    let isNowMuted = (next != 0)
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: .brimMicMuteStateDidChange,
                            object: nil,
                            userInfo: ["muted": isNowMuted]
                        )
                    }
                    return
                }
            }

            // Fallback to input volume scalar.
            for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1] {
                var volAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyVolumeScalar,
                    mScope: kAudioDevicePropertyScopeInput,
                    mElement: element
                )
                guard AudioObjectHasProperty(deviceID, &volAddr) else { continue }
                var vol: Float32 = 0
                var volSize = UInt32(MemoryLayout<Float32>.size)
                guard AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &volSize, &vol) == noErr else { continue }
                var settable: DarwinBoolean = false
                guard AudioObjectIsPropertySettable(deviceID, &volAddr, &settable) == noErr, settable.boolValue else { continue }
                let nextVol: Float32
                let isNowMuted: Bool
                sharedToggleLock.lock()
                if vol > 0.001 {
                    sharedSavedVolume = vol
                    sharedSavedDeviceID = deviceID
                    nextVol = 0.0
                    isNowMuted = true
                } else {
                    nextVol = (sharedSavedDeviceID == deviceID && sharedSavedVolume > 0.001) ? sharedSavedVolume : 1.0
                    isNowMuted = false
                }
                sharedToggleLock.unlock()
                var mutableVol = nextVol
                if AudioObjectSetPropertyData(deviceID, &volAddr, 0, nil, volSize, &mutableVol) == noErr {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: .brimMicMuteStateDidChange,
                            object: nil,
                            userInfo: ["muted": isNowMuted]
                        )
                    }
                    return
                }
            }
            DispatchQueue.main.async { NSSound.beep() }
        }
    }

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.toggleMute()
        })
        stateObserver = NotificationCenter.default.addObserver(
            forName: .brimMicMuteStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, let muted = note.userInfo?["muted"] as? Bool else { return }
            self.applyVisualState(isMuted: muted, force: false)
        }
        refreshState(force: true)
        installAudioListeners()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let stateObserver {
            NotificationCenter.default.removeObserver(stateObserver)
        }
        removeAudioListeners()
    }

    private func installAudioListeners() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.rebindInputDeviceListeners()
            DispatchQueue.main.async { self?.refreshState(force: false) }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.listenerQueue, block) == noErr {
            defaultInputListener = block
        }
        rebindInputDeviceListeners()
    }

    private func rebindInputDeviceListeners() {
        removeDeviceListeners()
        guard let deviceID = defaultInputDeviceID() else { return }
        observedDeviceID = deviceID

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &muteAddr) {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                DispatchQueue.main.async { self?.refreshState(force: false) }
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, Self.listenerQueue, block) == noErr {
                muteListener = block
            }
        }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &volAddr) {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                DispatchQueue.main.async { self?.refreshState(force: false) }
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, Self.listenerQueue, block) == noErr {
                volumeListener = block
            }
        }
    }

    private func removeDeviceListeners() {
        let dev = observedDeviceID
        guard dev != AudioObjectID(kAudioObjectUnknown) else { return }
        if let block = muteListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.listenerQueue, block)
            muteListener = nil
        }
        if let block = volumeListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.listenerQueue, block)
            volumeListener = nil
        }
        observedDeviceID = AudioObjectID(kAudioObjectUnknown)
    }

    private func removeAudioListeners() {
        removeDeviceListeners()
        if let block = defaultInputListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.listenerQueue, block)
            defaultInputListener = nil
        }
    }

    private func toggleMute() {
        guard let deviceID = defaultInputDeviceID() else {
            NSSound.beep()
            return
        }

        if let muted = readMuteProperty(deviceID: deviceID),
           setMuteProperty(deviceID: deviceID, muted: !muted) {
            applyVisualState(isMuted: !muted, force: false)
            return
        }

        if let volume = readVolumeScalar(deviceID: deviceID) {
            if volume > 0.001 {
                savedVolumeBeforeMute = volume
                savedVolumeDeviceID = deviceID
                if setVolumeScalar(deviceID: deviceID, volume: 0.0) {
                    applyVisualState(isMuted: true, force: false)
                } else {
                    NSSound.beep()
                }
            } else {
                let restoreVolume = (savedVolumeDeviceID == deviceID && savedVolumeBeforeMute > 0.001)
                    ? savedVolumeBeforeMute
                    : 1.0
                if setVolumeScalar(deviceID: deviceID, volume: restoreVolume) {
                    applyVisualState(isMuted: false, force: false)
                } else {
                    NSSound.beep()
                }
            }
            return
        }

        NSSound.beep()
    }

    private func refreshState(force: Bool) {
        let isMuted = currentMuteState()
        applyVisualState(isMuted: isMuted, force: force)
    }

    private func currentMuteState() -> Bool {
        guard let deviceID = defaultInputDeviceID() else {
            return false
        }
        if let muted = readMuteProperty(deviceID: deviceID) {
            return muted
        }
        if let volume = readVolumeScalar(deviceID: deviceID) {
            if volume > 0.001 {
                savedVolumeBeforeMute = volume
                savedVolumeDeviceID = deviceID
            }
            return volume <= 0.001
        }
        return false
    }

    private func applyVisualState(isMuted: Bool, force: Bool) {
        guard force || lastKnownMuted != isMuted else { return }
        lastKnownMuted = isMuted

        let symbolName = isMuted ? "mic.slash.fill" : "mic.fill"
        let label = isMuted ? "Microphone muted" : "Microphone live"
        let fallback = NSImage(systemSymbolName: symbolName, accessibilityDescription: label)
        fallback?.size = NSSize(width: 20, height: 20)
        fallback?.isTemplate = true
        image = StudioControlStyle.image(isMuted ? "micMuted" : "micLive", fallback: fallback)
        backgroundColor = isMuted ? Self.mutedBackgroundColor : nil
        view.setAccessibilityLabel(label)
        view.toolTip = isMuted ? "Microphone is muted (tap to unmute)" : "Microphone is live (tap to mute)"

        NotificationCenter.default.post(
            name: .brimMicMuteStateDidChange,
            object: self,
            userInfo: ["muted": isMuted]
        )
    }

    // MARK: - CoreAudio Helpers

    private func defaultInputDeviceID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != AudioObjectID(kAudioObjectUnknown) else {
            return nil
        }
        return deviceID
    }

    private func readMuteProperty(deviceID: AudioObjectID) -> Bool? {
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr {
                return muted != 0
            }
        }
        return nil
    }

    private func setMuteProperty(deviceID: AudioObjectID, muted: Bool) -> Bool {
        var wroteAny = false
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue else {
                continue
            }
            var value: UInt32 = muted ? 1 : 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value) == noErr {
                wroteAny = true
                if element == kAudioObjectPropertyElementMain { break }
            }
        }
        return wroteAny
    }

    private func volumePropertyElement(deviceID: AudioObjectID) -> AudioObjectPropertyElement? {
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &address) {
                return element
            }
        }
        return nil
    }

    private func readVolumeScalar(deviceID: AudioObjectID) -> Float32? {
        guard let element = volumePropertyElement(deviceID: deviceID) else {
            return nil
        }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: element
        )
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
        guard status == noErr else {
            return nil
        }
        return volume
    }

    private func setVolumeScalar(deviceID: AudioObjectID, volume: Float32) -> Bool {
        var wroteAny = false
        let clamped = max(0.0, min(1.0, volume))
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue else {
                continue
            }
            var value = clamped
            let size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value) == noErr {
                wroteAny = true
                if element == kAudioObjectPropertyElementMain {
                    break
                }
            }
        }
        return wroteAny
    }
}
