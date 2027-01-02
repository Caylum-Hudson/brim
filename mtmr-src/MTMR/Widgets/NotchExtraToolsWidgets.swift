//
//  NotchExtraToolsWidgets.swift
//  MTMR
//
//  Extra native macOS 13+ utility widgets for Brim (0% idle CPU, zero logins):
//  1. NotchColorPickerBarItem — Screen Color Picker (NSColorSampler, HEX/RGB/HSL, history swatches)
//  2. NotchConvertBarItem     — Quick Convert (timezones, currency w/ cached live FX, units, safe math)
//

import Cocoa

// MARK: - Shared Private Helpers

private var extraWidgetAccent: NSColor { NotchPalette.current.rim }

private func extraWidgetAttributedTitle(
    _ text: String,
    color: NSColor = NSColor(white: 1.0, alpha: 0.94)
) -> NSAttributedString {
    let attrs: [NSAttributedString.Key: Any] = [
        .foregroundColor: color,
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .baselineOffset: 0.5,
    ]
    let attributed = NSMutableAttributedString(string: text, attributes: attrs)
    attributed.setAlignment(.center, range: NSRange(location: 0, length: attributed.length))
    return attributed
}

private func extraWidgetSymbol(
    _ name: String,
    description: String,
    size: CGFloat = 14,
    color: NSColor? = nil
) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: description) else {
        return nil
    }
    if let color {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let img = base.withSymbolConfiguration(cfg) ?? base
        img.isTemplate = false
        return img
    }
    base.size = NSSize(width: size, height: size)
    base.isTemplate = true
    return base
}

private func extraWidgetRoundedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let desc = base.fontDescriptor.withDesign(.rounded),
       let rounded = NSFont(descriptor: desc, size: size) {
        return rounded
    }
    return NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
}

private func makeSwatchImage(color: NSColor, size: CGFloat = 14, leading: CGFloat = 0, checked: Bool = false) -> NSImage {
    let image = NSImage(size: NSSize(width: size + leading, height: size), flipped: false) { bounds in
        let rect = bounds.divided(atDistance: leading, from: .minXEdge).remainder.insetBy(dx: 0.5, dy: 0.5)
        let r = NotchPopoverStyle.microRadius
        let path = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
        color.setFill()
        path.fill()
        NSColor(white: 1.0, alpha: 0.25).setStroke()
        path.lineWidth = 0.75
        path.stroke()
        if checked, let rgb = color.usingColorSpace(.sRGB) {
            let light = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.6
            let configuration = NSImage.SymbolConfiguration(pointSize: 7, weight: .bold)
                .applying(.init(paletteColors: [light ? .black : .white]))
            if let mark = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
                mark.draw(in: NSRect(x: rect.midX - mark.size.width / 2, y: rect.midY - mark.size.height / 2, width: mark.size.width, height: mark.size.height))
            }
        }
        return true
    }
    image.isTemplate = false
    return image
}

// MARK: - 1. Screen Color Picker

enum BrimColorFormat {
    static let defaultsFormatKey = "nz.caylum.brim.colorPickerFormat"
    static let defaultsHistoryKey = "nz.caylum.brim.colorPickerHistory"
    static let maxHistoryCount = 10
    static let supportedFormats: [String] = ["HEX", "RGB", "HSL"]

    static func normalizedFormat(_ format: String) -> String {
        switch format.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "RGB": return "RGB"
        case "HSL": return "HSL"
        default: return "HEX"
        }
    }

    static func format(_ color: NSColor, as format: String) -> String {
        let srgb = color.usingColorSpace(.sRGB)
            ?? color.usingColorSpace(.deviceRGB)
            ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getRed(&r, green: &g, blue: &b, alpha: &a)

        let cr = min(max(r, 0), 1)
        let cg = min(max(g, 0), 1)
        let cb = min(max(b, 0), 1)

        let ri = min(max(Int((cr * 255.0).rounded()), 0), 255)
        let gi = min(max(Int((cg * 255.0).rounded()), 0), 255)
        let bi = min(max(Int((cb * 255.0).rounded()), 0), 255)

        switch normalizedFormat(format) {
        case "RGB":
            return "rgb(\(ri), \(gi), \(bi))"
        case "HSL":
            let maxC = max(cr, cg, cb)
            let minC = min(cr, cg, cb)
            let delta = maxC - minC
            let l = (maxC + minC) / 2.0
            var h: CGFloat = 0
            var s: CGFloat = 0

            if delta > 0.00001 {
                let denom = 1.0 - abs(2.0 * l - 1.0)
                s = denom > 0.00001 ? min(max(delta / denom, 0), 1) : 0
                if maxC == cr {
                    h = 60.0 * (((cg - cb) / delta).truncatingRemainder(dividingBy: 6.0))
                } else if maxC == cg {
                    h = 60.0 * (((cb - cr) / delta) + 2.0)
                } else {
                    h = 60.0 * (((cr - cg) / delta) + 4.0)
                }
                if h < 0 { h += 360.0 }
            }

            let hi = ((Int(h.rounded()) % 360) + 360) % 360
            let si = min(max(Int((s * 100.0).rounded()), 0), 100)
            let li = min(max(Int((l * 100.0).rounded()), 0), 100)
            return "hsl(\(hi), \(si)%, \(li)%)"
        default:
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }
    }

    static func hexString(from color: NSColor) -> String {
        format(color, as: "HEX")
    }

    static func color(fromHex hex: String) -> NSColor? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        if cleaned.count == 3 {
            cleaned = cleaned.map { "\($0)\($0)" }.joined()
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    // MARK: WCAG 2.1 Luminance & Contrast

    static func relativeLuminance(of color: NSColor) -> Double {
        let srgb = color.usingColorSpace(.sRGB)
            ?? color.usingColorSpace(.deviceRGB)
            ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getRed(&r, green: &g, blue: &b, alpha: &a)

        func linearize(_ channel: Double) -> Double {
            let clamped = min(max(channel, 0.0), 1.0)
            return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }

        return 0.2126 * linearize(Double(r))
            + 0.7152 * linearize(Double(g))
            + 0.0722 * linearize(Double(b))
    }

    static func contrastRatio(_ first: NSColor, _ second: NSColor) -> Double {
        let l1 = relativeLuminance(of: first)
        let l2 = relativeLuminance(of: second)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    static func wcagBadge(for ratio: Double) -> (label: String, color: NSColor) {
        if ratio >= 7.0 {
            return ("AAA", .systemGreen)
        }
        if ratio >= 4.5 {
            return ("AA", .systemGreen)
        }
        if ratio >= 3.0 {
            return ("AA Large", .systemOrange)
        }
        return ("Fail", .systemRed)
    }
}

final class NotchColorPickerBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        if let hex = historyHex.first, let color = BrimColorFormat.color(fromHex: hex) {
            readout.image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                color.setFill()
                dot.fill()
                NSColor(white: 1, alpha: 0.85).setStroke()
                dot.lineWidth = 1.5
                dot.stroke()
                return true
            }
            readout.kind = .value(hex)
        }
        readout.detail = "Click for your colors, hold to pick one"
        return readout
    }

    private var popover: NSPopover?
    private var isSampling = false {
        didSet { Self.isSamplingScreen = isSampling }
    }
    /// The system's color sampler is up, and Escape is its to use.
    static var isSamplingScreen = false
    private var lastSampledColor: NSColor?
    private var flashWorkItem: DispatchWorkItem?

    private var selectedFormat: String {
        get {
            let stored = UserDefaults.standard.string(forKey: BrimColorFormat.defaultsFormatKey) ?? "HEX"
            return BrimColorFormat.normalizedFormat(stored)
        }
        set {
            UserDefaults.standard.set(BrimColorFormat.normalizedFormat(newValue), forKey: BrimColorFormat.defaultsFormatKey)
        }
    }

    private var historyHex: [String] {
        get {
            let raw = UserDefaults.standard.stringArray(forKey: BrimColorFormat.defaultsHistoryKey) ?? []
            return raw.compactMap { entry in
                guard let color = BrimColorFormat.color(fromHex: entry) else { return nil }
                return BrimColorFormat.hexString(from: color)
            }.prefix(BrimColorFormat.maxHistoryCount).map { $0 }
        }
        set {
            let trimmed = Array(newValue.prefix(BrimColorFormat.maxHistoryCount))
            UserDefaults.standard.set(trimmed, forKey: BrimColorFormat.defaultsHistoryKey)
        }
    }

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        applyIdleAppearance()
        view.toolTip = "Color Picker. Click to open, or hold to pick a color right away."
        view.setAccessibilityLabel("Color Picker")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })
        actions.append(ItemAction(trigger: .longTap) { [weak self] in
            self?.sampleColorFromScreen(reopenPopover: false)
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        flashWorkItem?.cancel()
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
    }

    private func applyIdleAppearance() {
        let tint: NSColor? = lastSampledColor != nil ? extraWidgetAccent : nil
        attributedTitle = extraWidgetAttributedTitle("Color")
        image = extraWidgetSymbol("eyedropper", description: "Color Picker", size: 14, color: tint)
    }

    private func flashBarFeedback(_ message: String, color: NSColor) {
        flashWorkItem?.cancel()
        attributedTitle = extraWidgetAttributedTitle(message, color: color)
        image = extraWidgetSymbol("eyedropper", description: "Color Picker", size: 14, color: color)

        let item = DispatchWorkItem { [weak self] in
            self?.applyIdleAppearance()
        }
        flashWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: item)
    }

    private func togglePopover() {
        // On a physical Touch Bar, view.window is the off-screen DFR window; invoke the native sampler directly.
        guard view.window is StudioSimulator else {
            sampleColorFromScreen(reopenPopover: false)
            return
        }
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        showPopover(initialStatus: nil)
    }

    private func showPopover(initialStatus: String?) {
        guard view.window != nil else { return }
        if let existing = popover {
            NotchPopoverRegistry.shared.unregister(existing)
            existing.delegate = nil
            existing.close()
        }

        let vc = ColorPickerPopoverViewController(
            selectedFormat: selectedFormat,
            historyHex: historyHex,
            initialStatus: initialStatus,
            onPickColor: { [weak self] in
                self?.sampleColorFromScreen(reopenPopover: true)
            },
            onSelectFormat: { [weak self] format in
                self?.selectedFormat = format
            },
            onCopyHex: { [weak self] hex in
                guard let self, let color = BrimColorFormat.color(fromHex: hex) else { return "" }
                let formatted = BrimColorFormat.format(color, as: self.selectedFormat)
                self.copyToPasteboard(formatted)
                self.lastSampledColor = color
                self.flashBarFeedback(BrimColorFormat.hexString(from: color), color: extraWidgetAccent)
                return formatted
            },
            onClearHistory: { [weak self] in
                self?.historyHex = []
                self?.lastSampledColor = nil
                self?.applyIdleAppearance()
            }
        )

        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        vc.hostPopover = pop
        popover = pop
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
    }

    private func sampleColorFromScreen(reopenPopover: Bool) {
        guard !isSampling else { return }
        isSampling = true

        let hadPopover = popover?.isShown == true
        if hadPopover, let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
            popover = nil
        }

        let startSampler = { [weak self] in
            guard self != nil else { return }
            NSColorSampler().show { [weak self] selectedColor in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.isSampling = false
                    guard let selectedColor else { return }

                    let srgb = selectedColor.usingColorSpace(.sRGB) ?? selectedColor
                    let hex = BrimColorFormat.hexString(from: srgb)
                    let formatted = BrimColorFormat.format(srgb, as: self.selectedFormat)

                    self.copyToPasteboard(formatted)
                    self.lastSampledColor = srgb

                    var updated = self.historyHex.filter { $0.caseInsensitiveCompare(hex) != .orderedSame }
                    updated.insert(hex, at: 0)
                    self.historyHex = Array(updated.prefix(BrimColorFormat.maxHistoryCount))

                    let status = "Copied \(formatted) ✓"
                    self.flashBarFeedback(hex, color: extraWidgetAccent)

                    if reopenPopover && self.view.window != nil {
                        self.showPopover(initialStatus: status)
                    }
                }
            }
        }

        // Wait one brief tick when dismissing the popover so the eyedropper samples cleanly underneath.
        if hadPopover {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: startSampler)
        } else {
            DispatchQueue.main.async(execute: startSampler)
        }
    }

    private func copyToPasteboard(_ string: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(string, forType: .string)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popover = nil
            }
        }
    }
}

