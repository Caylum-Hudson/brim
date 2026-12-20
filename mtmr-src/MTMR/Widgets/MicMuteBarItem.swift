//
//  MicMuteBarItem.swift
//  MTMR
//

import Cocoa
import CoreAudio

final class MicMuteBarItem: CustomButtonTouchBarItem {
    private static let pollInterval: TimeInterval = 2.0
    private static let mutedBackgroundColor = NSColor.systemRed.withAlphaComponent(0.75)

    private var pollTimer: Timer?
    private var lastKnownMuted: Bool?
    private var savedVolumeBeforeMute: Float32 = 1.0
    private var savedVolumeDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.toggleMute()
        })
        refreshState(force: true)
        startPolling()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func startPolling() {
        let timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            self?.refreshState(force: false)
        }
        timer.tolerance = 0.25
        pollTimer = timer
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
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else {
            return nil
        }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        guard status == noErr else {
            return nil
        }
        return muted != 0
    }

    private func setMuteProperty(deviceID: AudioObjectID, muted: Bool) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else {
            return false
        }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue else {
            return false
        }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value) == noErr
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
