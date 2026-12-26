import Cocoa
import CoreAudio
import IOKit

final class AudioOutputBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.image = image
        readout.name = "Sound Out"
        readout.kind = title.isEmpty ? .action : .value(title)
        readout.detail = view.toolTip
        return readout
    }

    struct OutputDevice {
        let id: AudioDeviceID
        let name: String
        let transportType: UInt32
        let batterySummary: String?
        let batteryPercent: Int?
    }

    private static let lowBatteryThreshold = 20

    private static let audioQueue = DispatchQueue(label: "mtmr.audioOutput.query", qos: .utility)
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var devicesListListener: AudioObjectPropertyListenerBlock?
    private var openObserver: NSObjectProtocol?
    private var popover: NSPopover?
    private var pickerGeneration: UInt = 0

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
        pickerGeneration &+= 1
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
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
        pickerGeneration &+= 1
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil, (view.window as? StudioSimulator)?.isNotchOpen != false else { return }
        let gen = pickerGeneration
        NotchPopoverRegistry.shared.beginPendingPopover()

        Self.audioQueue.async {
            let currentID = Self.defaultOutputDeviceID()
            let devices = Self.outputDevices()
            DispatchQueue.main.async { [weak self] in
                defer { NotchPopoverRegistry.shared.endPendingPopover() }
                guard let self,
                      self.pickerGeneration == gen,
                      self.view.window != nil,
                      (self.view.window as? StudioSimulator)?.isNotchOpen != false else { return }
                if let existing = self.popover {
                    NotchPopoverRegistry.shared.unregister(existing)
                    existing.delegate = nil
                    existing.close()
                    self.popover = nil
                }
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
                NotchPopoverStyle.dress(pop)
                pop.behavior = .transient
                pop.animates = true
                pop.delegate = self
                pop.appearance = NSAppearance(named: .darkAqua)
                pop.contentViewController = vc
                self.popover = pop
                pop.show(relativeTo: self.view.bounds, of: self.view, preferredEdge: .minY)
                NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popover = nil
            }
        }
    }

    @objc func refresh() {
        guard BrimActivityGate.shared.isScreenAwake else { return }
        Self.audioQueue.async { [weak self] in
            let currentID = Self.defaultOutputDeviceID()
            let device = currentID.flatMap { id in Self.outputDevices().first(where: { $0.id == id }) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let device else {
                    self.image = Self.symbolImage(named: "speaker.slash.fill", description: "No audio output")
                    self.title = "No Audio"
                    self.backgroundColor = nil
                    self.view.setAccessibilityLabel("Sound Output: Unavailable")
                    self.view.toolTip = "No audio output device found"
                    return
                }
                let symbolName = Self.symbolName(for: device)
                let shortName = Self.conciseName(for: device.name)
                if let pct = device.batteryPercent, pct < Self.lowBatteryThreshold {
                    let alertColor: NSColor = pct <= 10 ? .systemRed : .systemOrange
                    self.image = Self.symbolImage(named: symbolName, description: device.name, tint: alertColor)
                    let label = "\(shortName) \(pct)%"
                    self.attributedTitle = NSAttributedString(
                        string: label,
                        attributes: [
                            .foregroundColor: alertColor,
                            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                        ]
                    )
                    self.backgroundColor = alertColor.withAlphaComponent(0.20)
                    self.view.toolTip = "Low battery: \(device.name) (\(pct)%). Click to switch."
                    self.view.setAccessibilityLabel("Sound Output: \(device.name), low battery \(pct) percent")
                } else {
                    self.image = Self.symbolImage(named: symbolName, description: device.name)
                    self.backgroundColor = nil
                    if let battery = device.batterySummary {
                        self.title = "\(shortName) \(battery)"
                        self.view.toolTip = "Output: \(device.name) (\(battery)). Click to switch."
                    } else {
                        self.title = shortName
                        self.view.toolTip = "Output: \(device.name). Click to switch."
                    }
                    self.view.setAccessibilityLabel("Sound Output: \(device.name)")
                }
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

    private static func symbolImage(named name: String, description: String, tint: NSColor? = nil) -> NSImage? {
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: description) else {
            return nil
        }
        var config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        if let tint {
            config = config.applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
            let styled = img.withSymbolConfiguration(config) ?? img
            styled.isTemplate = false
            return styled
        }
        img.isTemplate = true
        return img.withSymbolConfiguration(config) ?? img
    }

    static func symbolName(for device: OutputDevice) -> String {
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
            return OutputDevice(
                id: deviceID,
                name: name,
                transportType: transport,
                batterySummary: battery?.summary,
                batteryPercent: battery?.percent
            )
        }
    }

    /// Reads connected Bluetooth/AirPods battery percentages directly from IOKit HID registry (zero subprocesses, zero polling).
    private static func bluetoothBatteryMap() -> [(name: String, summary: String, percent: Int)] {
        var results: [(name: String, summary: String, percent: Int)] = []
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
                results.append((name: product, summary: "\(pct)%", percent: pct))
            } else if let left = dict["BatteryPercentLeft"] as? Int, let right = dict["BatteryPercentRight"] as? Int {
                let minPct = min(left, right)
                results.append((name: product, summary: "\(minPct)%", percent: minPct))
            }
        }
        return results
    }

    private static func matchBluetoothBattery(for deviceName: String, map: [(name: String, summary: String, percent: Int)]) -> (summary: String, percent: Int)? {
        let lower = deviceName.lowercased()
        if let exact = map.first(where: { $0.name.lowercased() == lower }) {
            return (exact.summary, exact.percent)
        }
        if let partial = map.first(where: {
            let n = $0.name.lowercased()
            return lower.contains(n) || n.contains(lower)
        }) {
            return (partial.summary, partial.percent)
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

private final class AudioFlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private final class AudioPassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class AudioCapsuleView: NSView {
    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2.0
    }
}

final class AudioOutputPickerViewController: NSViewController {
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
        let width: CGFloat = NotchPopoverStyle.compactWidth
        let inset: CGFloat = NotchPopoverStyle.contentInset
        let rowHeight: CGFloat = NotchPopoverStyle.sliderLine(NotchPopoverStyle.rowHeight)
        let rowSpacing: CGFloat = NotchPopoverStyle.rowGap(4)
        let maxListHeight = NotchPopoverStyle.listHeightLimit(268, chrome: NotchPopoverStyle.headerHeight + inset * 2)

        let headerSubtitle = devices.isEmpty ? nil : "\(devices.count) device\(devices.count == 1 ? "" : "s")"
        let header = NotchPopoverStyle.makeHeader(
            title: "Sound Output",
            subtitle: headerSubtitle,
            showsDivider: true
        )

        let contentHeight: CGFloat
        if devices.isEmpty {
            contentHeight = 96
        } else {
            let naturalListHeight = CGFloat(devices.count) * rowHeight + CGFloat(max(0, devices.count - 1)) * rowSpacing
            contentHeight = min(naturalListHeight, maxListHeight)
        }
        let totalHeight = NotchPopoverStyle.headerHeight + inset + contentHeight + inset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: totalHeight))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)
        root.addSubview(header)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])

        if devices.isEmpty {
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: "speaker.slash",
                title: "No output devices",
                subtitle: "Connect speakers or headphones."
            )
            root.addSubview(empty)
            NSLayoutConstraint.activate([
                empty.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
                empty.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
                empty.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
                empty.centerYAnchor.constraint(equalTo: root.centerYAnchor, constant: NotchPopoverStyle.headerHeight / 2),
            ])
        } else {
            let scrollView = NotchFadingScrollView()
            scrollView.drawsBackground = false
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            scrollView.scrollerStyle = .overlay
            scrollView.borderType = .noBorder
            scrollView.translatesAutoresizingMaskIntoConstraints = false

            let naturalListHeight = CGFloat(devices.count) * rowHeight + CGFloat(max(0, devices.count - 1)) * rowSpacing
            let innerWidth = width - inset * 2
            let docView = AudioFlippedDocumentView(frame: NSRect(x: 0, y: 0, width: innerWidth, height: naturalListHeight))

            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = rowSpacing
            stack.translatesAutoresizingMaskIntoConstraints = false
            docView.addSubview(stack)

            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: docView.topAnchor),
                stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            ])

            for (idx, device) in devices.enumerated() {
                let row = makeDeviceRow(device: device, index: idx, rowHeight: rowHeight)
                stack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }

            scrollView.documentView = docView
            root.addSubview(scrollView)

            NSLayoutConstraint.activate([
                scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
                scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
                scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
                scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
                scrollView.heightAnchor.constraint(equalToConstant: contentHeight),
            ])
        }

        preferredContentSize = NSSize(width: width, height: totalHeight)
        view = root
    }

    private func makeDeviceRow(device: AudioOutputBarItem.OutputDevice, index: Int, rowHeight: CGFloat) -> NSView {
        let isActive = device.id == activeID
        let pct = device.batteryPercent
        let isLowBattery = (pct ?? 100) < 20

        let btn = FirstMouseButton(title: "", target: self, action: #selector(handlePick(_:)))
        btn.tag = index
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = NotchPopoverStyle.controlRadius
        btn.layer?.cornerCurve = .continuous
        btn.layer?.masksToBounds = true
        // On glass the white disc says which one it is; a highlight is for the pointer.
        let lit = isActive && !NotchGlass.isOn
        btn.layer?.borderWidth = lit ? 1.0 : 0
        btn.restingBackgroundColor = lit ? NotchPopoverStyle.selectedFill : .clear
        btn.hoverBackgroundColor = lit ? NotchPopoverStyle.accent.withAlphaComponent(0.28) : NotchPopoverStyle.surfaceHoverFill
        btn.pressedBackgroundColor = lit ? NotchPopoverStyle.accent.withAlphaComponent(0.34) : NSColor(white: 1.0, alpha: 0.18)
        btn.restingBorderColor = lit ? NotchPopoverStyle.selectedStroke : .clear
        btn.hoverBorderColor = lit ? NotchPopoverStyle.outline(NotchPopoverStyle.accent) : .clear
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
        btn.setAccessibilityLabel(isActive ? "\(device.name), selected" : device.name)

        let overlay = AudioPassthroughView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        btn.addSubview(overlay)

        // Fixed-width checkmark column
        let checkView = NSImageView()
        if let checkImg = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            let styled = checkImg.withSymbolConfiguration(cfg) ?? checkImg
            styled.isTemplate = true
            checkView.image = styled
        }
        checkView.contentTintColor = NotchPopoverStyle.accent
        checkView.isHidden = !isActive
        checkView.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: AudioOutputBarItem.symbolName(for: device), accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            let styled = sym.withSymbolConfiguration(cfg) ?? sym
            styled.isTemplate = true
            iconView.image = styled
        }
        iconView.contentTintColor = isActive ? NotchPopoverStyle.accent : NotchPopoverStyle.secondaryText
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: device.name)
        nameLabel.font = isActive ? NotchPopoverStyle.bodyMediumFont : NotchPopoverStyle.bodyFont
        nameLabel.textColor = NotchPopoverStyle.primaryText
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        overlay.addSubview(checkView)
        overlay.addSubview(iconView)
        overlay.addSubview(nameLabel)

        // As Control Center's Sound panel: a round disc before each device, and no check mark.
        if NotchGlass.isOn {
            checkView.isHidden = true
            iconView.image = NotchPopoverStyle.disc(AudioOutputBarItem.symbolName(for: device), chosen: isActive)
            iconView.contentTintColor = nil
            nameLabel.font = NotchPopoverStyle.bodyFont
        }
        NSLayoutConstraint.activate(NotchGlass.isOn ? [
            iconView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: NotchPopoverStyle.bareInset),
            iconView.widthAnchor.constraint(equalToConstant: 26),
            iconView.heightAnchor.constraint(equalToConstant: 26),
        ] : [
            iconView.leadingAnchor.constraint(equalTo: checkView.trailingAnchor, constant: 6),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
        ])
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: btn.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: btn.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: btn.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: btn.bottomAnchor),

            checkView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 8),
            checkView.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            checkView.widthAnchor.constraint(equalToConstant: 14),
            checkView.heightAnchor.constraint(equalToConstant: 14),

            iconView.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameLabel.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])

        if let battery = device.batterySummary {
            if isLowBattery {
                let alertColor: NSColor = (pct ?? 100) <= 10 ? .systemRed : .systemOrange
                let pill = AudioCapsuleView()
                pill.wantsLayer = true
                pill.layer?.backgroundColor = alertColor.withAlphaComponent(NotchGlass.isOn ? 0 : 0.20).cgColor
                pill.layer?.borderWidth = NotchPopoverStyle.separatorHeight
                pill.layer?.borderColor = NotchPopoverStyle.outline(alertColor.withAlphaComponent(0.42)).cgColor
                pill.translatesAutoresizingMaskIntoConstraints = false

                let label = NSTextField(labelWithString: "\(battery) Low")
                label.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: NotchPopoverStyle.weight(.semibold, glass: .medium))
                NotchPopoverStyle.warn(label, label.stringValue, alertColor)
                label.translatesAutoresizingMaskIntoConstraints = false
                pill.addSubview(label)
                overlay.addSubview(pill)

                NSLayoutConstraint.activate([
                    nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: pill.leadingAnchor, constant: -8),

                    pill.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -8),
                    pill.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
                    label.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 6),
                    label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
                    label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 2),
                    label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -2),
                ])
            } else {
                let batLabel = NSTextField(labelWithString: battery)
                batLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                batLabel.textColor = NotchPopoverStyle.secondaryText
                batLabel.alignment = .right
                batLabel.setContentHuggingPriority(.required, for: .horizontal)
                batLabel.translatesAutoresizingMaskIntoConstraints = false
                overlay.addSubview(batLabel)

                NSLayoutConstraint.activate([
                    nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: batLabel.leadingAnchor, constant: -8),

                    batLabel.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -10),
                    batLabel.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
                ])
            }
        } else {
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -10).isActive = true
        }

        return btn
    }

    @objc private func handlePick(_ sender: NSButton) {
        guard devices.indices.contains(sender.tag) else { return }
        onSelect(devices[sender.tag].id)
    }
}

#if STUDIO_SELF_TEST
extension AudioOutputBarItem {
    static func auditPopover() -> NSViewController {
        AudioOutputPickerViewController(devices: [
            .init(id: 1, name: "MacBook Pro Speakers", transportType: kAudioDeviceTransportTypeBuiltIn, batterySummary: nil, batteryPercent: nil),
            .init(id: 2, name: "Headphones", transportType: kAudioDeviceTransportTypeBluetooth, batterySummary: "80%", batteryPercent: 80)
        ], activeID: 1, onSelect: { _ in })
    }
}
#endif