final class ColorPickerPopoverViewController: NSViewController {
    weak var hostPopover: NSPopover?
    private var selectedFormat: String
    private var historyHex: [String]
    private var selectedHex: String?
    private var initialStatus: String?

    private let onPickColor: () -> Void
    private let onSelectFormat: (String) -> Void
    private let onCopyHex: (String) -> String
    private let onClearHistory: () -> Void

    private let toastLabel = NSTextField(labelWithString: "")
    private let currentValueCard = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.groupRadius)
    private let currentSwatchView = NSImageView()
    private let currentValueLabel = NSTextField(labelWithString: "")
    private let currentCopyButton = NotchPopoverStyle.makeActionButton(title: "Copy", style: .compact)
    private let formatStack = NSStackView()
    private var formatButtons: [String: FirstMouseButton] = [:]
    private let swatchesContainer = NSStackView()
    private let contrastDivider = NotchPopoverStyle.makeDivider()
    private var showMore: NotchShowMore!
    private let historyScrollView = NotchFadingScrollView()
    private var historyHeightConstraint: NSLayoutConstraint!
    private let contrastCard = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.groupRadius)
    private let contrastStack = NSStackView()
    private var clearButton: FirstMouseButton!
    private let emptyContainer = NSStackView()
    private var statusResetWorkItem: DispatchWorkItem?

    init(
        selectedFormat: String,
        historyHex: [String],
        initialStatus: String?,
        onPickColor: @escaping () -> Void,
        onSelectFormat: @escaping (String) -> Void,
        onCopyHex: @escaping (String) -> String,
        onClearHistory: @escaping () -> Void
    ) {
        self.selectedFormat = BrimColorFormat.normalizedFormat(selectedFormat)
        self.historyHex = historyHex
        self.selectedHex = historyHex.first
        self.initialStatus = initialStatus
        self.onPickColor = onPickColor
        self.onSelectFormat = onSelectFormat
        self.onCopyHex = onCopyHex
        self.onClearHistory = onClearHistory
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        statusResetWorkItem?.cancel()
    }

    override func loadView() {
        let width: CGFloat = NotchPopoverStyle.compactWidth
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 220))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        toastLabel.font = NSFont.systemFont(ofSize: 10.5, weight: NotchPopoverStyle.weight(.semibold))
        toastLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.accent
        toastLabel.alignment = .right
        toastLabel.isHidden = true
        toastLabel.translatesAutoresizingMaskIntoConstraints = false

        clearButton = NotchPopoverStyle.makeActionButton(
            title: "Clear",
            style: .ghost,
            target: self,
            action: #selector(handleClear)
        )
        clearButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true

        let header = NotchPopoverStyle.makeHeader(
            title: "Color Picker",
            trailingViews: [toastLabel, clearButton],
            showsDivider: true
        )
        root.addSubview(header)

        let bodyStack = NSStackView()
        bodyStack.orientation = .vertical
        // On glass, buttons, choices and colors stand on the pop-up's one margin, narrower than
        // the rows whose highlights reach past it.
        bodyStack.alignment = NotchGlass.isOn ? .centerX : .leading
        bodyStack.spacing = NotchPopoverStyle.sectionSpacing
        bodyStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(bodyStack)

        let pickButton = NotchPopoverStyle.makeActionButton(
            title: "Pick Color",
            symbolName: "eyedropper.halffull",
            style: .primary,
            target: self,
            action: #selector(handlePick)
        )
        pickButton.layer?.cornerRadius = NotchPopoverStyle.controlRadius
        pickButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.actionButtonHeight).isActive = true
        bodyStack.addArrangedSubview(pickButton)
        pickButton.widthAnchor.constraint(equalTo: bodyStack.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset).isActive = true
        NotchPopoverStyle.widen(pickButton)

        // Active selected color value + copy action
        currentSwatchView.translatesAutoresizingMaskIntoConstraints = false
        currentValueLabel.font = NotchPopoverStyle.monoMetricFont
        currentValueLabel.textColor = NotchPopoverStyle.primaryText
        currentValueLabel.lineBreakMode = .byTruncatingTail
        currentValueLabel.translatesAutoresizingMaskIntoConstraints = false
        currentCopyButton.target = self
        currentCopyButton.action = #selector(handleCopyCurrent)
        currentCopyButton.layer?.cornerRadius = NotchPopoverStyle.compactRadius

        currentValueCard.addSubview(currentSwatchView)
        currentValueCard.addSubview(currentValueLabel)
        currentValueCard.addSubview(currentCopyButton)
        NSLayoutConstraint.activate([
            currentValueCard.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.line(36)),
            currentSwatchView.leadingAnchor.constraint(equalTo: currentValueCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            currentSwatchView.centerYAnchor.constraint(equalTo: currentValueCard.centerYAnchor),
            currentSwatchView.widthAnchor.constraint(equalToConstant: 18),
            currentSwatchView.heightAnchor.constraint(equalToConstant: 18),
            currentValueLabel.leadingAnchor.constraint(equalTo: currentSwatchView.trailingAnchor, constant: 8),
            currentValueLabel.centerYAnchor.constraint(equalTo: currentValueCard.centerYAnchor),
            currentValueLabel.trailingAnchor.constraint(lessThanOrEqualTo: currentCopyButton.leadingAnchor, constant: -8),
            currentCopyButton.trailingAnchor.constraint(equalTo: currentValueCard.trailingAnchor, constant: -NotchPopoverStyle.rowPad(6)),
            currentCopyButton.centerYAnchor.constraint(equalTo: currentValueCard.centerYAnchor),
            currentCopyButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight),
        ])
        bodyStack.addArrangedSubview(currentValueCard)
        currentValueCard.widthAnchor.constraint(equalTo: bodyStack.widthAnchor).isActive = true

        // Format pills row
        formatStack.orientation = .horizontal
        formatStack.distribution = .fillEqually
        formatStack.spacing = 6
        formatStack.translatesAutoresizingMaskIntoConstraints = false
        for fmt in BrimColorFormat.supportedFormats {
            let btn = NotchPopoverStyle.makeActionButton(
                title: fmt,
                style: .compact,
                target: self,
                action: #selector(handleFormatTapped(_:))
            )
            btn.layer?.cornerRadius = NotchPopoverStyle.compactRadius
            btn.identifier = NSUserInterfaceItemIdentifier(fmt)
            btn.heightAnchor.constraint(equalToConstant: 24).isActive = true
            formatButtons[fmt] = btn
        }
        NotchPopoverStyle.choices(BrimColorFormat.supportedFormats.compactMap { formatButtons[$0] }).forEach(formatStack.addArrangedSubview)
        bodyStack.addArrangedSubview(formatStack)
        formatStack.widthAnchor.constraint(equalTo: bodyStack.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset).isActive = true

        // Recent swatches
        swatchesContainer.orientation = .vertical
        swatchesContainer.alignment = .leading
        swatchesContainer.spacing = 5
        swatchesContainer.translatesAutoresizingMaskIntoConstraints = false
        // Ten colors in RGB or HSL run long, so they scroll.
        historyScrollView.drawsBackground = false
        historyScrollView.hasVerticalScroller = true
        historyScrollView.autohidesScrollers = true
        historyScrollView.scrollerStyle = .overlay
        historyScrollView.borderType = .noBorder
        historyScrollView.translatesAutoresizingMaskIntoConstraints = false
        let historyDocument = NotchFlippedView()
        historyDocument.translatesAutoresizingMaskIntoConstraints = false
        historyDocument.addSubview(swatchesContainer)
        historyScrollView.documentView = historyDocument
        historyHeightConstraint = historyScrollView.heightAnchor.constraint(equalToConstant: 0)
        bodyStack.addArrangedSubview(historyScrollView)
        NSLayoutConstraint.activate([
            historyHeightConstraint,
            historyScrollView.widthAnchor.constraint(equalTo: bodyStack.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset),
            historyDocument.widthAnchor.constraint(equalTo: historyScrollView.contentView.widthAnchor),
            swatchesContainer.topAnchor.constraint(equalTo: historyDocument.topAnchor),
            swatchesContainer.leadingAnchor.constraint(equalTo: historyDocument.leadingAnchor),
            swatchesContainer.trailingAnchor.constraint(equalTo: historyDocument.trailingAnchor),
            swatchesContainer.bottomAnchor.constraint(equalTo: historyDocument.bottomAnchor),
        ])

        // Empty state when no colors sampled
        emptyContainer.orientation = .vertical
        emptyContainer.alignment = .centerX
        emptyContainer.translatesAutoresizingMaskIntoConstraints = false
        let emptyState = NotchPopoverStyle.makeEmptyState(
            symbolName: "eyedropper",
            title: "No colors yet",
            subtitle: "Colors you pick from your screen are kept here."
        )
        emptyContainer.addArrangedSubview(emptyState)
        emptyContainer.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        bodyStack.addArrangedSubview(emptyContainer)
        emptyContainer.widthAnchor.constraint(equalTo: bodyStack.widthAnchor).isActive = true

        // WCAG contrast check, under Show More
        bodyStack.addArrangedSubview(contrastDivider)
        contrastDivider.widthAnchor.constraint(equalTo: bodyStack.widthAnchor).isActive = true

        contrastStack.orientation = .vertical
        contrastStack.alignment = .leading
        contrastStack.spacing = NotchPopoverStyle.rowGap(5)
        contrastStack.translatesAutoresizingMaskIntoConstraints = false
        contrastCard.addSubview(contrastStack)
        NSLayoutConstraint.activate([
            contrastStack.topAnchor.constraint(equalTo: contrastCard.topAnchor, constant: NotchGlass.isOn ? 0 : 8),
            contrastStack.leadingAnchor.constraint(equalTo: contrastCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            contrastStack.trailingAnchor.constraint(equalTo: contrastCard.trailingAnchor, constant: -10),
            contrastStack.bottomAnchor.constraint(equalTo: contrastCard.bottomAnchor, constant: NotchGlass.isOn ? 0 : -8),
        ])
        showMore = NotchShowMore(key: "colorPicker", content: contrastCard) { "Contrast Check" }
        // On glass the row is called by what it opens.
        if NotchGlass.isOn { showMore.name = "Contrast Check" }
        showMore.onToggle = { [weak self] in self?.updatePreferredSize() }
        bodyStack.addArrangedSubview(showMore)
        showMore.widthAnchor.constraint(equalTo: bodyStack.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            bodyStack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            bodyStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            bodyStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            bodyStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
        ])

        view = root
        updateFormatButtons()
        rebuildSwatches()

        if let initialStatus {
            showToast(initialStatus.contains("Copied") ? "Copied" : initialStatus)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        updatePreferredSize()
    }

    private func updatePreferredSize() {
        guard isViewLoaded else { return }
        let inset = NotchPopoverStyle.contentInset
        let section = NotchPopoverStyle.sectionSpacing
        let pickHeight = NotchPopoverStyle.actionButtonHeight
        var bodyHeight: CGFloat = pickHeight

        if historyHex.isEmpty {
            bodyHeight += section + 88
        } else {
            let swatchRows = selectedFormat == "HEX" ? (historyHex.count + 1) / 2 : historyHex.count
            let swatchesHeight = CGFloat(swatchRows) * 26 + CGFloat(max(0, swatchRows - 1)) * 5
            let valueHeight = NotchPopoverStyle.line(36)
            let divider = NotchGlass.isOn ? 0 : NotchPopoverStyle.separatorHeight + section
            let around = NotchPopoverStyle.headerHeight + inset * 2 + pickHeight + section + valueHeight + section + 24
                + section + section + divider + showMore.height
            // Five rows and the top of a sixth, so it is plain that there is more.
            historyHeightConstraint.constant = min(swatchesHeight, NotchPopoverStyle.listHeightLimit(168, chrome: around))
            bodyHeight += section + valueHeight + section + 24 + section + historyHeightConstraint.constant
                + divider + section + showMore.height
        }

        let totalHeight = NotchPopoverStyle.headerHeight + inset + bodyHeight + inset
        NotchPopoverStyle.updatePopoverSize(
            for: self,
            popover: hostPopover,
            width: NotchPopoverStyle.compactWidth,
            height: ceil(totalHeight)
        )
    }

    private func updateFormatButtons() {
        for (fmt, btn) in formatButtons {
            NotchPopoverStyle.styleActionButton(btn, style: .compact, active: fmt == selectedFormat)
        }
    }

    private func rebuildSwatches() {
        swatchesContainer.arrangedSubviews.forEach {
            swatchesContainer.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let hasHistory = !historyHex.isEmpty
        if hasHistory {
            if let current = selectedHex,
               historyHex.contains(where: { $0.caseInsensitiveCompare(current) == .orderedSame }) {
                // Keep current selection
            } else {
                selectedHex = historyHex.first
            }
        } else {
            selectedHex = nil
        }

        clearButton.isHidden = !hasHistory
        currentValueCard.isHidden = !hasHistory
        formatStack.isHidden = !hasHistory
        emptyContainer.isHidden = hasHistory
        historyScrollView.isHidden = !hasHistory
        // Glass shows no line here, so it has none: the sections stand the usual space apart.
        contrastDivider.isHidden = !hasHistory || NotchGlass.isOn
        showMore.isHidden = !hasHistory

        guard hasHistory else {
            updatePreferredSize()
            return
        }

        if let activeHex = selectedHex ?? historyHex.first,
           let activeColor = BrimColorFormat.color(fromHex: activeHex) {
            currentSwatchView.image = makeSwatchImage(color: activeColor, size: 18)
            currentValueLabel.stringValue = BrimColorFormat.format(activeColor, as: selectedFormat)
        }

        let columnCount = selectedFormat == "HEX" ? 2 : 1
        let rowSpacing: CGFloat = 5
        var idx = 0
        while idx < historyHex.count {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = rowSpacing
            row.translatesAutoresizingMaskIntoConstraints = false

            for col in 0..<columnCount {
                let itemIndex = idx + col
                if itemIndex < historyHex.count {
                    let hex = historyHex[itemIndex]
                    let isSelected = selectedHex?.caseInsensitiveCompare(hex) == .orderedSame
                    let color = BrimColorFormat.color(fromHex: hex) ?? .gray
                    let labelText = BrimColorFormat.format(color, as: selectedFormat)

                    let btn = FirstMouseButton(title: "", target: self, action: #selector(handleSwatchTapped(_:)))
                    btn.identifier = NSUserInterfaceItemIdentifier(hex)
                    btn.isBordered = false
                    btn.wantsLayer = true
                    btn.layer?.cornerRadius = NotchPopoverStyle.compactRadius
                    btn.layer?.cornerCurve = .continuous
                    // A color to copy is a button, so on glass it keeps a faint fill.
                    // On glass the chosen one carries a check mark, not a fill.
                    let lit = isSelected && !NotchGlass.isOn
                    btn.layer?.backgroundColor = (lit
                        ? NotchPopoverStyle.selectedFill
                        : NotchGlass.isOn ? NSColor(white: 1, alpha: 0.07) : NotchPopoverStyle.surfaceFill).cgColor
                    btn.layer?.borderWidth = lit ? 1.0 : NotchPopoverStyle.separatorHeight
                    btn.layer?.borderColor = (lit
                        ? NotchPopoverStyle.selectedStroke
                        : NotchPopoverStyle.cardBorderColor).cgColor
                    btn.image = makeSwatchImage(color: color, size: 12, leading: 7, checked: isSelected && NotchGlass.isOn)
                    if isSelected, NotchGlass.isOn { btn.setAccessibilityValue("Selected") }
                    btn.imagePosition = .imageLeading
                    btn.alignment = .left
                    btn.toolTip = "Copy \(labelText)"

                    let paragraph = NSMutableParagraphStyle()
                    paragraph.lineBreakMode = .byTruncatingTail
                    let fontSize: CGFloat = 11
                    btn.attributedTitle = NSAttributedString(
                        string: " \(labelText)",
                        attributes: [
                            .foregroundColor: isSelected ? NSColor.white : NotchPopoverStyle.primaryText,
                            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: NotchPopoverStyle.weight(isSelected ? .semibold : .medium)),
                            .paragraphStyle: paragraph,
                        ]
                    )
                    btn.translatesAutoresizingMaskIntoConstraints = false
                    btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
                    row.addArrangedSubview(btn)
                } else {
                    let spacer = NSView()
                    spacer.translatesAutoresizingMaskIntoConstraints = false
                    row.addArrangedSubview(spacer)
                }
            }

            swatchesContainer.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: swatchesContainer.widthAnchor).isActive = true
            idx += columnCount
        }

        rebuildContrastSection()
        updatePreferredSize()
    }

    private func rebuildContrastSection() {
        contrastStack.arrangedSubviews.forEach {
            contrastStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        guard let activeHex = selectedHex ?? historyHex.first,
              let activeColor = BrimColorFormat.color(fromHex: activeHex) else { return }

        var comparisons: [(label: String, color: NSColor)] = [
            ("vs White #FFFFFF", NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
            ("vs Black #000000", NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)),
        ]

        if historyHex.count >= 2,
           let otherHex = historyHex.first(where: { $0.caseInsensitiveCompare(activeHex) != .orderedSame }),
           let otherColor = BrimColorFormat.color(fromHex: otherHex) {
            comparisons.append(("vs Prev \(otherHex)", otherColor))
        }

        for entry in comparisons {
            let ratio = BrimColorFormat.contrastRatio(activeColor, entry.color)
            let badge = BrimColorFormat.wcagBadge(for: ratio)
            let row = makeContrastRow(label: entry.label, compareColor: entry.color, ratio: ratio, badge: badge)
            contrastStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: contrastStack.widthAnchor).isActive = true
        }
    }

    private func makeContrastRow(
        label: String,
        compareColor: NSColor,
        ratio: Double,
        badge: (label: String, color: NSColor)
    ) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.line(20)).isActive = true

        let swatch = NSImageView(image: makeSwatchImage(color: compareColor, size: 11))
        swatch.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: label)
        nameLabel.font = NSFont.monospacedSystemFont(ofSize: 9.8, weight: .regular)
        nameLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.primaryText : NSColor(white: 1.0, alpha: 0.78)
        if NotchGlass.isOn { nameLabel.font = NotchPopoverStyle.bodyFont }
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let ratioLabel = NSTextField(labelWithString: String(format: "%.1f:1", ratio))
        ratioLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: NotchPopoverStyle.weight(.semibold))
        ratioLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NSColor(white: 1.0, alpha: 0.94)
        ratioLabel.translatesAutoresizingMaskIntoConstraints = false

        let pill = NSTextField(labelWithString: " \(badge.label) ")
        pill.font = NSFont.systemFont(ofSize: 8.8, weight: NotchPopoverStyle.weight(.bold, glass: .medium))
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 4
        pill.layer?.backgroundColor = badge.color.withAlphaComponent(NotchGlass.isOn ? 0 : 0.18).cgColor
        pill.layer?.borderWidth = 0.75
        pill.layer?.borderColor = NotchPopoverStyle.outline(badge.color.withAlphaComponent(0.45)).cgColor
        pill.alignment = .center
        // A pass is no warning, but its dot keeps the column.
        NotchPopoverStyle.warn(pill, pill.stringValue, NotchPopoverStyle.state(badge.color, dot: true))
        pill.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(swatch)
        row.addSubview(nameLabel)
        row.addSubview(ratioLabel)
        row.addSubview(pill)

        NSLayoutConstraint.activate([
            swatch.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            swatch.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            swatch.widthAnchor.constraint(equalToConstant: 11),
            swatch.heightAnchor.constraint(equalToConstant: 11),

            nameLabel.leadingAnchor.constraint(equalTo: swatch.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: ratioLabel.leadingAnchor, constant: -6),

            ratioLabel.trailingAnchor.constraint(equalTo: pill.leadingAnchor, constant: -6),
            ratioLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            pill.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            pill.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            // On glass it has no box, and its own height keeps the words centered.
            pill.heightAnchor.constraint(equalToConstant: NotchGlass.isOn ? pill.intrinsicContentSize.height : 16),
        ])

        return row
    }

    private func showToast(_ text: String) {
        statusResetWorkItem?.cancel()
        toastLabel.stringValue = text
        toastLabel.isHidden = false

        let item = DispatchWorkItem { [weak self] in
            self?.toastLabel.isHidden = true
            self?.toastLabel.stringValue = ""
        }
        statusResetWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: item)
    }

    @objc private func handlePick() {
        onPickColor()
    }

    @objc private func handleCopyCurrent() {
        guard let hex = selectedHex ?? historyHex.first else { return }
        let copied = onCopyHex(hex)
        if !copied.isEmpty {
            showToast("Copied")
        }
    }

    @objc private func handleFormatTapped(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        selectedFormat = BrimColorFormat.normalizedFormat(id)
        onSelectFormat(selectedFormat)
        updateFormatButtons()
        rebuildSwatches()
    }

    @objc private func handleSwatchTapped(_ sender: NSButton) {
        guard let hex = sender.identifier?.rawValue else { return }
        selectedHex = hex
        rebuildSwatches()
        let copied = onCopyHex(hex)
        if !copied.isEmpty {
            showToast("Copied")
        }
    }

    @objc private func handleClear() {
        historyHex = []
        selectedHex = nil
        onClearHistory()
        rebuildSwatches()
    }
}

