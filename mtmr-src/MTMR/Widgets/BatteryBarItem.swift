//
//  BatteryBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 18/04/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import Foundation
import IOKit
import IOKit.ps

class BatteryBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let level = batteryInfo.current
        let isPowered = batteryInfo.ACPower == "AC Power"
        readout.symbol = isPowered && level < 100 ? "battery.100.bolt"
            : level > 87 ? "battery.100" : level > 62 ? "battery.75" : level > 37 ? "battery.50" : level > 12 ? "battery.25" : "battery.0"
        if !isPowered, level <= 20 { readout.tint = level <= 10 ? .red : .amber }
        readout.kind = .gauge(value: "\(level)", progress: Double(level) / 100)
        let minutes = isPowered ? batteryInfo.timeToFull : batteryInfo.timeToEmpty
        readout.note = isPowered ? (level >= 100 ? "Charged" : "Plugged in") : "On battery"
        if minutes > 0 {
            let time = String(format: "%d:%02d", minutes / 60, minutes % 60)
            readout.note = isPowered ? "Full in \(time)" : "\(time) left"
            readout.detail = isPowered ? "\(level)%, full in \(time)" : "\(level)%, \(time) left"
        } else {
            readout.detail = isPowered ? "\(level)%, plugged in" : "\(level)%"
        }
        return readout
    }

    private let batteryInfo = BatteryInfo()
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: " ")
        view.toolTip = "Battery & Power Inspector — click for live wattage, health, cycles & temperature"

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        batteryInfo.start { [weak self] in
            self?.refresh()
        }
        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        attributedTitle = batteryInfo.formattedInfo()
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window is StudioSimulator else { return }

        let snapshot = BatteryInspectorReader.readSnapshot(from: batteryInfo)
        let vc = BatteryInspectorPopoverViewController(snapshot: snapshot) { [weak self] in
            guard let self else { return BatteryInspectorReader.readSnapshot(from: BatteryInfo()) }
            self.refresh()
            return BatteryInspectorReader.readSnapshot(from: self.batteryInfo)
        }
        let pop = NSPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        vc.hostPopover = pop
        popover = pop
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
    }

    func popoverDidClose(_ notification: Notification) {
        let closed = notification.object as? NSPopover
        if let closed {
            NotchPopoverRegistry.shared.unregister(closed)
        }
        if closed == nil || closed === popover {
            popover = nil
        }
    }

    deinit {
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        batteryInfo.stop()
    }
}

struct BatteryInspectorSnapshot {
    let hasBattery: Bool
    let percent: Int
    let isACPower: Bool
    let isCharging: Bool
    let isCharged: Bool
    let timeRemainingText: String
    let wattage: Double?
    let adapterWatts: Int?
    let healthPercent: Double?
    let maxCapacityMah: Int?
    let designCapacityMah: Int?
    let cycleCount: Int?
    let temperatureCelsius: Double?
}

