import Cocoa
import CoreAudio

final class AudioOutputBarItem: CustomButtonTouchBarItem {
    private struct OutputDevice {
        let id: AudioDeviceID
        let name: String
        let transportType: UInt32
    }

    private static let audioQueue = DispatchQueue(label: "mtmr.audioOutput.query", qos: .utility)
    private var timer: Timer?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "Audio")
        isBordered = true

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.cycleOutputDevice()
        })

        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = 0.5

        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
    }

    @objc func refresh() {
        Self.audioQueue.async { [weak self] in
            let currentID = Self.defaultOutputDeviceID()
            let device = currentID.flatMap { id in Self.outputDevices().first(where: { $0.id == id }) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let device else {
                    self.image = Self.symbolImage(named: "speaker.slash.fill", description: "No audio output")
                    self.title = "No Audio"
                    self.view.setAccessibilityLabel("Audio Output: Unavailable")
                    self.view.toolTip = "No audio output device found"
                    return
                }
                let symbolName = Self.symbolName(for: device)
                let shortName = Self.conciseName(for: device.name)
                self.image = Self.symbolImage(named: symbolName, description: device.name)
                self.title = shortName
                self.view.setAccessibilityLabel("Audio Output: \(device.name)")
                self.view.toolTip = "Output: \(device.name) — tap to switch"
            }
        }
    }

    private func cycleOutputDevice() {
        Self.audioQueue.async { [weak self] in
            let devices = Self.outputDevices()
            guard devices.count > 1 else {
                self?.refresh()
                return
            }

            let currentID = Self.defaultOutputDeviceID()
            let nextIndex: Int
            if let currentID, let idx = devices.firstIndex(where: { $0.id == currentID }) {
                nextIndex = (idx + 1) % devices.count
            } else {
                nextIndex = 0
            }

            _ = Self.setDefaultOutputDevice(devices[nextIndex].id)
            self?.refresh()
        }
    }

    private static func symbolImage(named name: String, description: String) -> NSImage? {
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: description) else {
            return nil
        }
        img.isTemplate = true
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        return img.withSymbolConfiguration(config) ?? img
    }

    private static func symbolName(for device: OutputDevice) -> String {
        let lower = device.name.lowercased()
        if lower.contains("airpods") {
            return "airpodspro"
        }
        if device.transportType == kAudioDeviceTransportTypeBluetooth ||
            device.transportType == kAudioDeviceTransportTypeBluetoothLE ||
            lower.contains("headphone") ||
            lower.contains("buds") ||
            lower.contains("beats") {
            return "headphones"
        }
        if device.transportType == kAudioDeviceTransportTypeHDMI ||
            device.transportType == kAudioDeviceTransportTypeDisplayPort ||
            lower.contains("hdmi") ||
            lower.contains("display") ||
            lower.contains("monitor") {
            return "display"
        }
        return "speaker.wave.2.fill"
    }

    private static func conciseName(for rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Audio" }
        let lower = trimmed.lowercased()
        if lower.contains("airpods pro") {
            return "AirPods Pro"
        }
        if lower.contains("airpods max") {
            return "AirPods Max"
        }
        if lower.contains("airpods") {
            return "AirPods"
        }
        if (lower.contains("macbook") || lower.contains("built-in")) &&
            (lower.contains("speaker") || lower.contains("output")) {
            return "Speakers"
        }
        if trimmed.count > 12 {
            return String(trimmed.prefix(11)) + "…"
        }
        return trimmed
    }

    // MARK: - CoreAudio Helpers

    private static func outputDevices() -> [OutputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        let status = deviceIDs.withUnsafeMutableBufferPointer { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else { return kAudioHardwareUnspecifiedError }
            return AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &dataSize,
                baseAddress
            )
        }
        guard status == noErr else { return [] }

        return deviceIDs.compactMap { deviceID in
            guard outputChannelCount(for: deviceID) > 0,
                  let name = deviceName(for: deviceID) else {
                return nil
            }
            let transport = transportType(for: deviceID)
            return OutputDevice(id: deviceID, name: name, transportType: transport)
        }
    }

    private static func outputChannelCount(for deviceID: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return 0
        }

        let rawPointer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(dataSize),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPointer.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, rawPointer) == noErr else {
            return 0
        }

        let bufferList = rawPointer.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func deviceName(for deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var unmanagedName: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &unmanagedName) { pointer in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, pointer)
        }
        guard status == noErr, let cfName = unmanagedName?.takeRetainedValue() else {
            return nil
        }
        return cfName as String
    }

    private static func transportType(for deviceID: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var transport: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = withUnsafeMutablePointer(to: &transport) { pointer in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, pointer)
        }
        return status == noErr ? transport : 0
    }

    private static func defaultOutputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var deviceID: AudioDeviceID = 0
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &deviceID) { pointer in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &dataSize,
                pointer
            )
        }
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    @discardableResult
    private static func setDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var targetID = deviceID
        let dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &targetID) { pointer in
            AudioObjectSetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                dataSize,
                pointer
            )
        }
        return status == noErr
    }
}