// MARK: - 2. Quick Convert (Timezones, Units, Currency, Safe Math)

enum BrimQuickConverter {
    static let defaultsRatesKey = "nz.caylum.brim.fxRates"
    static let defaultsRatesTimestampKey = "nz.caylum.brim.fxRatesUpdatedAt"
    static let defaultsCSSRootPxKey = "brim.convert.cssRootPx"
    static let ratesCacheTTL: TimeInterval = 24 * 60 * 60
    static let fetchBackoffInterval: TimeInterval = 60
    private static let frankfurterURL = URL(string: "https://api.frankfurter.app/latest?from=USD")!

    static var cssRootPx: Double {
        get {
            let stored = UserDefaults.standard.double(forKey: defaultsCSSRootPxKey)
            if stored >= 4.0 && stored <= 128.0 && stored.isFinite {
                return stored
            }
            return 16.0
        }
        set {
            let clamped = min(max(newValue, 4.0), 128.0)
            UserDefaults.standard.set(clamped, forKey: defaultsCSSRootPxKey)
        }
    }

    private static let stateLock = NSLock()
    private static var lastFetchAttempt: Date?
    private static var isFetchInFlight = false

    private static let formatterLock = NSLock()
    private static var cachedNumberFormatters: [String: NumberFormatter] = [:]
    private static var cachedDateFormatters: [String: DateFormatter] = [:]