enum BatteryInspectorReader {
    static func readSnapshot(from info: BatteryInfo) -> BatteryInspectorSnapshot {
        info.getPSInfo()
        let isACPower = info.ACPower == "AC Power"
        let timeStr: String
        if isACPower {
            if info.isCharged || info.current >= 100 {
                timeStr = "Fully Charged"
            } else if info.timeToFull > 0 {
                timeStr = String(format: "%d:%02d to full", info.timeToFull / 60, info.timeToFull % 60)
            } else {
                timeStr = info.isCharging ? "Charging" : "On AC Power"
            }
        } else if info.timeToEmpty > 0 {
            timeStr = String(format: "%d:%02d remaining", info.timeToEmpty / 60, info.timeToEmpty % 60)
        } else {
            timeStr = "On Battery"
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else {
            return BatteryInspectorSnapshot(
                hasBattery: false,
                percent: info.current,
                isACPower: isACPower,
                isCharging: info.isCharging,
                isCharged: info.isCharged,
                timeRemainingText: timeStr,
                wattage: nil,
                adapterWatts: nil,
                healthPercent: nil,
                maxCapacityMah: nil,
                designCapacityMah: nil,
                cycleCount: nil,
                temperatureCelsius: nil
            )
        }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0)
        let dict = (status == kIOReturnSuccess ? (propsRef?.takeRetainedValue() as? [String: Any]) : nil) ?? [:]

        // Voltage (mV) * signed Amperage (mA) / 1_000_000 = Watts
        let voltageMV = unsignedDouble(dict["Voltage"])
        let amperageMA = signedInt64(dict["InstantAmperage"]) ?? signedInt64(dict["Amperage"])
        let wattage: Double?
        if let v = voltageMV, v > 0, let a = amperageMA {
            let rawWatts = (v * Double(a)) / 1_000_000.0
            wattage = abs(rawWatts) < 0.05 ? 0.0 : rawWatts
        } else {
            wattage = nil
        }

        var adapterWatts: Int?
        if isACPower, let adapter = dict["AdapterDetails"] as? [String: Any],
           let w = (adapter["Watts"] as? NSNumber)?.intValue, w > 0 {
            adapterWatts = w
        }

        // Health %: prefer NominalChargeCapacity / AppleRawMaxCapacity over MaxCapacity (which is often 0..100 on Apple Silicon)
        let designCap = unsignedDouble(dict["DesignCapacity"])
        let rawMaxCap = unsignedDouble(dict["NominalChargeCapacity"])
            ?? unsignedDouble(dict["AppleRawMaxCapacity"])
            ?? {
                guard let m = unsignedDouble(dict["MaxCapacity"]), m > 100 else { return nil }
                return m
            }()
        let healthPct: Double?
        if let design = designCap, design > 0, let maxC = rawMaxCap, maxC > 0 {
            healthPct = min(100.0, max(0.0, (maxC / design) * 100.0))
        } else {
            healthPct = nil
        }

        let cycleCount = (dict["CycleCount"] as? NSNumber)?.intValue

        var tempC: Double?
        if let rawTemp = (dict["Temperature"] as? NSNumber)?.doubleValue, rawTemp > 0 {
            // AppleSmartBattery reports centi-Celsius (0...9000 -> 0...90 °C) or centi-Kelvin (> 20000).
            let candidateC = rawTemp > 20000.0 ? (rawTemp / 100.0 - 273.15) : (rawTemp / 100.0)
            if (0.0...90.0).contains(candidateC) {
                tempC = candidateC
            }
        }

        return BatteryInspectorSnapshot(
            hasBattery: true,
            percent: info.current,
            isACPower: isACPower,
            isCharging: info.isCharging,
            isCharged: info.isCharged,
            timeRemainingText: timeStr,
            wattage: wattage,
            adapterWatts: adapterWatts,
            healthPercent: healthPct,
            maxCapacityMah: rawMaxCap.map { Int($0.rounded()) },
            designCapacityMah: designCap.map { Int($0.rounded()) },
            cycleCount: cycleCount,
            temperatureCelsius: tempC
        )
    }

    /// Safely decodes signed two's-complement IOKit values (e.g. negative InstantAmperage stored unsigned).
    private static func signedInt64(_ raw: Any?) -> Int64? {
        guard let num = raw as? NSNumber else { return nil }
        let type = String(cString: num.objCType)
        switch type {
        case "Q":
            return Int64(bitPattern: num.uint64Value)
        case "I":
            return Int64(Int32(bitPattern: num.uint32Value))
        case "L":
            return MemoryLayout<CUnsignedLong>.size == 4
                ? Int64(Int32(bitPattern: num.uint32Value))
                : Int64(bitPattern: num.uint64Value)
        case "S":
            return Int64(Int16(bitPattern: num.uint16Value))
        case "C":
            return Int64(Int8(bitPattern: num.uint8Value))
        default:
            return num.int64Value
        }
    }

    private static func unsignedDouble(_ raw: Any?) -> Double? {
        guard let num = raw as? NSNumber else { return nil }
        let val = num.doubleValue
        return val > 0 ? val : nil
    }
}

final class BatteryInspectorPopoverViewController: NSViewController {
    private var snapshot: BatteryInspectorSnapshot
    private let onRefresh: () -> BatteryInspectorSnapshot
    private let stack = NSStackView()
    private var showMore: NotchShowMore?
    weak var hostPopover: NSPopover?

