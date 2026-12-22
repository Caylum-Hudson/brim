import Cocoa
import CoreAudio
import IOKit

final class AudioOutputBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    struct OutputDevice {
        let id: AudioDeviceID
        let name: String
        let transportType: UInt32
        let batterySummary: String?
    }

    private static let audioQueue = DispatchQueue(label: "mtmr.audioOutput.query", qos: .utility)
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var devicesListListener: AudioObjectPropertyListenerBlock?
    private var openObserver: NSObjectProtocol?
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "Audio")
        isBordered = true

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.handleTap()
        })

        installCoreAudioListeners()
        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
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
        popover?.delegate = nil
        popover?.close()
        removeCoreAudioListeners()
        if let openObserver {
            NotificationCenter.default.removeObserver(openObserver)
            self.openObserver = nil
        }
    }

    private func installCoreAudioListeners() {
        var defaultAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refresh()
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddr, Self.audioQueue, defaultBlock) == noErr {
            defaultDeviceListener = defaultBlock
        }

        var devicesAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refresh()
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddr, Self.audioQueue, devicesBlock) == noErr {
            devicesListListener = devicesBlock
        }
    }

    private func removeCoreAudioListeners() {
        if let block = defaultDeviceListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.audioQueue, block)
            defaultDeviceListener = nil
        }
        if let block = devicesListListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.audioQueue, block)
            devicesListListener = nil
        }
    }

    private func handleTap() {
        if view.window != nil {
            togglePopover()
        } else {
            cycleOutputDevice()
        }
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        Self.audioQueue.async { [weak self] in
            let currentID = Self.defaultOutputDeviceID()
            let devices = Self.outputDevices()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.view.window != nil else { return }
                let vc = AudioOutputPickerViewController(
                    devices: devices,
                    activeID: currentID,
                    onSelect: { [weak self] deviceID in
                        Self.audioQueue.async {
                            _ = Self.setDefaultOutputDevice(deviceID)
                            self?.refresh()
                        }
                        self?.popover?.performClose(nil)
                    }
                )
                let pop = NSPopover()
                pop.behavior = .transient
                pop.animates = true
                pop.delegate = self
                pop.appearance = NSAppearance(named: .darkAqua)
                pop.contentViewController = vc
                self.popover = pop
                pop.show(relativeTo: self.view.bounds, of: self.view, preferredEdge: .minY)
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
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
                if let battery = device.batterySummary {
                    self.title = "\(shortName) \(battery)"
                    self.view.toolTip = "Output: \(device.name) (\(battery)) — click to choose device"
                } else {
                    self.title = shortName
                    self.view.toolTip = "Output: \(device.name) — click to choose device"
                }
                self.view.setAccessibilityLabel("Audio Output: \(device.name)")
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

        let btBatteries = bluetoothBatteryMap()
        return deviceIDs.compactMap { deviceID in
            guard outputChannelCount(for: deviceID) > 0,
                  let name = deviceName(for: deviceID) else {
                return nil
            }
            let transport = transportType(for: deviceID)
            let isBT = transport == kAudioDeviceTransportTypeBluetooth
                || transport == kAudioDeviceTransportTypeBluetoothLE
                || name.lowercased().contains("airpods")
            let battery = isBT ? matchBluetoothBattery(for: name, map: btBatteries) : nil
            return OutputDevice(id: deviceID, name: name, transportType: transport, batterySummary: battery)
        }
    }

    /// Reads connected Bluetooth/AirPods battery percentages directly from IOKit HID registry (zero subprocesses, zero polling).
    private static func bluetoothBatteryMap() -> [(name: String, summary: String)] {
        var results: [(name: String, summary: String)] = []
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService") else { return results }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return results
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
            guard let product = dict["Product"] as? String, !product.isEmpty else { continue }
            if let pct = dict["BatteryPercent"] as? Int, (0...100).contains(pct) {
                results.append((name: product, summary: "\(pct)%"))
            } else if let left = dict["BatteryPercentLeft"] as? Int, let right = dict["BatteryPercentRight"] as? Int {
                let minPct = min(left, right)
                results.append((name: product, summary: "\(minPct)%"))
            }
        }
        return results
    }

    private static func matchBluetoothBattery(for deviceName: String, map: [(name: String, summary: String)]) -> String? {
        let lower = deviceName.lowercased()
        if let exact = map.first(where: { $0.name.lowercased() == lower }) { return exact.summary }
        if let partial = map.first(where: {
            let n = $0.name.lowercased()
            return lower.contains(n) || n.contains(lower)
        }) {
            return partial.summary
        }
        return nil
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

private final class AudioOutputPickerViewController: NSViewController {
    private let devices: [AudioOutputBarItem.OutputDevice]
    private let activeID: AudioDeviceID?
    private let onSelect: (AudioDeviceID) -> Void

    init(devices: [AudioOutputBarItem.OutputDevice], activeID: AudioDeviceID?, onSelect: @escaping (AudioDeviceID) -> Void) {
        self.devices = devices
        self.activeID = activeID
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = 276
        let height: CGFloat = max(84, CGFloat(devices.count) * 32 + 48)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let header = NSTextField(labelWithString: "Sound Output")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -10),
        ])

        if devices.isEmpty {
            let empty = NSTextField(labelWithString: "No output devices available.")
            empty.font = NSFont.systemFont(ofSize: 11.5)
            empty.textColor = NSColor(white: 1.0, alpha: 0.5)
            stack.addArrangedSubview(empty)
        } else {
            for (idx, device) in devices.enumerated() {
                let isActive = device.id == activeID
                let prefix = isActive ? "✓ " : "   "
                let suffix = device.batterySummary.map { " · \($0)" } ?? ""
                let btn = FirstMouseButton(title: "\(prefix)\(device.name)\(suffix)", target: self, action: #selector(handlePick(_:)))
                btn.tag = idx
                btn.bezelStyle = .rounded
                btn.alignment = .left
                btn.lineBreakMode = .byTruncatingTail
                btn.font = NSFont.systemFont(ofSize: 11.5, weight: isActive ? .semibold : .regular)
                btn.contentTintColor = isActive ? NotchPalette.current.rim : NSColor(white: 1.0, alpha: 0.9)
                btn.translatesAutoresizingMaskIntoConstraints = false
                btn.heightAnchor.constraint(equalToConstant: 28).isActive = true
                stack.addArrangedSubview(btn)
                btn.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        view = root
    }

    @objc private func handlePick(_ sender: NSButton) {
        guard devices.indices.contains(sender.tag) else { return }
        onSelect(devices[sender.tag].id)
    }
}