    /// Offline USD-base fallback rates so currency conversion works instantaneously offline.
    static let fallbackUSDRates: [String: Double] = [
        "USD": 1.0,
        "NZD": 1.66,
        "AUD": 1.52,
        "EUR": 0.92,
        "GBP": 0.79,
        "CAD": 1.37,
        "JPY": 151.5,
        "CNY": 7.22,
        "CHF": 0.88,
        "INR": 83.4,
        "KRW": 1365.0,
        "SGD": 1.34,
        "HKD": 7.82,
        "SEK": 10.6,
        "NOK": 10.8,
        "MXN": 17.1,
        "BRL": 5.05,
    ]

    /// Broader ISO currency set supported by Frankfurter so live fetches trigger for non-fallback currencies too.
    static let knownCurrencyCodes: Set<String> = Set(fallbackUSDRates.keys).union([
        "ZAR", "PLN", "THB", "TRY", "DKK", "CZK", "HUF", "ILS", "IDR", "MYR", "PHP", "RON", "ISK", "BGN",
    ])

    static func cachedRatesInfo() -> (rates: [String: Double]?, updatedAt: Date?) {
        let defaults = UserDefaults.standard
        let updatedAt = defaults.object(forKey: defaultsRatesTimestampKey) as? Date
        guard let raw = defaults.dictionary(forKey: defaultsRatesKey) else {
            return (nil, updatedAt)
        }
        var parsed: [String: Double] = [:]
        for (key, value) in raw {
            if let num = value as? Double, num.isFinite, num > 0 {
                parsed[key.uppercased()] = num
            } else if let num = value as? NSNumber, num.doubleValue.isFinite, num.doubleValue > 0 {
                parsed[key.uppercased()] = num.doubleValue
            }
        }
        if parsed.isEmpty { return (nil, updatedAt) }
        parsed["USD"] = 1.0
        return (parsed, updatedAt)
    }

    static func rateStatus(now: Date = Date()) -> (label: String, isStale: Bool, isFallback: Bool) {
        let info = cachedRatesInfo()
        guard let updatedAt = info.updatedAt, info.rates != nil else {
            return ("Offline fallback rates", true, true)
        }
        let age = max(0, now.timeIntervalSince(updatedAt))
        let ageText = formatCompactAge(age)
        if age > ratesCacheTTL {
            return ("Stale · \(ageText) old", true, false)
        }
        return ("Rates: \(ageText)", false, false)
    }

    private static func formatCompactAge(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return "just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = Int(seconds / 3600)
        if hours < 24 { return "\(hours)h ago" }
        let days = Int(seconds / 86_400)
        return "\(days)d"
    }

    static func worldClockComparison(for date: Date = Date()) -> [(label: String, time: String, offset: String)] {
        let cities: [(String, TimeZone?)] = [
            ("Local", TimeZone.current),
            ("UTC", TimeZone(secondsFromGMT: 0)),
            ("NYC", TimeZone(identifier: "America/New_York")),
            ("London", TimeZone(identifier: "Europe/London")),
            ("Tokyo", TimeZone(identifier: "Asia/Tokyo")),
            ("Auckland", TimeZone(identifier: "Pacific/Auckland")),
        ]
        return cities.compactMap { name, tz in
            guard let tz else { return nil }
            return (
                label: name,
                time: formatClockTime(date, in: tz),
                offset: formatUTCOffset(tz, at: date)
            )
        }
    }

    static func needsRateRefresh(now: Date = Date()) -> Bool {
        stateLock.lock()
        let inFlight = isFetchInFlight
        let lastAttempt = lastFetchAttempt
        stateLock.unlock()

        if inFlight {
            return false
        }
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < fetchBackoffInterval {
            return false
        }

        let info = cachedRatesInfo()
        guard let updatedAt = info.updatedAt, info.rates != nil else {
            return true
        }
        return now.timeIntervalSince(updatedAt) > ratesCacheTTL
    }