    init(snapshot: BatteryInspectorSnapshot, onRefresh: @escaping () -> BatteryInspectorSnapshot) {
        self.snapshot = snapshot
        self.onRefresh = onRefresh
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 268, height: 110))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = NotchPopoverStyle.rowGap(6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // On glass it has the header every pop-up has, with Refresh as a small round button.
        if NotchGlass.isOn {
            let refresh = NotchPopoverStyle.makeActionButton(title: "", symbolName: "arrow.clockwise", style: .compact,
                                                             target: self, action: #selector(handleRefresh))
            refresh.horizontalPadding = 0
            refresh.widthAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true
            refresh.toolTip = "Re-read live power telemetry from IOKit"
            refresh.setAccessibilityLabel("Refresh")
            let header = NotchPopoverStyle.makeHeader(title: "Battery & Power", trailingViews: [refresh], showsDivider: true)
            root.addSubview(header)
            root.addSubview(stack)
            let inset = NotchPopoverStyle.contentInset
            NSLayoutConstraint.activate([
                header.topAnchor.constraint(equalTo: root.topAnchor),
                header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing),
                stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
                stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
                stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
            ])
            view = root
            rebuildRows()
            return
        }

        let header = NSTextField(labelWithString: "Battery & Power")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        let refreshBtn = FirstMouseButton(title: "Refresh", target: self, action: #selector(handleRefresh))
        refreshBtn.bezelStyle = .inline
        refreshBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        refreshBtn.contentTintColor = NotchPalette.current.rim
        refreshBtn.toolTip = "Re-read live power telemetry from IOKit"
        refreshBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(refreshBtn)

        root.addSubview(stack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            refreshBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            refreshBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
        ])

        view = root
        rebuildRows()
    }

    private func rebuildRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        showMore = nil

        let footer = NSTextField(labelWithString: NotchGlass.isOn ? "Updates when opened" : "On-demand IOKit read · 0% idle CPU")
        footer.font = NotchGlass.isOn ? NotchPopoverStyle.secondaryFont : NSFont.systemFont(ofSize: 9.5, weight: .regular)
        footer.textColor = NotchGlass.isOn ? NotchPopoverStyle.mutedHintText : NSColor(white: 1.0, alpha: 0.40)
        // On glass, in from the list's edge to where the other words start.
        var foot: NSView = footer
        if NotchGlass.isOn {
            let indented = NSStackView(views: [footer])
            indented.edgeInsets.left = NotchPopoverStyle.bareInset
            foot = indented
        }

        guard snapshot.hasBattery else {
            let empty = NSTextField(labelWithString: "No internal battery detected")
            empty.font = NSFont.systemFont(ofSize: 11.5, weight: NotchPopoverStyle.weight(.medium))
            empty.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NSColor(white: 1.0, alpha: 0.65)
            var note: NSView = empty
            if NotchGlass.isOn {
                // On the same margin as the rest, the footer a little under it.
                let indented = NSStackView(views: [empty])
                indented.edgeInsets.left = NotchPopoverStyle.bareInset
                note = indented
            }
            stack.addArrangedSubview(note)
            if NotchGlass.isOn { stack.setCustomSpacing(6, after: note) }
            stack.addArrangedSubview(foot)
            fit()
            return
        }

        let accent = NotchPalette.current.rim
        let chargeValue = "\(snapshot.percent)% · \(snapshot.timeRemainingText)"
        // On glass: the number, then what it is doing, with no sign or brackets.
        func power(_ watts: String, _ doing: String) -> String {
            NotchGlass.isOn ? "\(watts.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))) · \(doing)" : "\(watts) (\(doing))"
        }
        let chargeColor: NSColor = (snapshot.percent <= 15 && !snapshot.isACPower) ? NotchPopoverStyle.state(.systemRed, dot: true) : .white
        addRow(label: "Charge", value: chargeValue, valueColor: chargeColor)

        if let rawWatts = snapshot.wattage {
            let watts = abs(rawWatts) < 0.05 ? 0.0 : rawWatts
            let powerText: String
            let powerColor: NSColor
            if snapshot.isCharged && snapshot.isACPower && abs(watts) < 0.3 {
                powerText = power("0.0 W", "Full")
                powerColor = accent
            } else if watts >= 0.05 || (snapshot.isCharging && watts >= 0) {
                powerText = power(String(format: "+%.1f W", abs(watts)), "Charging")
                powerColor = NotchGlass.isOn ? .white : .systemGreen
            } else if watts <= -0.05 {
                powerText = power(String(format: "-%.1f W", abs(watts)), "Discharging")
                powerColor = NotchGlass.isOn ? .white : .systemOrange
            } else {
                powerText = power("0.0 W", snapshot.isACPower ? "AC Power" : "Idle")
                powerColor = NSColor(white: 1.0, alpha: 0.85)
            }
            addRow(label: "Power", value: powerText, valueColor: powerColor)
        } else {
            addRow(label: "Power", value: snapshot.isACPower ? "AC Power" : "Battery", valueColor: NSColor(white: 1.0, alpha: 0.8))
        }

        if let adapterWatts = snapshot.adapterWatts {
            addRow(label: "Adapter", value: "\(adapterWatts) W connected", valueColor: accent)
        }

        // Wear, cycles and temperature, unless one of them is worth a warning.
        let details = NSStackView()
        details.orientation = .vertical
        details.alignment = .leading
        details.spacing = NotchPopoverStyle.rowGap(6)
        // Open, the last line keeps the usual room under it.
        if NotchGlass.isOn { details.edgeInsets.bottom = NotchPopoverStyle.bottomRoom - NotchPopoverStyle.contentInset }
        let needsAttention = (snapshot.healthPercent ?? 100) < 70 || (snapshot.temperatureCelsius ?? 0) >= 42

        if let health = snapshot.healthPercent {
            let healthText: String
            if let maxMah = snapshot.maxCapacityMah, let desMah = snapshot.designCapacityMah {
                healthText = String(format: "%.0f%% (%d / %d mAh)", health, maxMah, desMah)
            } else {
                healthText = String(format: "%.0f%%", health)
            }
            // On glass only a worn battery is colored.
            let healthColor: NSColor = health >= 85 ? NotchGlass.isOn ? .white : .systemGreen : NotchPopoverStyle.state(health >= 70 ? .systemYellow : .systemOrange, dot: true)
            addRow(label: "Health", value: healthText, valueColor: healthColor, to: details)
        } else {
            addRow(label: "Health", value: "Unavailable", valueColor: NSColor(white: 1.0, alpha: 0.5), to: details)
        }

        if let cycles = snapshot.cycleCount {
            addRow(label: "Cycles", value: "\(cycles)", valueColor: NSColor(white: 1.0, alpha: 0.9), to: details)
        }

        if let tempC = snapshot.temperatureCelsius {
            let tempColor: NSColor = tempC >= 42 ? NotchPopoverStyle.state(.systemOrange, dot: true) : NSColor(white: 1.0, alpha: 0.9)
            addRow(label: "Temp", value: String(format: "%.1f °C", tempC), valueColor: tempColor, to: details)
        }

        // The footer is not another row.
        if NotchGlass.isOn, let last = details.arrangedSubviews.last { details.setCustomSpacing(6, after: last) }
        details.addArrangedSubview(foot)
        let showMore = NotchShowMore(key: "battery", content: details, needsAttention: needsAttention)
        showMore.onToggle = { [weak self] in self?.fit() }
        stack.addArrangedSubview(showMore)
        showMore.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        self.showMore = showMore
        fit()
    }

    private func fit() {
        view.layoutSubtreeIfNeeded()
        // The rows alone: once a size is set, the root view's fitting size no longer shrinks.
        let header = view.subviews.compactMap { $0 as? NSTextField }.first?.fittingSize.height ?? 15
        let height = NotchGlass.isOn
            ? NotchPopoverStyle.headerHeight + NotchPopoverStyle.sectionSpacing + stack.fittingSize.height + NotchPopoverStyle.contentInset
            : 10 + header + 10 + stack.fittingSize.height + 8
        NotchPopoverStyle.resize(self, popover: hostPopover, to: NSSize(width: 268, height: ceil(height)))
    }

    private func addRow(label: String, value: String, valueColor: NSColor, to list: NSStackView? = nil) {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true
        row.layer?.cornerRadius = 6
        row.layer?.backgroundColor = NSColor(white: 1.0, alpha: NotchGlass.isOn ? 0 : 0.055).cgColor
        row.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.line(24)).isActive = true

        let keyLabel = NSTextField(labelWithString: label)
        keyLabel.font = NotchGlass.isOn ? NotchPopoverStyle.bodyFont : NSFont.systemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.primaryText : NSColor(white: 1.0, alpha: 0.56)
        keyLabel.translatesAutoresizingMaskIntoConstraints = false

        let valLabel = NSTextField(labelWithString: value)
        valLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NotchGlass.isOn ? 12 : 11, weight: NotchPopoverStyle.weight(.semibold))
        // In glass a value stands back from its name, unless its color is a warning.
        let isPlain = NotchGlass.isOn && (valueColor == NotchPopoverStyle.accent
            || valueColor.type == .componentBased && valueColor.colorSpace.colorSpaceModel == .gray)
        valLabel.textColor = isPlain ? NotchPopoverStyle.secondaryText : valueColor
        valLabel.alignment = .right
        valLabel.lineBreakMode = .byTruncatingTail
        if NotchGlass.isOn, !isPlain { NotchPopoverStyle.warn(valLabel, value, valueColor) }
        valLabel.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(keyLabel)
        row.addSubview(valLabel)
        NSLayoutConstraint.activate([
            keyLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            keyLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            valLabel.leadingAnchor.constraint(greaterThanOrEqualTo: keyLabel.trailingAnchor, constant: 8),
            valLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
            valLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        let list = list ?? stack
        list.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
    }

    @objc private func handleRefresh() {
        snapshot = onRefresh()
        rebuildRows()
    }
}