    static func fetchLiveRates(completion: @escaping ([String: Double]?) -> Void) {
        let now = Date()
        stateLock.lock()
        if isFetchInFlight {
            stateLock.unlock()
            DispatchQueue.main.async { completion(nil) }
            return
        }
        if let lastAttempt = lastFetchAttempt, now.timeIntervalSince(lastAttempt) < fetchBackoffInterval {
            stateLock.unlock()
            DispatchQueue.main.async { completion(nil) }
            return
        }
        isFetchInFlight = true
        lastFetchAttempt = now
        stateLock.unlock()

        var request = URLRequest(url: frankfurterURL)
        request.timeoutInterval = 4.0
        request.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: request) { data, response, error in
            defer {
                stateLock.lock()
                isFetchInFlight = false
                stateLock.unlock()
            }

            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawRates = json["rates"] as? [String: Any] else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            var merged = fallbackUSDRates
            var updatedAny = false
            for (code, val) in rawRates {
                let upper = code.uppercased()
                if let num = val as? Double, num.isFinite, num > 0 {
                    merged[upper] = num
                    updatedAny = true
                } else if let num = val as? NSNumber, num.doubleValue.isFinite, num.doubleValue > 0 {
                    merged[upper] = num.doubleValue
                    updatedAny = true
                }
            }
            merged["USD"] = 1.0

            guard updatedAny else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            UserDefaults.standard.set(merged, forKey: defaultsRatesKey)
            UserDefaults.standard.set(Date(), forKey: defaultsRatesTimestampKey)
            DispatchQueue.main.async { completion(merged) }
        }.resume()
    }

    static func isCSSUnitQuery(_ rawQuery: String) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = parseBinaryQuery(trimmed),
              parseDoubleToken(parsed.amountStr) != nil else {
            return false
        }
        let cssUnits: Set<String> = ["px", "rem", "em"]
        return cssUnits.contains(parsed.fromUnit.lowercased()) || cssUnits.contains(parsed.toUnit.lowercased())
    }

    static func isCurrencyQuery(_ rawQuery: String) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = parseBinaryQuery(trimmed),
              parseDoubleToken(parsed.amountStr) != nil else {
            return false
        }
        let fromCode = parsed.fromUnit.uppercased()
        let toCode = parsed.toUnit.uppercased()
        guard fromCode.count == 3, toCode.count == 3 else {
            return false
        }
        let cached = cachedRatesInfo().rates
        let fromKnown = knownCurrencyCodes.contains(fromCode) || (cached?[fromCode] != nil)
        let toKnown = knownCurrencyCodes.contains(toCode) || (cached?[toCode] != nil)
        return fromKnown && toKnown
    }

    static func evaluate(
        _ rawQuery: String,
        now: Date = Date(),
        rates: [String: Double]? = nil
    ) -> (result: String, detail: String)? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let tz = evaluateTimezone(trimmed, now: now) {
            return tz
        }
        if let fx = evaluateCurrency(trimmed, rates: rates) {
            return fx
        }
        if let unit = evaluateUnits(trimmed) {
            return unit
        }
        if let math = evaluateMath(trimmed) {
            return math
        }
        return nil
    }

    // MARK: Timezone Conversion

    private struct ZoneEntry {
        let label: String
        let timeZone: TimeZone
    }

    private static let fixedOffsetZones: [String: (label: String, seconds: Int)] = [
        "utc": ("UTC", 0),
        "gmt": ("GMT", 0),
        "pst": ("PST", -8 * 3600),
        "pdt": ("PDT", -7 * 3600),
        "mst": ("MST", -7 * 3600),
        "mdt": ("MDT", -6 * 3600),
        "cst": ("CST", -6 * 3600),
        "cdt": ("CDT", -5 * 3600),
        "est": ("EST", -5 * 3600),
        "edt": ("EDT", -4 * 3600),
        "bst": ("BST", 1 * 3600),
        "cet": ("CET", 1 * 3600),
        "cest": ("CEST", 2 * 3600),
        "ist": ("IST", 5 * 3600 + 30 * 60),
        "jst": ("JST", 9 * 3600),
        "aest": ("AEST", 10 * 3600),
        "aedt": ("AEDT", 11 * 3600),
        "nzst": ("NZST", 12 * 3600),
        "nzdt": ("NZDT", 13 * 3600),
    ]

    private static let cityIdentifierZones: [String: (label: String, identifier: String)] = [
        "pt": ("Pacific Time", "America/Los_Angeles"),
        "mt": ("Mountain Time", "America/Denver"),
        "ct": ("Central Time", "America/Chicago"),
        "et": ("Eastern Time", "America/New_York"),
        "nzt": ("New Zealand", "Pacific/Auckland"),
        "london": ("London", "Europe/London"),
        "new york": ("New York", "America/New_York"),
        "nyc": ("New York", "America/New_York"),
        "la": ("Los Angeles", "America/Los_Angeles"),
        "los angeles": ("Los Angeles", "America/Los_Angeles"),
        "san francisco": ("San Francisco", "America/Los_Angeles"),
        "sf": ("San Francisco", "America/Los_Angeles"),
        "chicago": ("Chicago", "America/Chicago"),
        "tokyo": ("Tokyo", "Asia/Tokyo"),
        "sydney": ("Sydney", "Australia/Sydney"),
        "melbourne": ("Melbourne", "Australia/Melbourne"),
        "auckland": ("Auckland", "Pacific/Auckland"),
        "wellington": ("Wellington", "Pacific/Auckland"),
        "nz": ("Auckland", "Pacific/Auckland"),
        "singapore": ("Singapore", "Asia/Singapore"),
        "dubai": ("Dubai", "Asia/Dubai"),
        "paris": ("Paris", "Europe/Paris"),
        "berlin": ("Berlin", "Europe/Berlin"),
        "toronto": ("Toronto", "America/Toronto"),
        "seoul": ("Seoul", "Asia/Seoul"),
        "hong kong": ("Hong Kong", "Asia/Hong_Kong"),
        "hk": ("Hong Kong", "Asia/Hong_Kong"),
    ]

    private static func resolveZone(_ raw: String) -> ZoneEntry? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)

        if let fixed = fixedOffsetZones[key],
           let tz = TimeZone(secondsFromGMT: fixed.seconds) {
            return ZoneEntry(label: fixed.label, timeZone: tz)
        }
        if let city = cityIdentifierZones[key],
           let tz = TimeZone(identifier: city.identifier) {
            return ZoneEntry(label: city.label, timeZone: tz)
        }
        return nil
    }

    private static func formatDate(_ date: Date, in timeZone: TimeZone, format: String) -> String {
        let key = "\(format)|\(timeZone.identifier)|\(timeZone.secondsFromGMT(for: date))"
        formatterLock.lock()
        defer { formatterLock.unlock() }
        let df: DateFormatter
        if let existing = cachedDateFormatters[key] {
            df = existing
        } else {
            let created = DateFormatter()
            created.timeZone = timeZone
            // No format: a clock time, written as the Mac writes it.
            if format.isEmpty { created.timeStyle = .short } else {
                created.locale = Locale(identifier: "en_US_POSIX")
                created.dateFormat = format
            }
            cachedDateFormatters[key] = created
            df = created
        }
        return df.string(from: date)
    }

    private static func formatClockTime(_ date: Date, in timeZone: TimeZone) -> String {
        formatDate(date, in: timeZone, format: "")
    }

    private static func formatWeekdayAndDate(_ date: Date, in timeZone: TimeZone) -> String {
        formatDate(date, in: timeZone, format: "EEE d MMM")
    }

    private static func dayDifference(for date: Date, from sourceTZ: TimeZone, to targetTZ: TimeZone) -> Int {
        var sourceCal = Calendar(identifier: .gregorian)
        sourceCal.timeZone = sourceTZ
        var targetCal = Calendar(identifier: .gregorian)
        targetCal.timeZone = targetTZ

        let sc = sourceCal.dateComponents([.year, .month, .day], from: date)
        let tc = targetCal.dateComponents([.year, .month, .day], from: date)

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let sd = utcCal.date(from: sc), let td = utcCal.date(from: tc) else { return 0 }
        return utcCal.dateComponents([.day], from: sd, to: td).day ?? 0
    }

    private static let nowTimezoneRegex = try? NSRegularExpression(
        pattern: #"^(?:now|time)\s+(?:in|to)\s+(.+)$"#,
        options: [.caseInsensitive]
    )
    private static let timeConversionRegex = try? NSRegularExpression(
        pattern: #"^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s+([a-zA-Z][a-zA-Z\s]*?)\s+(?:to|in)\s+([a-zA-Z][a-zA-Z\s]*)$"#,
        options: [.caseInsensitive]
    )
    private static let binaryQueryRegex = try? NSRegularExpression(
        pattern: #"^(-?[\d,]+(?:\.\d+)?)\s*(fl\s+oz|[a-zA-Z°/\.]+)\s+(?:to|in)\s+(fl\s+oz|[a-zA-Z°/\.]+)$"#,
        options: [.caseInsensitive]
    )

    private static func normalizeArrowSeparator(_ query: String) -> String {
        query
            .replacingOccurrences(of: "→", with: " to ")
            .replacingOccurrences(of: "->", with: " to ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func evaluateTimezone(_ query: String, now: Date) -> (result: String, detail: String)? {
        let normalized = normalizeArrowSeparator(query)

        // Pattern A: "now in Tokyo", "now to PST", "now->Tokyo", "time in London"
        if let match = firstRegexMatch(regex: nowTimezoneRegex, in: normalized) {
            let targetRaw = match[1]
            guard let target = resolveZone(targetRaw) else { return nil }
            let result = formatClockTime(now, in: target.timeZone)
            let targetDate = formatWeekdayAndDate(now, in: target.timeZone)
            let offsetStr = formatUTCOffset(target.timeZone, at: now)
            return (result, "\(target.label) · \(targetDate) (\(offsetStr))")
        }

        // Pattern B: "3pm PST in NZDT", "3pm PST->EST", "14:30 UTC to EST", "9:15am London to Auckland"
        if let match = firstRegexMatch(regex: timeConversionRegex, in: normalized) {
            guard var hour = Int(match[1]) else { return nil }
            let minute = match[2].isEmpty ? 0 : (Int(match[2]) ?? -1)
            let meridiem = match[3].lowercased()
            guard (0...59).contains(minute) else { return nil }

            if !meridiem.isEmpty {
                guard (1...12).contains(hour) else { return nil }
                if meridiem == "am" {
                    hour = hour == 12 ? 0 : hour
                } else {
                    hour = hour == 12 ? 12 : hour + 12
                }
            } else {
                guard (0...23).contains(hour) else { return nil }
            }

            guard let source = resolveZone(match[4]),
                  let target = resolveZone(match[5]) else { return nil }

            var sourceCal = Calendar(identifier: .gregorian)
            sourceCal.timeZone = source.timeZone
            var comps = sourceCal.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0

            guard let instant = sourceCal.date(from: comps) else { return nil }
            let result = formatClockTime(instant, in: target.timeZone)
            let sourceText = formatClockTime(instant, in: source.timeZone)
            let dayDiff = dayDifference(for: instant, from: source.timeZone, to: target.timeZone)

            let dayTag: String
            if dayDiff == 1 { dayTag = " · +1 day" }
            else if dayDiff == -1 { dayTag = " · -1 day" }
            else if dayDiff > 1 { dayTag = " · +\(dayDiff) days" }
            else if dayDiff < -1 { dayTag = " · \(dayDiff) days" }
            else { dayTag = "" }

            return (result, "\(sourceText) \(source.label) → \(target.label)\(dayTag)")
        }

        return nil
    }

    private static func formatUTCOffset(_ timeZone: TimeZone, at date: Date) -> String {
        let totalMinutes = timeZone.secondsFromGMT(for: date) / 60
        let sign = totalMinutes >= 0 ? "+" : "-"
        let absMin = abs(totalMinutes)
        let hours = absMin / 60
        let mins = absMin % 60
        if mins == 0 {
            return "UTC\(sign)\(hours)"
        }
        return String(format: "UTC%@%d:%02d", sign, hours, mins)
    }

    // MARK: Binary Query Parsing (Currency & Units)

    private struct BinaryQuery {
        let amountStr: String
        let fromUnit: String
        let toUnit: String
    }

    private static func parseBinaryQuery(_ query: String) -> BinaryQuery? {
        let normalized = normalizeArrowSeparator(query)
        guard let match = firstRegexMatch(regex: binaryQueryRegex, in: normalized) else {
            return nil
        }
        let fromUnit = match[2].replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
        let toUnit = match[3].replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
        return BinaryQuery(amountStr: match[1], fromUnit: fromUnit, toUnit: toUnit)
    }

    private static func parseDoubleToken(_ raw: String) -> Double? {
        let cleaned = raw.replacingOccurrences(of: ",", with: "")
        guard let val = Double(cleaned), val.isFinite else { return nil }
        return val
    }

    // MARK: Currency Conversion

    private static func evaluateCurrency(_ query: String, rates: [String: Double]?) -> (result: String, detail: String)? {
        guard let parsed = parseBinaryQuery(query),
              let amount = parseDoubleToken(parsed.amountStr) else {
            return nil
        }

        let fromCode = parsed.fromUnit.uppercased()
        let toCode = parsed.toUnit.uppercased()

        let activeRates: [String: Double]
        let sourceNote: String
        if let provided = rates {
            activeRates = provided
            sourceNote = "rate"
        } else if let cached = cachedRatesInfo().rates {
            activeRates = cached
            sourceNote = "live rate"
        } else {
            activeRates = fallbackUSDRates
            sourceNote = "offline rate"
        }

        guard let fromRate = activeRates[fromCode], fromRate > 0,
              let toRate = activeRates[toCode], toRate > 0,
              fromCode.count == 3, toCode.count == 3 else {
            return nil
        }

        let usd = amount / fromRate
        let converted = usd * toRate
        let unitRate = toRate / fromRate
        guard converted.isFinite, unitRate.isFinite else { return nil }

        let zeroDecimalCodes: Set<String> = ["JPY", "KRW"]
        let decimals = (zeroDecimalCodes.contains(toCode) && abs(converted) >= 100) ? 0 : 2
        let formattedValue = formatNumber(converted, maxDecimals: decimals, fixedDecimals: decimals)
        let rateText = formatNumber(unitRate, maxDecimals: unitRate >= 10 ? 2 : 4, fixedDecimals: nil)
        return ("\(formattedValue) \(toCode)", "1 \(fromCode) = \(rateText) \(toCode) · \(sourceNote)")
    }

    // MARK: Unit Conversion

    private enum UnitCategory: Equatable {
        case length, weight, data, css, speed, volume
    }

    private struct UnitSpec {
        let category: UnitCategory
        let factorToBase: Double
        let display: String
    }

    private static let unitTable: [String: UnitSpec] = [
        // Length (base: meters)
        "mm": UnitSpec(category: .length, factorToBase: 0.001, display: "mm"),
        "cm": UnitSpec(category: .length, factorToBase: 0.01, display: "cm"),
        "m": UnitSpec(category: .length, factorToBase: 1.0, display: "m"),
        "km": UnitSpec(category: .length, factorToBase: 1000.0, display: "km"),
        "in": UnitSpec(category: .length, factorToBase: 0.0254, display: "in"),
        "inch": UnitSpec(category: .length, factorToBase: 0.0254, display: "in"),
        "inches": UnitSpec(category: .length, factorToBase: 0.0254, display: "in"),
        "ft": UnitSpec(category: .length, factorToBase: 0.3048, display: "ft"),
        "foot": UnitSpec(category: .length, factorToBase: 0.3048, display: "ft"),
        "feet": UnitSpec(category: .length, factorToBase: 0.3048, display: "ft"),
        "yd": UnitSpec(category: .length, factorToBase: 0.9144, display: "yd"),
        "yard": UnitSpec(category: .length, factorToBase: 0.9144, display: "yd"),
        "yards": UnitSpec(category: .length, factorToBase: 0.9144, display: "yd"),
        "mi": UnitSpec(category: .length, factorToBase: 1609.344, display: "mi"),
        "mile": UnitSpec(category: .length, factorToBase: 1609.344, display: "mi"),
        "miles": UnitSpec(category: .length, factorToBase: 1609.344, display: "mi"),

        // Weight (base: grams)
        "mg": UnitSpec(category: .weight, factorToBase: 0.001, display: "mg"),
        "g": UnitSpec(category: .weight, factorToBase: 1.0, display: "g"),
        "kg": UnitSpec(category: .weight, factorToBase: 1000.0, display: "kg"),
        "oz": UnitSpec(category: .weight, factorToBase: 28.349523125, display: "oz"),
        "lb": UnitSpec(category: .weight, factorToBase: 453.59237, display: "lb"),
        "lbs": UnitSpec(category: .weight, factorToBase: 453.59237, display: "lb"),

        // Data (base: bytes, 1024 binary base)
        "b": UnitSpec(category: .data, factorToBase: 1.0, display: "B"),
        "byte": UnitSpec(category: .data, factorToBase: 1.0, display: "B"),
        "bytes": UnitSpec(category: .data, factorToBase: 1.0, display: "B"),
        "kb": UnitSpec(category: .data, factorToBase: 1024.0, display: "KB"),
        "mb": UnitSpec(category: .data, factorToBase: 1_048_576.0, display: "MB"),
        "gb": UnitSpec(category: .data, factorToBase: 1_073_741_824.0, display: "GB"),
        "tb": UnitSpec(category: .data, factorToBase: 1_099_511_627_776.0, display: "TB"),

        // CSS (base: px; rem/em dynamically resolved from BrimQuickConverter.cssRootPx, 1pt = 96/72 px)
        "px": UnitSpec(category: .css, factorToBase: 1.0, display: "px"),
        "rem": UnitSpec(category: .css, factorToBase: 16.0, display: "rem"),
        "em": UnitSpec(category: .css, factorToBase: 16.0, display: "em"),
        "pt": UnitSpec(category: .css, factorToBase: 96.0 / 72.0, display: "pt"),

        // Speed (base: m/s)
        "kmh": UnitSpec(category: .speed, factorToBase: 1.0 / 3.6, display: "km/h"),
        "kph": UnitSpec(category: .speed, factorToBase: 1.0 / 3.6, display: "km/h"),
        "km/h": UnitSpec(category: .speed, factorToBase: 1.0 / 3.6, display: "km/h"),
        "mph": UnitSpec(category: .speed, factorToBase: 0.44704, display: "mph"),
        "ms": UnitSpec(category: .speed, factorToBase: 1.0, display: "m/s"),
        "m/s": UnitSpec(category: .speed, factorToBase: 1.0, display: "m/s"),
        "kn": UnitSpec(category: .speed, factorToBase: 0.514444, display: "kn"),
        "kt": UnitSpec(category: .speed, factorToBase: 0.514444, display: "kn"),
        "kts": UnitSpec(category: .speed, factorToBase: 0.514444, display: "kn"),
        "knot": UnitSpec(category: .speed, factorToBase: 0.514444, display: "kn"),
        "knots": UnitSpec(category: .speed, factorToBase: 0.514444, display: "kn"),

        // Volume (base: ml, US fluid measurements)
        "ml": UnitSpec(category: .volume, factorToBase: 1.0, display: "ml"),
        "l": UnitSpec(category: .volume, factorToBase: 1000.0, display: "L"),
        "liter": UnitSpec(category: .volume, factorToBase: 1000.0, display: "L"),
        "liters": UnitSpec(category: .volume, factorToBase: 1000.0, display: "L"),
        "litre": UnitSpec(category: .volume, factorToBase: 1000.0, display: "L"),
        "litres": UnitSpec(category: .volume, factorToBase: 1000.0, display: "L"),
        "floz": UnitSpec(category: .volume, factorToBase: 29.5735295625, display: "fl oz"),
        "fl.oz": UnitSpec(category: .volume, factorToBase: 29.5735295625, display: "fl oz"),
        "cup": UnitSpec(category: .volume, factorToBase: 236.5882365, display: "cup"),
        "cups": UnitSpec(category: .volume, factorToBase: 236.5882365, display: "cup"),
        "gal": UnitSpec(category: .volume, factorToBase: 3785.411784, display: "gal"),
        "gallon": UnitSpec(category: .volume, factorToBase: 3785.411784, display: "gal"),
        "gallons": UnitSpec(category: .volume, factorToBase: 3785.411784, display: "gal"),
    ]

    private enum TempUnit: String {
        case c = "°C"
        case f = "°F"
        case k = "K"
    }

    private static func parseTempUnit(_ raw: String) -> TempUnit? {
        switch raw.lowercased().replacingOccurrences(of: "°", with: "") {
        case "c", "celsius", "degc": return .c
        case "f", "fahrenheit", "degf": return .f
        case "k", "kelvin": return .k
        default: return nil
        }
    }

    private static func evaluateUnits(_ query: String) -> (result: String, detail: String)? {
        guard let parsed = parseBinaryQuery(query),
              let amount = parseDoubleToken(parsed.amountStr) else {
            return nil
        }

        // Temperature first (non-linear affine transforms)
        if let fromT = parseTempUnit(parsed.fromUnit),
           let toT = parseTempUnit(parsed.toUnit) {
            let celsius: Double
            switch fromT {
            case .c: celsius = amount
            case .f: celsius = (amount - 32.0) * 5.0 / 9.0
            case .k: celsius = amount - 273.15
            }

            let out: Double
            switch toT {
            case .c: out = celsius
            case .f: out = celsius * 9.0 / 5.0 + 32.0
            case .k: out = celsius + 273.15
            }
            guard out.isFinite else { return nil }

            let inText = formatNumber(amount, maxDecimals: 2, fixedDecimals: nil)
            let outText = formatNumber(out, maxDecimals: 2, fixedDecimals: nil)
            return ("\(outText) \(toT.rawValue)", "\(inText) \(fromT.rawValue) → \(toT.rawValue)")
        }

        let fromKey = parsed.fromUnit.lowercased()
        let toKey = parsed.toUnit.lowercased()
        guard let fromSpec = unitTable[fromKey],
              let toSpec = unitTable[toKey],
              fromSpec.category == toSpec.category else {
            return nil
        }

        let rootPx = cssRootPx
        let fromFactor = (fromKey == "rem" || fromKey == "em") ? rootPx : fromSpec.factorToBase
        let toFactor = (toKey == "rem" || toKey == "em") ? rootPx : toSpec.factorToBase

        let baseValue = amount * fromFactor
        let outValue = baseValue / toFactor
        guard outValue.isFinite else { return nil }

        let inText = formatNumber(amount, maxDecimals: 4, fixedDecimals: nil)
        let rootText = formatNumber(rootPx, maxDecimals: 1, fixedDecimals: nil)
        let extraNote = fromSpec.category == .css
            ? " · \(rootText)px root"
            : (fromSpec.category == .data ? " · 1024 base" : "")

        if toSpec.display == "ft" {
            let absFeet = abs(outValue)
            if absFeet < 1e15 {
                let sign = outValue < 0 ? "-" : ""
                var wholeFeet = Int(floor(absFeet))
                var inches = Int(((absFeet - Double(wholeFeet)) * 12.0).rounded())
                if inches >= 12 {
                    wholeFeet += 1
                    inches = 0
                }
                let decText = formatNumber(outValue, maxDecimals: 2, fixedDecimals: 2)
                return ("\(decText) ft (\(sign)\(wholeFeet)' \(inches)\")", "\(inText) \(fromSpec.display) → ft")
            }
            let decText = formatNumber(outValue, maxDecimals: 2, fixedDecimals: nil)
            return ("\(decText) ft", "\(inText) \(fromSpec.display) → ft")
        }

        let maxDecimals = abs(outValue) >= 100 ? 2 : (abs(outValue) >= 1 ? 3 : 4)
        let outText = formatNumber(outValue, maxDecimals: maxDecimals, fixedDecimals: nil)
        return ("\(outText) \(toSpec.display)", "\(inText) \(fromSpec.display) → \(toSpec.display)\(extraNote)")
    }

    // MARK: Safe Recursive-Descent Math Evaluator (Zero NSExpression)

    private enum MathToken: Equatable {
        case number(Double)
        case op(Character)
        case lparen
        case rparen
        case ident(String)
    }

    private static func evaluateMath(_ raw: String) -> (result: String, detail: String)? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasSuffix("=") {
            cleaned.removeLast()
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleaned.isEmpty else { return nil }

        cleaned = cleaned
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "pi")

        guard let tokens = tokenizeMath(cleaned), !tokens.isEmpty else { return nil }

        // Require at least one operator, constant, or function so plain numbers don't echo redundantly.
        let hasComputation = tokens.contains { token in
            switch token {
            case .op, .ident: return true
            default: return false
            }
        }
        guard hasComputation else { return nil }

        var parser = MathParser(tokens: tokens)
        guard let value = parser.parseExpression(),
              parser.isAtEnd,
              value.isFinite else {
            return nil
        }

        let formatted = formatMathResult(value)
        return (formatted, cleaned)
    }

    private static func tokenizeMath(_ input: String) -> [MathToken]? {
        var tokens: [MathToken] = []
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace {
                i += 1
                continue
            }
            if ch.isNumber || ch == "." {
                var numStr = ""
                var dotCount = 0
                while i < chars.count && (chars[i].isNumber || chars[i] == "." || chars[i] == ",") {
                    if chars[i] == "," {
                        i += 1
                        continue
                    }
                    if chars[i] == "." {
                        dotCount += 1
                        if dotCount > 1 { return nil }
                    }
                    numStr.append(chars[i])
                    i += 1
                }
                guard let number = Double(numStr), number.isFinite else { return nil }
                tokens.append(.number(number))
                continue
            }
            if ch.isLetter {
                var word = ""
                while i < chars.count && chars[i].isLetter {
                    word.append(chars[i].lowercased())
                    i += 1
                }
                guard word == "pi" || word == "sqrt" || word == "e" else { return nil }
                tokens.append(.ident(word))
                continue
            }
            switch ch {
            case "+", "-", "*", "/", "%", "^":
                tokens.append(.op(ch))
            case "(":
                tokens.append(.lparen)
            case ")":
                tokens.append(.rparen)
            default:
                return nil
            }
            i += 1
        }

        return tokens
    }

    private struct MathParser {
        let tokens: [MathToken]
        var index = 0
        var depth = 0
        private static let maxDepth = 64

        var isAtEnd: Bool { index >= tokens.count }
        private var current: MathToken? { isAtEnd ? nil : tokens[index] }

        mutating func parseExpression() -> Double? {
            guard depth < Self.maxDepth else { return nil }
            depth += 1
            defer { depth -= 1 }

            guard var left = parseTerm() else { return nil }
            while let token = current {
                if case .op("+") = token {
                    index += 1
                    guard let right = parseTerm() else { return nil }
                    left += right
                } else if case .op("-") = token {
                    index += 1
                    guard let right = parseTerm() else { return nil }
                    left -= right
                } else {
                    break
                }
                if !left.isFinite { return nil }
            }
            return left
        }

        private mutating func parseTerm() -> Double? {
            guard var left = parseUnary() else { return nil }
            while let token = current {
                if case .op("*") = token {
                    index += 1
                    guard let right = parseUnary() else { return nil }
                    left *= right
                } else if case .op("/") = token {
                    index += 1
                    guard let right = parseUnary(), right != 0 else { return nil }
                    left /= right
                } else if case .op("%") = token {
                    index += 1
                    guard let right = parseUnary(), right != 0 else { return nil }
                    left = left.truncatingRemainder(dividingBy: right)
                } else {
                    break
                }
                if !left.isFinite { return nil }
            }
            return left
        }

        private mutating func parseUnary() -> Double? {
            guard depth < Self.maxDepth else { return nil }
            if case .op("+") = current {
                index += 1
                depth += 1
                defer { depth -= 1 }
                return parseUnary()
            }
            if case .op("-") = current {
                index += 1
                depth += 1
                defer { depth -= 1 }
                guard let value = parseUnary() else { return nil }
                return -value
            }
            return parsePower()
        }

        private mutating func parsePower() -> Double? {
            guard depth < Self.maxDepth else { return nil }
            depth += 1
            defer { depth -= 1 }

            guard let base = parsePrimary() else { return nil }
            if case .op("^") = current {
                index += 1
                guard let exponent = parseUnary(),
                      exponent.isFinite,
                      abs(exponent) <= 1000.0 else {
                    return nil
                }
                let result = pow(base, exponent)
                return result.isFinite ? result : nil
            }
            return base
        }

        private mutating func parsePrimary() -> Double? {
            guard let token = current else { return nil }
            switch token {
            case .number(let val):
                index += 1
                return val
            case .lparen:
                index += 1
                guard let val = parseExpression(), case .rparen = current else { return nil }
                index += 1
                return val
            case .ident("pi"):
                index += 1
                return Double.pi
            case .ident("e"):
                index += 1
                return exp(1.0)
            case .ident("sqrt"):
                index += 1
                guard case .lparen = current else { return nil }
                index += 1
                guard let val = parseExpression(), val >= 0, case .rparen = current else { return nil }
                index += 1
                let root = sqrt(val)
                return root.isFinite ? root : nil
            default:
                return nil
            }
        }
    }

    // MARK: Formatting & Regex Helpers

    private static func formatNumber(_ value: Double, maxDecimals: Int, fixedDecimals: Int?) -> String {
        let key = "\(fixedDecimals ?? -1):\(maxDecimals)"
        let clean = abs(value) < 1e-12 ? 0 : value

        formatterLock.lock()
        defer { formatterLock.unlock() }
        let formatter: NumberFormatter
        if let existing = cachedNumberFormatters[key] {
            formatter = existing
        } else {
            let created = NumberFormatter()
            created.locale = Locale(identifier: "en_US_POSIX")
            created.numberStyle = .decimal
            created.usesGroupingSeparator = true
            if let fixed = fixedDecimals {
                created.minimumFractionDigits = fixed
                created.maximumFractionDigits = fixed
            } else {
                created.minimumFractionDigits = 0
                created.maximumFractionDigits = maxDecimals
            }
            cachedNumberFormatters[key] = created
            formatter = created
        }
        return formatter.string(from: NSNumber(value: clean)) ?? String(format: "%.\(maxDecimals)f", clean)
    }

    private static func formatMathResult(_ value: Double) -> String {
        let clean = abs(value) < 1e-12 ? 0 : value
        if abs(clean) >= 1e12 || (clean != 0 && abs(clean) < 1e-7) {
            return String(format: "%.6g", clean)
        }
        let rounded = (clean * 1_000_000_000.0).rounded() / 1_000_000_000.0
        return formatNumber(rounded, maxDecimals: 6, fixedDecimals: nil)
    }

    private static func firstRegexMatch(regex: NSRegularExpression?, in input: String) -> [String]? {
        guard let regex else { return nil }
        let range = NSRange(input.startIndex..., in: input)
        guard let match = regex.firstMatch(in: input, options: [], range: range) else {
            return nil
        }
        var groups: [String] = []
        groups.reserveCapacity(match.numberOfRanges)
        for idx in 0..<match.numberOfRanges {
            let groupRange = match.range(at: idx)
            if groupRange.location == NSNotFound {
                groups.append("")
            } else if let swiftRange = Range(groupRange, in: input) {
                groups.append(String(input[swiftRange]))
            } else {
                groups.append("")
            }
        }
        return groups
    }
}

private final class QuickConvertFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

final class NotchConvertBarItem: CustomButtonTouchBarItem, NSPopoverDelegate, NSWindowDelegate {
    private var popover: NSPopover?
    private var floatingPanel: QuickConvertFloatingPanel?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = extraWidgetAttributedTitle("Convert")
        image = extraWidgetSymbol("arrow.left.arrow.right", description: "Quick Convert", size: 13.5)
        view.toolTip = "Quick Convert. Time zones, currencies, units and math."
        view.setAccessibilityLabel("Quick Convert")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        floatingPanel?.delegate = nil
        floatingPanel?.close()
    }

    private func togglePopover() {
        // On physical Touch Bar, anchor a floating NSPanel near the top of the main screen
        // instead of attaching an NSPopover to the off-screen DFR Touch Bar window.
        guard view.window is StudioSimulator else {
            toggleFloatingPanel()
            return
        }

        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }

        let vc = QuickConvertPopoverViewController()
        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        vc.hostPopover = pop
        popover = pop
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .textInput)
    }

    private func toggleFloatingPanel() {
        if let panel = floatingPanel, panel.isVisible {
            panel.close()
            return
        }

        let panelSize = NSSize(width: NotchPopoverStyle.standardWidth, height: 196)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: round(screenFrame.midX - panelSize.width / 2),
            y: round(screenFrame.maxY - panelSize.height - 28)
        )

        let panel = QuickConvertFloatingPanel(
            contentRect: NSRect(origin: origin, size: panelSize),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        // As a glass pop-up: the window's own zoom would scale the glass.
        if NotchGlass.isOn { panel.animationBehavior = .none }
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = NSColor(white: 0.09, alpha: 1.0)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let vc = QuickConvertPopoverViewController { [weak panel] in
            panel?.close()
        }
        vc.hostWindow = panel
        panel.contentViewController = vc
        panel.setContentSize(panelSize)
        floatingPanel = panel

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popover = nil
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if let panel = floatingPanel, notification.object as? NSWindow === panel {
            panel.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let panel = floatingPanel, notification.object as? NSWindow === panel {
            panel.delegate = nil
            floatingPanel = nil
        }
    }
}