class BatteryInfo: NSObject {
    var current: Int = 0
    var timeToEmpty: Int = 0
    var timeToFull: Int = 0
    var isCharged: Bool = false
    var isCharging: Bool = false
    var ACPower: String = ""
    var timeRemaining: String = ""
    var notifyBlock: () -> Void = {}
    var loop: CFRunLoopSource?
    private var sourceRunLoop: CFRunLoop?
    private var retainedSelfContext: UnsafeMutableRawPointer?

    func start(notifyBlock: @escaping () -> Void) {
        self.notifyBlock = notifyBlock
        guard retainedSelfContext == nil else { return }
        let opaque = Unmanaged.passRetained(self).toOpaque()
        let context = UnsafeMutableRawPointer(opaque)
        retainedSelfContext = context
        let runLoop = CFRunLoopGetCurrent()
        sourceRunLoop = runLoop
        loop = IOPSNotificationCreateRunLoopSource({ context in
            guard let ctx = context else {
                return
            }

            let watcher = Unmanaged<BatteryInfo>.fromOpaque(ctx).takeUnretainedValue()
            watcher.notifyBlock()
        }, context).takeRetainedValue() as CFRunLoopSource
        CFRunLoopAddSource(runLoop, loop, CFRunLoopMode.defaultMode)
    }