final class QuickConvertPopoverViewController: NSViewController, NSSearchFieldDelegate {
    private enum PanelMode {
        case convert
        case clocks
    }

    weak var hostPopover: NSPopover?
    weak var hostWindow: NSWindow?
    private var mode: PanelMode = .convert
    private let convertModeButton = NotchPopoverStyle.makeActionButton(title: "Convert", style: .compact)
    private let clocksModeButton = NotchPopoverStyle.makeActionButton(title: "Clocks", style: .compact)
    private let convertContainer = NSStackView()
    private let clocksContainer = NSStackView()

    private let searchField = FirstMouseSearchField.make()
    private let resultCard = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.containerRadius)
    private let resultValueLabel = NSTextField(labelWithString: "")
    private let resultDetailLabel = NSTextField(labelWithString: "")
    private let copyButton = NotchPopoverStyle.makeActionButton(title: "Copy", style: .compact)
    private let examplesContainer = NSStackView()
    private let emptyHintLabel = NSTextField(labelWithString: "Try: 100 USD to EUR or 24px to rem")
    private let worldClockGrid = NSStackView()
    private let cssRow = NSStackView()
    private var cssRootButtons: [Int: FirstMouseButton] = [:]
    private let fxRow = NSStackView()
    private let rateStatusPill = NSTextField(labelWithString: "")
    private let refreshRatesButton = NotchPopoverStyle.makeActionButton(title: "Refresh", style: .compact)

    private let onEscape: (() -> Void)?
    private var currentResultText: String?
    private var isFetchingRates = false
    private var copyFeedbackWorkItem: DispatchWorkItem?
    private var clockTimer: Timer?

    private static let exampleQueries: [String] = [
        "100 USD → EUR",
        "24px → rem",
        "3pm PST → NZST",
        "72F → C",
    ]
    private static let cssRootPresets: [Int] = [10, 14, 16, 18]

    init(onEscape: (() -> Void)? = nil) {
        self.onEscape = onEscape
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        copyFeedbackWorkItem?.cancel()
        stopClockTimer()
    }

    override func loadView() {
        let width: CGFloat = NotchPopoverStyle.standardWidth
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 196))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        convertModeButton.target = self
        convertModeButton.action = #selector(selectConvertMode)
        convertModeButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true

        clocksModeButton.target = self
        clocksModeButton.action = #selector(selectClocksMode)
        clocksModeButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true

        let modeStack = NSStackView(views: NotchPopoverStyle.choices([convertModeButton, clocksModeButton]))
        modeStack.orientation = .horizontal
        modeStack.alignment = .centerY
        modeStack.spacing = 4

        let header = NotchPopoverStyle.makeHeader(
            title: "Quick Convert",
            trailingViews: [modeStack],
            showsDivider: true
        )
        root.addSubview(header)

        // Convert Mode Content
        convertContainer.orientation = .vertical
        convertContainer.alignment = NotchGlass.isOn ? .centerX : .leading
        convertContainer.spacing = NotchPopoverStyle.sectionSpacing
        convertContainer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(convertContainer)

        searchField.placeholderString = "Try: 100 USD to EUR or 24px to rem"
        searchField.font = NotchPopoverStyle.bodyFont
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.heightAnchor.constraint(equalToConstant: 26).isActive = true
        convertContainer.addArrangedSubview(searchField)
        searchField.widthAnchor.constraint(equalTo: convertContainer.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset).isActive = true

        // Result card (concentric 14pt containerRadius + 6pt compactRadius button at 8pt inset)
        resultCard.layer?.borderWidth = 1.0
        resultCard.layer?.borderColor = NotchPopoverStyle.outline(extraWidgetAccent.withAlphaComponent(0.35)).cgColor
        resultCard.isHidden = true

        resultValueLabel.font = extraWidgetRoundedFont(size: 19, weight: .semibold)
        resultValueLabel.textColor = NotchPopoverStyle.primaryText
        resultValueLabel.lineBreakMode = .byTruncatingTail
        resultValueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        resultValueLabel.translatesAutoresizingMaskIntoConstraints = false
        resultCard.addSubview(resultValueLabel)

        resultDetailLabel.font = NotchPopoverStyle.secondaryFont
        resultDetailLabel.textColor = NotchPopoverStyle.secondaryText
        resultDetailLabel.lineBreakMode = .byTruncatingMiddle
        resultDetailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        resultDetailLabel.translatesAutoresizingMaskIntoConstraints = false
        resultCard.addSubview(resultDetailLabel)

        copyButton.target = self
        copyButton.action = #selector(handleCopy)
        NotchPopoverStyle.styleActionButton(copyButton, style: .primary)
        resultCard.addSubview(copyButton)

        NSLayoutConstraint.activate([
            resultCard.heightAnchor.constraint(equalToConstant: NotchGlass.isOn ? 54 : 60),
            resultValueLabel.topAnchor.constraint(equalTo: resultCard.topAnchor, constant: 10),
            resultValueLabel.leadingAnchor.constraint(equalTo: resultCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(12)),
            resultValueLabel.trailingAnchor.constraint(lessThanOrEqualTo: copyButton.leadingAnchor, constant: -8),
            resultDetailLabel.topAnchor.constraint(equalTo: resultValueLabel.bottomAnchor, constant: 2),
            resultDetailLabel.leadingAnchor.constraint(equalTo: resultCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(12)),
            resultDetailLabel.trailingAnchor.constraint(lessThanOrEqualTo: copyButton.leadingAnchor, constant: -8),
            copyButton.centerYAnchor.constraint(equalTo: resultCard.centerYAnchor),
            copyButton.trailingAnchor.constraint(equalTo: resultCard.trailingAnchor, constant: -8),
            copyButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 60),
            copyButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.actionButtonHeight),
        ])
        convertContainer.addArrangedSubview(resultCard)
        resultCard.widthAnchor.constraint(equalTo: convertContainer.widthAnchor).isActive = true

        // Empty-state example chips (2x2 grid)
        examplesContainer.orientation = .vertical
        examplesContainer.spacing = 6
        examplesContainer.alignment = .leading
        examplesContainer.translatesAutoresizingMaskIntoConstraints = false

        var idx = 0
        while idx < Self.exampleQueries.count {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false
            for col in 0..<2 {
                guard idx + col < Self.exampleQueries.count else { continue }
                let example = Self.exampleQueries[idx + col]
                let chip = NotchPopoverStyle.makeActionButton(
                    title: example,
                    style: .compact,
                    target: self,
                    action: #selector(handleExampleTapped(_:))
                )
                chip.identifier = NSUserInterfaceItemIdentifier(example)
                chip.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true
                row.addArrangedSubview(chip)
            }
            examplesContainer.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: examplesContainer.widthAnchor).isActive = true
            idx += 2
        }
        convertContainer.addArrangedSubview(examplesContainer)
        examplesContainer.widthAnchor.constraint(equalTo: convertContainer.widthAnchor).isActive = true

        emptyHintLabel.font = NotchPopoverStyle.secondaryFont
        emptyHintLabel.textColor = NotchPopoverStyle.mutedHintText
        emptyHintLabel.alignment = .center
        emptyHintLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyHintLabel.isHidden = true
        convertContainer.addArrangedSubview(emptyHintLabel)
        emptyHintLabel.widthAnchor.constraint(equalTo: convertContainer.widthAnchor).isActive = true

        // Contextual CSS root bar (shown ONLY for px/rem/em queries)
        cssRow.orientation = .horizontal
        cssRow.spacing = 5
        cssRow.alignment = .centerY
        cssRow.translatesAutoresizingMaskIntoConstraints = false
        cssRow.isHidden = true

        let cssLabel = NSTextField(labelWithString: "Base text size:")
        cssLabel.font = NotchPopoverStyle.secondaryFont
        cssLabel.textColor = NotchPopoverStyle.secondaryText
        cssRow.addArrangedSubview(cssLabel)

        for preset in Self.cssRootPresets {
            let btn = NotchPopoverStyle.makeActionButton(
                title: "\(preset)px",
                style: .compact,
                target: self,
                action: #selector(handleCSSRootTapped(_:))
            )
            btn.tag = preset
            btn.layer?.cornerRadius = NotchPopoverStyle.compactRadius
            btn.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true
            btn.widthAnchor.constraint(equalToConstant: 44).isActive = true
            cssRootButtons[preset] = btn
            cssRow.addArrangedSubview(btn)
        }
        let cssSpacer = NSView()
        cssSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        cssRow.addArrangedSubview(cssSpacer)
        convertContainer.addArrangedSubview(cssRow)
        cssRow.widthAnchor.constraint(equalTo: convertContainer.widthAnchor).isActive = true

        // Contextual currency rate status bar (shown ONLY for currency queries)
        fxRow.orientation = .horizontal
        fxRow.alignment = .centerY
        fxRow.spacing = 6
        fxRow.translatesAutoresizingMaskIntoConstraints = false
        fxRow.isHidden = true

        rateStatusPill.font = NSFont.systemFont(ofSize: 10, weight: NotchPopoverStyle.weight(.medium))
        rateStatusPill.wantsLayer = true
        rateStatusPill.layer?.cornerRadius = NotchPopoverStyle.compactRadius
        rateStatusPill.layer?.cornerCurve = .continuous
        rateStatusPill.alignment = .center
        rateStatusPill.translatesAutoresizingMaskIntoConstraints = false
        rateStatusPill.heightAnchor.constraint(equalToConstant: 20).isActive = true

        let fxSpacer = NSView()
        fxSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        refreshRatesButton.layer?.cornerRadius = NotchPopoverStyle.compactRadius
        refreshRatesButton.target = self
        refreshRatesButton.action = #selector(handleRefreshRates)
        refreshRatesButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true

        fxRow.addArrangedSubview(rateStatusPill)
        fxRow.addArrangedSubview(fxSpacer)
        fxRow.addArrangedSubview(refreshRatesButton)
        convertContainer.addArrangedSubview(fxRow)
        fxRow.widthAnchor.constraint(equalTo: convertContainer.widthAnchor).isActive = true

        // World Clocks Mode Content
        clocksContainer.orientation = .vertical
        clocksContainer.alignment = .leading
        clocksContainer.spacing = 6
        clocksContainer.translatesAutoresizingMaskIntoConstraints = false
        clocksContainer.isHidden = true
        root.addSubview(clocksContainer)

        worldClockGrid.orientation = .vertical
        worldClockGrid.spacing = 5
        worldClockGrid.alignment = .leading
        worldClockGrid.translatesAutoresizingMaskIntoConstraints = false
        clocksContainer.addArrangedSubview(worldClockGrid)
        worldClockGrid.widthAnchor.constraint(equalTo: clocksContainer.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            convertContainer.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            convertContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            convertContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            convertContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),

            clocksContainer.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            clocksContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            clocksContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            clocksContainer.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -inset),
        ])

        view = root
        updateModeUI()
        rebuildWorldClocks()
        updateCSSRootButtons()
        updateRateStatusUI()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        updatePreferredSize()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        rebuildWorldClocks()
        updateRateStatusUI()
        updatePreferredSize()
        if mode == .convert {
            stopClockTimer()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                NSApp.activate(ignoringOtherApps: true)
                self.view.window?.makeKey()
                self.view.window?.makeFirstResponder(self.searchField)
            }
        } else {
            scheduleNextClockTick()
        }
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        stopClockTimer()
    }

    private func scheduleNextClockTick() {
        stopClockTimer()
        guard mode == .clocks, isViewLoaded, view.window?.isVisible == true else { return }
        let now = Date()
        let cal = Calendar.current
        let second = Double(cal.component(.second, from: now))
        let nanosecond = Double(cal.component(.nanosecond, from: now))
        let delay = max(1.0, 60.0 - (second + nanosecond / 1_000_000_000.0) + 0.05)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.clockTimer = nil
            guard self.mode == .clocks, self.isViewLoaded, self.view.window?.isVisible == true else { return }
            self.rebuildWorldClocks()
            self.scheduleNextClockTick()
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    private func stopClockTimer() {
        clockTimer?.invalidate()
        clockTimer = nil
    }

    private func updatePreferredSize() {
        guard isViewLoaded else { return }
        let width = NotchPopoverStyle.standardWidth
        let inset = NotchPopoverStyle.contentInset
        let section = NotchPopoverStyle.sectionSpacing
        let bodyHeight: CGFloat
        if mode == .convert {
            var h: CGFloat = 26 // searchField
            if !resultCard.isHidden {
                h += section + (NotchGlass.isOn ? 54 : 60)
            } else if !examplesContainer.isHidden {
                h += section + 58 // 2×26 + 6
            } else if !emptyHintLabel.isHidden {
                h += section + 18
            }
            if !cssRow.isHidden {
                h += section + 22
            }
            if !fxRow.isHidden {
                h += section + 22
            }
            bodyHeight = h
        } else {
            let entryCount = max(1, BrimQuickConverter.worldClockComparison().count)
            let rows = (entryCount + 2) / 3
            bodyHeight = CGFloat(rows) * NotchPopoverStyle.tallLine(42) + CGFloat(max(0, rows - 1)) * 5
        }
        let totalHeight = ceil(NotchPopoverStyle.headerHeight + inset + bodyHeight + inset)
        NotchPopoverStyle.updatePopoverSize(
            for: self,
            popover: hostPopover,
            width: width,
            height: totalHeight
        )
        if let window = hostWindow ?? (view.window as? QuickConvertFloatingPanel) {
            let targetContentSize = NSSize(width: width, height: totalHeight)
            let currentContentSize = window.contentLayoutRect.size
            if abs(currentContentSize.width - targetContentSize.width) > 0.5 || abs(currentContentSize.height - targetContentSize.height) > 0.5 {
                let topY = window.frame.maxY
                let newFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: targetContentSize)).size
                let newFrame = NSRect(x: window.frame.origin.x, y: topY - newFrameSize.height, width: newFrameSize.width, height: newFrameSize.height)
                window.setFrame(newFrame, display: true, animate: false)
            }
        }
    }

    private func updateModeUI() {
        let isConvert = mode == .convert
        convertContainer.isHidden = !isConvert
        clocksContainer.isHidden = isConvert
        NotchPopoverStyle.styleActionButton(convertModeButton, style: .compact, active: isConvert)
        NotchPopoverStyle.styleActionButton(clocksModeButton, style: .compact, active: !isConvert)
        if !isConvert {
            rebuildWorldClocks()
            scheduleNextClockTick()
        } else {
            stopClockTimer()
        }
        updatePreferredSize()
    }

    @objc private func selectConvertMode() {
        mode = .convert
        updateModeUI()
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKey()
        view.window?.makeFirstResponder(searchField)
    }

    @objc private func selectClocksMode() {
        mode = .clocks
        updateModeUI()
    }

    private func setCopyButtonTitle(_ title: String) {
        copyButton.title = title
        NotchPopoverStyle.styleActionButton(copyButton, style: .primary)
    }

    private func setRefreshButtonTitle(_ title: String) {
        refreshRatesButton.title = title
        NotchPopoverStyle.styleActionButton(refreshRatesButton, style: .compact, active: false)
    }

    private func updateCSSRootButtons() {
        let currentRoot = Int(BrimQuickConverter.cssRootPx.rounded())
        for (preset, btn) in cssRootButtons {
            NotchPopoverStyle.styleActionButton(btn, style: .compact, active: preset == currentRoot)
        }
    }

    private func rebuildWorldClocks() {
        worldClockGrid.arrangedSubviews.forEach {
            worldClockGrid.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let entries = BrimQuickConverter.worldClockComparison()
        let columns = 3
        var idx = 0
        while idx < entries.count {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false

            for col in 0..<columns {
                guard idx + col < entries.count else { continue }
                let entry = entries[idx + col]
                let card = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.controlRadius)

                let cityLabel = NSTextField(labelWithString: "\(entry.label) · \(entry.offset)")
                cityLabel.font = NSFont.systemFont(ofSize: 9, weight: NotchPopoverStyle.weight(.medium))
                cityLabel.textColor = NotchPopoverStyle.secondaryText
                cityLabel.lineBreakMode = .byTruncatingTail
                cityLabel.translatesAutoresizingMaskIntoConstraints = false

                let timeLabel = NSTextField(labelWithString: entry.time)
                timeLabel.font = NotchPopoverStyle.monoMetricFont
                timeLabel.textColor = NotchPopoverStyle.primaryText
                timeLabel.translatesAutoresizingMaskIntoConstraints = false

                card.addSubview(cityLabel)
                card.addSubview(timeLabel)
                NSLayoutConstraint.activate([
                    card.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.tallLine(42)),
                    cityLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: NotchGlass.isOn ? 7 : 6),
                    cityLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
                    cityLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
                    timeLabel.topAnchor.constraint(equalTo: cityLabel.bottomAnchor, constant: 2),
                    timeLabel.leadingAnchor.constraint(equalTo: cityLabel.leadingAnchor),
                ])

                row.addArrangedSubview(card)
            }

            worldClockGrid.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: worldClockGrid.widthAnchor).isActive = true
            idx += columns
        }
    }

    private func updateRateStatusUI() {
        let status = BrimQuickConverter.rateStatus()
        let color: NSColor = status.isStale ? .systemOrange : .systemGreen
        if status.isStale {
            NotchPopoverStyle.warn(rateStatusPill, "  \(status.label)  ", NotchPopoverStyle.state(.systemOrange, dot: true))
        } else {
            rateStatusPill.stringValue = "  \(status.label)  "
            rateStatusPill.textColor = NotchPopoverStyle.secondaryText
            if NotchGlass.isOn { rateStatusPill.setAccessibilityValue(rateStatusPill.stringValue) }
        }
        // On glass a warning has no tinted box: its dot says it.
        rateStatusPill.layer?.backgroundColor = color.withAlphaComponent(NotchGlass.isOn && status.isStale ? 0 : 0.14).cgColor
        rateStatusPill.layer?.borderWidth = NotchPopoverStyle.separatorHeight
        rateStatusPill.layer?.borderColor = NotchPopoverStyle.outline(color.withAlphaComponent(NotchGlass.isOn && status.isStale ? 0 : 0.40)).cgColor
    }

    private func updateEvaluation() {
        let query = searchField.stringValue
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            currentResultText = nil
            resultCard.isHidden = true
            emptyHintLabel.isHidden = true
            examplesContainer.isHidden = false
            cssRow.isHidden = true
            fxRow.isHidden = true
            updatePreferredSize()
            return
        }

        examplesContainer.isHidden = true
        cssRow.isHidden = !BrimQuickConverter.isCSSUnitQuery(trimmed)
        fxRow.isHidden = !BrimQuickConverter.isCurrencyQuery(trimmed)

        if let answer = BrimQuickConverter.evaluate(trimmed) {
            currentResultText = answer.result
            resultValueLabel.stringValue = answer.result
            resultDetailLabel.stringValue = answer.detail
            resultCard.isHidden = false
            emptyHintLabel.isHidden = true
        } else {
            currentResultText = nil
            resultCard.isHidden = true
            emptyHintLabel.isHidden = false
        }
        updatePreferredSize()
    }

    private func copyCurrentResult() {
        guard let text = currentResultText, !text.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)

        copyFeedbackWorkItem?.cancel()
        setCopyButtonTitle("Copied ✓")
        let item = DispatchWorkItem { [weak self] in
            self?.setCopyButtonTitle("Copy")
        }
        copyFeedbackWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: item)
    }

    func controlTextDidChange(_ obj: Notification) {
        NotchPopoverRegistry.shared.recordTypingActivity()
        updateEvaluation()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if currentResultText != nil {
                copyCurrentResult()
                return true
            }
        } else if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            // Escape clears what was typed, then closes. The floating panel closes at once.
            if let onEscape {
                onEscape()
            } else if !closeInnerStep() {
                hostPopover?.performClose(nil)
            }
            return true
        }
        return false
    }

    func closeInnerStep() -> Bool {
        guard !searchField.stringValue.isEmpty else { return false }
        searchField.stringValue = ""
        updateEvaluation()
        return true
    }

    @objc private func handleCopy() {
        copyCurrentResult()
    }

    @objc private func handleCSSRootTapped(_ sender: NSButton) {
        BrimQuickConverter.cssRootPx = Double(sender.tag)
        updateCSSRootButtons()
        updateEvaluation()
    }

    @objc private func handleRefreshRates() {
        guard !isFetchingRates else { return }
        isFetchingRates = true
        refreshRatesButton.isEnabled = false
        setRefreshButtonTitle("Updating…")

        BrimQuickConverter.fetchLiveRates { [weak self] updatedRates in
            guard let self else { return }
            self.isFetchingRates = false
            self.refreshRatesButton.isEnabled = true
            self.setRefreshButtonTitle("Refresh Rates")
            self.updateRateStatusUI()
            if updatedRates != nil {
                self.updateEvaluation()
            } else {
                NotchPopoverStyle.warn(self.rateStatusPill, "  Offline · using saved rates  ", NotchPopoverStyle.state(.systemOrange, dot: true))
            }
        }
    }

    @objc private func handleExampleTapped(_ sender: NSButton) {
        guard let query = sender.identifier?.rawValue else { return }
        searchField.stringValue = query
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKey()
        view.window?.makeFirstResponder(searchField)
        updateEvaluation()
    }
}