    func stop() {
        notifyBlock = {}
        if let loop {
            CFRunLoopSourceInvalidate(loop)
            if let sourceRunLoop {
                CFRunLoopRemoveSource(sourceRunLoop, loop, CFRunLoopMode.defaultMode)
            }
            self.loop = nil
            sourceRunLoop = nil
        }
        if let retainedSelfContext {
            Unmanaged<BatteryInfo>.fromOpaque(retainedSelfContext).release()
            self.retainedSelfContext = nil
        }
    }

    func getPSInfo() {
        let psInfo = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let psList = IOPSCopyPowerSourcesList(psInfo).takeRetainedValue() as [CFTypeRef]

        for ps in psList {
            if let psDesc = IOPSGetPowerSourceDescription(psInfo, ps).takeUnretainedValue() as? [String: Any] {
                guard psDesc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                if let current = psDesc[kIOPSCurrentCapacityKey] as? Int {
                    self.current = current
                }

                if let timeToEmpty = psDesc[kIOPSTimeToEmptyKey] as? Int {
                    self.timeToEmpty = timeToEmpty
                }

                if let timeToFull = psDesc[kIOPSTimeToFullChargeKey] as? Int {
                    self.timeToFull = timeToFull
                }

                if let isCharged = psDesc[kIOPSIsChargedKey] as? Bool {
                    self.isCharged = isCharged
                }

                if let isCharging = psDesc[kIOPSIsChargingKey] as? Bool {
                    self.isCharging = isCharging
                }

                if let ACPower = psDesc[kIOPSPowerSourceStateKey] as? String {
                    self.ACPower = ACPower
                }
            }
        }
    }

    func getFormattedTime(time: Int) -> String {
        if time > 0 {
            let timeFormatted = NSString(format: " %d:%02d", time / 60, time % 60) as String
            return timeFormatted
        }

        return ""
    }

    public func formattedInfo() -> NSAttributedString {
        var title = ""
        getPSInfo()

        if ACPower == "AC Power" {
            if current < 100 {
                title += "⚡️"
            }
            timeRemaining = getFormattedTime(time: timeToFull)
        } else {
            timeRemaining = getFormattedTime(time: timeToEmpty)
        }

        title += String(current) + "%"

        var color = NSColor.white
        if current <= 10 && ACPower != "AC Power" {
            color = NSColor.red
        }

        let newTitle = NSMutableAttributedString(string: title as String, attributes: [.foregroundColor: color, .font: NSFont.systemFont(ofSize: 15), .baselineOffset: 1])
        let newTitleSecond = NSMutableAttributedString(string: timeRemaining as String, attributes: [NSAttributedString.Key.foregroundColor: color, NSAttributedString.Key.font: NSFont.systemFont(ofSize: 8, weight: .regular), NSAttributedString.Key.baselineOffset: 7])
        newTitle.append(newTitleSecond)
        newTitle.setAlignment(.center, range: NSRange(location: 0, length: title.utf16.count))
        return newTitle
    }
}
