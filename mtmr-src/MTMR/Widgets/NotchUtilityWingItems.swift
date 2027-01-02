//
//  NotchUtilityWingItems.swift
//  MTMR
//

import AVFoundation
import Cocoa
import ImageIO
import ScriptingBridge
import UniformTypeIdentifiers

// MARK: - Shared Styling Helpers

private var notchWingAccent: NSColor { NotchPalette.current.rim }

private func notchWingAttributedTitle(_ text: String, color: NSColor = NSColor(white: 1.0, alpha: 0.94)) -> NSAttributedString {
    let attrs: [NSAttributedString.Key: Any] = [
        .foregroundColor: color,
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .baselineOffset: 0.5,
    ]
    let attributed = NSMutableAttributedString(string: text, attributes: attrs)
    attributed.setAlignment(.center, range: NSRange(location: 0, length: attributed.length))
    return attributed
}

private func notchWingSymbol(_ name: String, description: String, size: CGFloat = 15, color: NSColor? = nil) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: description) else {
        return nil
    }
    var configured = base
    if let color {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        configured = base.withSymbolConfiguration(config) ?? base
        configured.isTemplate = false
    } else {
        configured.size = NSSize(width: size, height: size)
        configured.isTemplate = true
    }
    return configured
}

// MARK: - 1. Camera Mirror (Zero Idle CPU/GPU)

final class NotchMirrorBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.symbol = "web.camera.fill"
        return readout
    }

    private var popover: NSPopover?
    private weak var mirrorVC: NotchMirrorPopoverViewController?
    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var sessionGeneration: UInt64 = 0
    private let sessionQueue = DispatchQueue(label: "nz.caylum.brim.notchMirror", qos: .userInitiated)

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        image = notchWingSymbol("person.crop.circle", description: "Camera Mirror", size: 16)
        view.toolTip = "Camera Mirror (starts camera only while open)"
        view.setAccessibilityLabel("Camera Mirror")
        setWidth(value: 34)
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
        stopAndReleaseSession()
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        let vc = NotchMirrorPopoverViewController()
        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        // Explicit media aspect-ratio width exception (4:3 camera preview viewport).
        pop.contentSize = NSSize(width: 264, height: 198)
        pop.contentViewController = vc

        popover = pop
        mirrorVC = vc
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .cameraPreview)
        authorizeAndStartCamera(in: vc)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            guard closed === popover else { return }
        }
        stopAndReleaseSession()
        mirrorVC = nil
        popover = nil
    }

    private func authorizeAndStartCamera(in vc: NotchMirrorPopoverViewController) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            startCameraSession(in: vc)
        case .notDetermined:
            guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
                vc.showMessage(
                    "Camera permission description is not configured.\nAdd NSCameraUsageDescription to Info.plist to enable Mirror.",
                    showSettingsButton: false
                )
                return
            }
            vc.showMessage("Requesting camera access…", showSettingsButton: false)
            let gen = sessionGeneration
            let pop = popover
            NotchApprovalHold.begin()
            NotchApprovalHold.protectPopover(pop, during: true)
            AVCaptureDevice.requestAccess(for: .video) { [weak self, weak vc, weak pop] granted in
                DispatchQueue.main.async {
                    NotchApprovalHold.protectPopover(self?.popover ?? pop, during: false)
                    NotchApprovalHold.end()
                    guard let self, let vc,
                          self.sessionGeneration == gen,
                          self.popover?.isShown == true,
                          self.mirrorVC === vc else { return }
                    if granted {
                        self.startCameraSession(in: vc)
                    } else {
                        vc.showMessage(
                            "Camera access is denied.\nEnable it in System Settings → Privacy & Security → Camera.",
                            showSettingsButton: true
                        )
                    }
                }
            }
        case .denied, .restricted:
            vc.showMessage(
                "Camera access is denied.\nEnable it in System Settings → Privacy & Security → Camera.",
                showSettingsButton: true
            )
        @unknown default:
            vc.showMessage("Camera is unavailable on this Mac.", showSettingsButton: false)
        }
    }

    private func startCameraSession(in vc: NotchMirrorPopoverViewController) {
        stopAndReleaseSession()
        let gen = sessionGeneration
        vc.showMessage("Starting camera…", showSettingsButton: false)

        sessionQueue.async { [weak self, weak vc] in
            guard let self else { return }
            guard let device = AVCaptureDevice.default(for: .video) else {
                DispatchQueue.main.async { [weak self, weak vc] in
                    guard let self, self.sessionGeneration == gen else { return }
                    vc?.showMessage("No camera detected.", showSettingsButton: false)
                }
                return
            }

            let session = AVCaptureSession()
            session.beginConfiguration()
            if session.canSetSessionPreset(.medium) {
                session.sessionPreset = .medium
            }
            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(input) else {
                    session.commitConfiguration()
                    DispatchQueue.main.async { [weak self, weak vc] in
                        guard let self, self.sessionGeneration == gen else { return }
                        vc?.showMessage("Could not connect to camera input.", showSettingsButton: false)
                    }
                    return
                }
                session.addInput(input)
            } catch {
                session.commitConfiguration()
                DispatchQueue.main.async { [weak self, weak vc] in
                    guard let self, self.sessionGeneration == gen else { return }
                    vc?.showMessage("Camera error: \(error.localizedDescription)", showSettingsButton: false)
                }
                return
            }
            session.commitConfiguration()

            var shouldStart = false
            DispatchQueue.main.sync { [weak self, weak vc] in
                guard let self,
                      let vc,
                      self.sessionGeneration == gen,
                      self.popover?.isShown == true,
                      self.mirrorVC === vc else {
                    return
                }
                let layer = AVCaptureVideoPreviewLayer(session: session)
                layer.videoGravity = .resizeAspectFill
                if let connection = layer.connection, connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = true
                }
                self.captureSession = session
                self.previewLayer = layer
                vc.attachPreviewLayer(layer)
                shouldStart = true
            }

            if shouldStart {
                session.startRunning()
            } else {
                session.inputs.forEach { session.removeInput($0) }
            }
        }
    }

    private func stopAndReleaseSession() {
        sessionGeneration &+= 1
        let session = captureSession
        captureSession = nil

        if let layer = previewLayer {
            layer.session = nil
            layer.removeFromSuperlayer()
            previewLayer = nil
        }

        guard let session else { return }
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
            session.inputs.forEach { session.removeInput($0) }
        }
    }
}

final class NotchMirrorPopoverViewController: NSViewController {
    private let containerView = NSView()
    private let previewHostView = NSView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let settingsButton = FirstMouseButton(title: "Open Settings", target: nil, action: nil)
    private lazy var settingsLine = NotchPopoverStyle.makeDivider()

    override func loadView() {
        containerView.frame = NSRect(x: 0, y: 0, width: 264, height: 198)
        containerView.wantsLayer = true
        if NotchGlass.isOn { NotchPopoverStyle.surface(containerView) }
        else { containerView.layer?.backgroundColor = NSColor(white: 0.08, alpha: 1.0).cgColor }

        let margin = NotchGlass.isOn ? NotchPopoverStyle.textInset : 8
        previewHostView.frame = containerView.bounds.insetBy(dx: margin, dy: margin)
        previewHostView.autoresizingMask = [.width, .height]
        previewHostView.wantsLayer = true
        previewHostView.layer?.cornerRadius = NotchPopoverStyle.groupRadius
        previewHostView.layer?.cornerCurve = .continuous
        previewHostView.layer?.masksToBounds = true
        // Behind the picture, or behind the words that say why there is none.
        previewHostView.layer?.backgroundColor = (NotchGlass.isOn ? NSColor(white: 1.0, alpha: 0.07) : NSColor(white: 0.04, alpha: 1.0)).cgColor
        containerView.addSubview(previewHostView)

        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: NotchPopoverStyle.weight(.medium))
        statusLabel.textColor = NSColor(white: 1.0, alpha: 0.85)
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(statusLabel)

        settingsButton.bezelStyle = .rounded
        settingsButton.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        settingsButton.target = self
        settingsButton.action = #selector(openCameraSettings)
        settingsButton.isHidden = true
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(settingsButton)
        // On glass "Open Settings" is the pop-up's last row, under a hairline.
        NotchPopoverStyle.plainRow(settingsButton)

        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor, constant: NotchGlass.isOn ? -22 : -10),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: containerView.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -20),
        ])
        if NotchGlass.isOn {
            settingsLine.isHidden = true
            containerView.addSubview(settingsLine)
            let edge = NotchPopoverStyle.contentInset
            NSLayoutConstraint.activate([
                settingsButton.heightAnchor.constraint(equalToConstant: 30),
                settingsButton.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: edge),
                settingsButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -edge),
                settingsButton.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -edge),
                settingsLine.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                settingsLine.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                settingsLine.bottomAnchor.constraint(equalTo: settingsButton.topAnchor, constant: -NotchPopoverStyle.sectionSpacing),
            ])
        } else {
            NSLayoutConstraint.activate([
                settingsButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
                settingsButton.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            ])
        }

        view = containerView
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        if let preview = previewHostView.layer?.sublayers?.first as? AVCaptureVideoPreviewLayer {
            preview.frame = previewHostView.bounds
        }
    }

    func showMessage(_ message: String, showSettingsButton: Bool) {
        statusLabel.stringValue = NotchGlass.isOn ? message.replacingOccurrences(of: "\u{2192}", with: ">") : message
        statusLabel.isHidden = false
        settingsButton.isHidden = !showSettingsButton
        makeRoomForSettings()
    }

    /// The picture's place ends above the settings row while there is one.
    private func makeRoomForSettings() {
        guard NotchGlass.isOn else { return }
        settingsLine.isHidden = settingsButton.isHidden
        let margin = NotchPopoverStyle.textInset
        var frame = view.bounds.insetBy(dx: margin, dy: margin)
        if !settingsButton.isHidden {
            let row = NotchPopoverStyle.contentInset + 30 + 2 * NotchPopoverStyle.sectionSpacing + NotchPopoverStyle.separatorHeight
            (frame.origin.y, frame.size.height) = (row, frame.maxY - row)
        }
        previewHostView.frame = frame
    }

    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        statusLabel.isHidden = true
        settingsButton.isHidden = true
        makeRoomForSettings()
        previewHostView.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
        layer.frame = previewHostView.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        previewHostView.layer?.addSublayer(layer)
    }

    @objc private func openCameraSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - 2. Active Profile Pill

// Only the image rotates. The label, hit target and measured width never move.
private final class AllyGreeting: NSAnimation {
    weak var button: NSButton?

    override var currentProgress: NSAnimation.Progress {
        didSet { button?.needsDisplay = true }
    }

    var angle: CGFloat {
        let t = CGFloat(currentProgress)
        guard t > 0.22, t < 1 else { return 0 }
        let phase = (t - 0.22) / 0.78
        return 15 * sin(phase * 2 * .pi) * pow(1 - phase, 2)
    }
}

final class NotchProfileBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.image = BrimIcon.template(size: 21)
        readout.name = title == "Default bar" ? "Default" : title
        readout.detail = "Open Brim"
        return readout
    }

    private let greeting = AllyGreeting(duration: 0.65, animationCurve: .linear)
    var greetingAngle: CGFloat { greeting.angle }

    func greet() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              !greeting.isAnimating else { return }
        greeting.button = view as? NSButton
        greeting.animationBlockingMode = .nonblocking
        greeting.frameRate = 60
        greeting.currentProgress = 0
        greeting.start()
    }

    private var appObserver: NSObjectProtocol?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "Default bar")
        image = BrimIcon.template(size: 19)
        view.setAccessibilityLabel("Profile")
        actions.append(ItemAction(trigger: .singleTap) {
            if let delegate = NSApp.delegate as? AppDelegate {
                delegate.openDesigner(nil)
            } else {
                NotificationCenter.default.post(name: Notification.Name("StudioOpenEditor"), object: nil)
            }
        })

        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshProfileName()
        }

        DispatchQueue.main.async { [weak self] in
            self?.refreshProfileName()
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
            self.appObserver = nil
        }
    }

    func refreshProfileName() {
        let activeProfile = StudioStore.shared.activeProfile
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let displayName: String
        if activeProfile == "default" {
            displayName = "Default bar"
            view.toolTip = "Active profile: Default bar\nClick to open Brim"
        } else if let bundleID, !bundleID.isEmpty {
            if let appName = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName,
               !appName.isEmpty {
                displayName = appName
            } else {
                displayName = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            }
            view.toolTip = "Active profile: \(displayName) (\(bundleID))\nClick to open Brim"
        } else {
            displayName = activeProfile
            view.toolTip = "Active profile: \(displayName)\nClick to open Brim"
        }

        let compact = displayName.count > 16 ? String(displayName.prefix(15)) + "…" : displayName
        attributedTitle = notchWingAttributedTitle(compact)
    }
}

// MARK: - 3. Pin Open Toggle

final class NotchPinBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.symbol = isPinned ? "pin.fill" : "pin"
        readout.name = isPinned ? "Pinned" : "Pin"
        readout.kind = .toggle(isOn: isPinned)
        readout.detail = isPinned ? "Click to let the notch close" : "Keep the notch open"
        return readout
    }

    private var isPinned = false
    private var pinObserver: NSObjectProtocol?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        setWidth(value: 32)
        view.setAccessibilityLabel("Pin Notch")

        actions.append(ItemAction(trigger: .singleTap) {
            NotificationCenter.default.post(name: Notification.Name("StudioSimulatorTogglePin"), object: nil)
        })

        pinObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorPinChanged"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let pinned = (notification.userInfo?["pinned"] as? Bool) ?? false
            self?.updatePinnedState(pinned)
        }

        updatePinnedState(false)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let pinObserver {
            NotificationCenter.default.removeObserver(pinObserver)
            self.pinObserver = nil
        }
    }

    func refreshTint() { if isPinned { updatePinnedState(true) } }

    private func updatePinnedState(_ pinned: Bool) {
        isPinned = pinned
        if pinned {
            image = notchWingSymbol("pin.fill", description: "Pinned", size: 14, color: notchWingAccent)
            backgroundColor = notchWingAccent.withAlphaComponent(0.22)
            view.toolTip = "Notch pinned open (click to unpin)"
        } else {
            image = notchWingSymbol("pin", description: "Pin open", size: 14)
            backgroundColor = nil
            view.toolTip = "Pin Notch"
        }
    }
}

// MARK: - 4. Quick Scratchpad (Multi-Pad, Checklist Preview, Configurable .md Export, Zero Timers)

final class NotchScratchpadBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let index = UserDefaults.standard.integer(forKey: Self.activePadDefaultsKey)
        let pad = UserDefaults.standard.string(forKey: Self.padDefaultsKey(for: index)) ?? ""
        let line = pad.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        if let line { readout.kind = .value(String(line.prefix(40))) }
        readout.detail = line == nil ? "Write a note" : "Open your note"
        return readout
    }

    static let defaultsKey = "nz.caylum.touchbarstudio.scratchpad"
    static let padCount = 3
    static let activePadDefaultsKey = "brim.scratchpad.activePadIndex"
    static let exportMarkdownPathDefaultsKey = "brim.scratchpad.exportMarkdownPath"

    static func padDefaultsKey(for index: Int) -> String {
        let clamped = max(0, min(padCount - 1, index))
        return "brim.scratchpad.pad.\(clamped)"
    }

    private var popover: NSPopover?
    private weak var noteVC: NotchScratchpadPopoverViewController?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = notchWingAttributedTitle("Note")
        image = notchWingSymbol("note.text", description: "Quick Note", size: 14)
        view.toolTip = "Scratchpad"
        view.setAccessibilityLabel("Scratchpad")
        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        noteVC?.persistNow()
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        let vc = NotchScratchpadPopoverViewController(defaultsKey: Self.defaultsKey)
        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentSize = NSSize(width: NotchPopoverStyle.standardWidth, height: 274)
        pop.contentViewController = vc
        vc.hostPopover = pop

        popover = pop
        noteVC = vc
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .textInput)
        vc.focusEditorIfEditing()
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            guard closed === popover else { return }
        }
        noteVC?.persistNow()
        noteVC = nil
        popover = nil
    }
}

/// Sits over a blank pad and lets clicks through to it.
private final class ScratchpadPlaceholder: NSTextField {
    override func hitTest(_: NSPoint) -> NSView? { nil }
}

final class NotchScratchpadPopoverViewController: NSViewController, NSTextViewDelegate {
    private enum Mode {
        case edit
        case checklist
    }

    weak var hostPopover: NSPopover?
    private let legacyDefaultsKey: String
    private var activePadIndex: Int
    private var mode: Mode = .edit

    private let textView = NSTextView()
    private let editorScrollView = NotchFadingScrollView()
    private let checklistContainer = NSView()
    private let checklistScrollView = NotchFadingScrollView()
    private let checklistStack = NSStackView()
    private let addItemField = FirstMouseTextField.make()
    private let placeholderLabel = ScratchpadPlaceholder(labelWithString: "Type a note. It saves as you go.")
    private var tabButtons: [FirstMouseButton] = []
    private let modeToggleButton = NotchPopoverStyle.makeActionButton(
        title: "Checklist",
        symbolName: "checklist",
        style: .compact
    )
    private let copyButton = NotchPopoverStyle.makeActionButton(
        title: "",
        symbolName: "doc.on.doc",
        style: .ghost
    )
    private let clearButton = NotchPopoverStyle.makeActionButton(
        title: "",
        symbolName: "trash",
        style: .ghost
    )
    private let shareExportButton = NotchPopoverStyle.makeActionButton(
        title: "Send To",
        symbolName: "square.and.arrow.up",
        style: .compact
    )
    private let statusLabel = NSTextField(labelWithString: "")
    private var statusResetWorkItem: DispatchWorkItem?
    private var keyMonitor: Any?
    private var checklistLineMapping: [Int] = []
    private let padUndoManagers = (0..<NotchScratchpadBarItem.padCount).map { _ in UndoManager() }
    /// Text removed by Clear, kept in memory until Brim quits.
    private static var clearedText: [Int: String] = [:]
    private static let exportQueue = DispatchQueue(label: "nz.caylum.brim.scratchpadExport", qos: .userInitiated)

    init(defaultsKey: String) {
        self.legacyDefaultsKey = defaultsKey
        Self.migrateLegacyPadIfNeeded(legacyKey: defaultsKey)
        let savedIndex = UserDefaults.standard.integer(forKey: NotchScratchpadBarItem.activePadDefaultsKey)
        self.activePadIndex = max(0, min(NotchScratchpadBarItem.padCount - 1, savedIndex))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeKeyMonitor()
        statusResetWorkItem?.cancel()
        statusResetWorkItem = nil
    }

    private static func migrateLegacyPadIfNeeded(legacyKey: String) {
        let ud = UserDefaults.standard
        let pad0Key = NotchScratchpadBarItem.padDefaultsKey(for: 0)
        if ud.object(forKey: pad0Key) == nil, let legacy = ud.string(forKey: legacyKey), !legacy.isEmpty {
            ud.set(legacy, forKey: pad0Key)
        }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        installKeyMonitor()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        removeKeyMonitor()
        persistNow()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.view.window, event.window === win else { return event }
            if event.keyCode == 53 { // ESC
                self.persistNow()
                StudioSimulator.popUpUsedEscape()
                self.hostPopover?.performClose(nil)
                return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    override func loadView() {
        let width: CGFloat = NotchPopoverStyle.standardWidth
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 274))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        // Compact pad tabs (1 / 2 / 3)
        let tabStack = NSStackView()
        tabStack.orientation = .horizontal
        tabStack.alignment = .centerY
        tabStack.spacing = 3
        tabStack.translatesAutoresizingMaskIntoConstraints = false
        tabButtons = (0..<NotchScratchpadBarItem.padCount).map { idx in
            let btn = NotchPopoverStyle.makeActionButton(
                title: "\(idx + 1)",
                style: .compact,
                target: self,
                action: #selector(handleTabSelected(_:))
            )
            btn.tag = idx
            btn.toolTip = "Pad \(idx + 1)"
            btn.horizontalPadding = 0
            btn.widthAnchor.constraint(equalToConstant: NotchGlass.isOn ? 26 : 22).isActive = true
            btn.heightAnchor.constraint(equalToConstant: NotchGlass.isOn ? 24 : 22).isActive = true
            NotchPopoverStyle.styleActionButton(btn, style: .compact, active: idx == activePadIndex)
            return btn
        }
        NotchPopoverStyle.choices(tabButtons).forEach(tabStack.addArrangedSubview)

        modeToggleButton.target = self
        modeToggleButton.action = #selector(toggleMode)
        modeToggleButton.toolTip = "Toggle between Edit and clickable Checklist"
        modeToggleButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true
        if NotchGlass.isOn {
            // Its word stays as its name for VoiceOver and the tooltip.
            (modeToggleButton.imagePosition, modeToggleButton.toolTip) = (.imageOnly, modeToggleButton.title)
            NotchPopoverStyle.accentSelection(textView)
        }

        copyButton.target = self
        copyButton.action = #selector(copyNote)
        copyButton.toolTip = "Copy current pad"
        copyButton.horizontalPadding = 0
        copyButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        copyButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true

        clearButton.target = self
        clearButton.action = #selector(clearNote)
        clearButton.toolTip = "Clear current pad"
        clearButton.horizontalPadding = 0
        clearButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        clearButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true

        let header = NotchPopoverStyle.makeHeader(
            title: "Scratchpad",
            trailingViews: [tabStack, modeToggleButton, copyButton, clearButton],
            showsDivider: true
        )

        // Editor scroll view
        editorScrollView.translatesAutoresizingMaskIntoConstraints = false
        editorScrollView.drawsBackground = false
        editorScrollView.hasVerticalScroller = true
        editorScrollView.autohidesScrollers = true
        editorScrollView.borderType = .noBorder

        textView.delegate = self
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        textView.textColor = NotchPopoverStyle.primaryText
        textView.insertionPointColor = NotchPopoverStyle.accent
        textView.textContainerInset = NSSize(width: NotchGlass.isOn ? 11 : inset, height: 10)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = loadPadText(at: activePadIndex)
        placeholderLabel.font = textView.font
        placeholderLabel.textColor = NotchPopoverStyle.mutedHintText
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        textView.addSubview(placeholderLabel)
        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: inset + 3),
            placeholderLabel.topAnchor.constraint(equalTo: textView.topAnchor, constant: 10),
        ])
        updateClearButton()
        editorScrollView.documentView = textView

        // Checklist container (inline + Add item input + scrollable items)
        checklistContainer.translatesAutoresizingMaskIntoConstraints = false
        checklistContainer.isHidden = true

        addItemField.placeholderString = "Add checklist item…"
        addItemField.font = NotchPopoverStyle.bodyFont
        addItemField.textColor = NotchPopoverStyle.primaryText
        addItemField.backgroundColor = NSColor(white: 1.0, alpha: 0.06)
        addItemField.isBezeled = true
        addItemField.bezelStyle = .roundedBezel
        addItemField.target = self
        addItemField.action = #selector(handleAddChecklistItem)
        addItemField.translatesAutoresizingMaskIntoConstraints = false

        // In glass the plus is the system's own symbol.
        let addItemButton = NotchPopoverStyle.makeActionButton(
            title: NotchGlass.isOn ? "Add Item" : "+ Add item",
            symbolName: NotchGlass.isOn ? "plus" : nil,
            style: .compact,
            target: self,
            action: #selector(handleAddChecklistItem)
        )
        addItemButton.heightAnchor.constraint(equalToConstant: NotchGlass.isOn ? NotchPopoverStyle.actionButtonHeight : NotchPopoverStyle.compactButtonHeight).isActive = true
        // As tall as the button beside it.
        if NotchGlass.isOn { addItemField.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.actionButtonHeight).isActive = true }

        let addRow = NSStackView(views: [addItemField, addItemButton])
        addRow.orientation = .horizontal
        addRow.alignment = .centerY
        addRow.spacing = 6
        addRow.translatesAutoresizingMaskIntoConstraints = false

        let addDivider = NotchPopoverStyle.makeDivider()

        checklistScrollView.translatesAutoresizingMaskIntoConstraints = false
        checklistScrollView.drawsBackground = false
        checklistScrollView.hasVerticalScroller = true
        checklistScrollView.autohidesScrollers = true
        checklistScrollView.borderType = .noBorder

        checklistStack.orientation = .vertical
        checklistStack.alignment = .leading
        // On glass a one-line item and the next start 30 apart.
        checklistStack.spacing = NotchGlass.isOn ? 14 : 4
        checklistStack.edgeInsets = NSEdgeInsets(top: 8, left: NotchPopoverStyle.textInset, bottom: 8, right: NotchPopoverStyle.textInset)
        checklistStack.translatesAutoresizingMaskIntoConstraints = false

        let checklistDoc = NotchFlippedView()
        checklistDoc.translatesAutoresizingMaskIntoConstraints = false
        checklistDoc.addSubview(checklistStack)
        checklistScrollView.documentView = checklistDoc

        checklistContainer.addSubview(addRow)
        checklistContainer.addSubview(addDivider)
        checklistContainer.addSubview(checklistScrollView)

        // Footer with single consolidated "Share / Export" menu button
        shareExportButton.target = self
        shareExportButton.action = #selector(showShareExportMenu(_:))
        shareExportButton.toolTip = "Send to Notes, Reminders or a text file"
        shareExportButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.line(NotchPopoverStyle.compactButtonHeight)).isActive = true
        // On glass a plain row under the list, as wide as the pop-up.
        NotchPopoverStyle.plainRow(shareExportButton)
        if NotchGlass.isOn { shareExportButton.setContentHuggingPriority(.init(200), for: .horizontal) }

        statusLabel.font = NotchPopoverStyle.secondaryFont
        statusLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.accent
        statusLabel.alignment = .right
        statusLabel.setContentHuggingPriority(.required, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let footer = NotchPopoverStyle.makeFooterBar(
            leadingViews: [shareExportButton],
            trailingViews: [statusLabel],
            showsDivider: true,
            leading: NotchGlass.isOn ? NotchPopoverStyle.contentInset : nil
        )

        root.addSubview(header)
        root.addSubview(editorScrollView)
        root.addSubview(checklistContainer)
        root.addSubview(footer)

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            editorScrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            editorScrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            editorScrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            editorScrollView.bottomAnchor.constraint(equalTo: footer.topAnchor),

            checklistContainer.topAnchor.constraint(equalTo: header.bottomAnchor),
            checklistContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            checklistContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            checklistContainer.bottomAnchor.constraint(equalTo: footer.topAnchor),

            addRow.topAnchor.constraint(equalTo: checklistContainer.topAnchor, constant: 8),
            addRow.leadingAnchor.constraint(equalTo: checklistContainer.leadingAnchor, constant: NotchPopoverStyle.textInset),
            addRow.trailingAnchor.constraint(equalTo: checklistContainer.trailingAnchor, constant: -NotchPopoverStyle.textInset),

            addDivider.topAnchor.constraint(equalTo: addRow.bottomAnchor, constant: 8),
            addDivider.leadingAnchor.constraint(equalTo: checklistContainer.leadingAnchor),
            addDivider.trailingAnchor.constraint(equalTo: checklistContainer.trailingAnchor),

            checklistScrollView.topAnchor.constraint(equalTo: addDivider.bottomAnchor),
            checklistScrollView.leadingAnchor.constraint(equalTo: checklistContainer.leadingAnchor),
            checklistScrollView.trailingAnchor.constraint(equalTo: checklistContainer.trailingAnchor),
            checklistScrollView.bottomAnchor.constraint(equalTo: checklistContainer.bottomAnchor),

            checklistStack.topAnchor.constraint(equalTo: checklistDoc.topAnchor),
            checklistStack.leadingAnchor.constraint(equalTo: checklistDoc.leadingAnchor),
            checklistStack.trailingAnchor.constraint(equalTo: checklistDoc.trailingAnchor),
            checklistStack.bottomAnchor.constraint(equalTo: checklistDoc.bottomAnchor),
            checklistDoc.widthAnchor.constraint(equalTo: checklistScrollView.contentView.widthAnchor),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        view = root
    }

    @objc private func showShareExportMenu(_ sender: NSButton) {
        let menu = NSMenu()
        let notes = menu.addItem(withTitle: "Send to Apple Notes", action: #selector(sendToAppleNotes), keyEquivalent: "")
        notes.target = self
        notes.image = NSImage(systemSymbolName: "note.text.badge.plus", accessibilityDescription: nil)

        let remind = menu.addItem(withTitle: "Send to Reminders", action: #selector(sendToReminders), keyEquivalent: "")
        remind.target = self
        remind.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: nil)

        menu.addItem(.separator())

        let appendTitle: String
        if let customPath = UserDefaults.standard.string(forKey: NotchScratchpadBarItem.exportMarkdownPathDefaultsKey),
           !customPath.isEmpty {
            appendTitle = "Append to \(URL(fileURLWithPath: customPath).lastPathComponent)"
        } else {
            appendTitle = "Append to Daily .md"
        }
        let appendMd = menu.addItem(withTitle: appendTitle, action: #selector(appendToMarkdown), keyEquivalent: "")
        appendMd.target = self
        appendMd.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)

        let chooseMd = menu.addItem(withTitle: "Choose .md File…", action: #selector(chooseMarkdownFile), keyEquivalent: "")
        chooseMd.target = self
        chooseMd.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }

    @objc private func handleAddChecklistItem() {
        let raw = addItemField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            NSApp.activate(ignoringOtherApps: true)
            view.window?.makeKey()
            view.window?.makeFirstResponder(addItemField)
            return
        }
        let line = "- [ ] \(raw)"
        let existing = textView.string
        if existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            replaceText(with: line)
        } else if existing.hasSuffix("\n") {
            replaceText(with: existing + line)
        } else {
            replaceText(with: existing + "\n" + line)
        }
        addItemField.stringValue = ""
        persistNow()
        rebuildChecklistView()
    }

    private func loadPadText(at index: Int) -> String {
        UserDefaults.standard.string(forKey: NotchScratchpadBarItem.padDefaultsKey(for: index)) ?? ""
    }

    private func updateTabSelectionUI() {
        for (idx, btn) in tabButtons.enumerated() {
            NotchPopoverStyle.styleActionButton(btn, style: .compact, active: idx == activePadIndex)
        }
    }

    private func updateExportButtonTooltips() {
        if let customPath = UserDefaults.standard.string(forKey: NotchScratchpadBarItem.exportMarkdownPathDefaultsKey),
           !customPath.isEmpty {
            shareExportButton.toolTip = "Export to Notes, Reminders, or \(customPath)"
        } else {
            shareExportButton.toolTip = "Export to Notes, Reminders, or daily .md"
        }
    }

    // MARK: - Scratchpad Mode & Tabs

    func focusEditor() {
        focusEditorIfEditing()
    }

    func focusEditorIfEditing() {
        guard mode == .edit else { return }
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKey()
        view.window?.makeFirstResponder(textView)
    }

    @objc private func handleTabSelected(_ sender: NSButton) {
        let targetIndex = max(0, min(NotchScratchpadBarItem.padCount - 1, sender.tag))
        guard targetIndex != activePadIndex else { return }
        persistNow()
        activePadIndex = targetIndex
        UserDefaults.standard.set(activePadIndex, forKey: NotchScratchpadBarItem.activePadDefaultsKey)
        textView.string = loadPadText(at: activePadIndex)
        updateTabSelectionUI()
        updateClearButton()
        if mode == .checklist {
            rebuildChecklistView()
        } else {
            focusEditorIfEditing()
        }
    }

    @objc private func toggleMode() {
        switch mode {
        case .edit:
            persistNow()
            mode = .checklist
            editorScrollView.isHidden = true
            checklistContainer.isHidden = false
            modeToggleButton.title = "Edit"
            modeToggleButton.image = notchWingSymbol("pencil", description: "Edit", size: 11)
            NotchPopoverStyle.styleActionButton(modeToggleButton, style: .compact, active: false)
            if NotchGlass.isOn { modeToggleButton.toolTip = modeToggleButton.title }
            rebuildChecklistView()
            if textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                NSApp.activate(ignoringOtherApps: true)
                view.window?.makeKey()
                view.window?.makeFirstResponder(addItemField)
            }
        case .checklist:
            mode = .edit
            checklistContainer.isHidden = true
            editorScrollView.isHidden = false
            modeToggleButton.title = "Checklist"
            modeToggleButton.image = notchWingSymbol("checklist", description: "Checklist", size: 11)
            NotchPopoverStyle.styleActionButton(modeToggleButton, style: .compact, active: false)
            if NotchGlass.isOn { modeToggleButton.toolTip = modeToggleButton.title }
            fitChecklist()
            focusEditorIfEditing()
        }
    }

    private func parseChecklistLine(_ line: String) -> (leading: String, marker: String, isChecked: Bool, title: String)? {
        var idx = line.startIndex
        while idx < line.endIndex && (line[idx] == " " || line[idx] == "\t") {
            idx = line.index(after: idx)
        }
        let leading = String(line[..<idx])
        let rest = String(line[idx...])
        let prefixes: [(String, String, Bool)] = [
            ("- [ ] ", "- ", false),
            ("- [x] ", "- ", true),
            ("- [X] ", "- ", true),
            ("* [ ] ", "* ", false),
            ("* [x] ", "* ", true),
            ("* [X] ", "* ", true),
        ]
        for (prefix, marker, checked) in prefixes {
            if rest.hasPrefix(prefix) {
                let title = String(rest.dropFirst(prefix.count))
                return (leading, marker, checked, title)
            }
        }
        return nil
    }

    /// In glass the checklist is only as tall as its items; writing keeps the whole pad.
    private func fitChecklist() {
        guard NotchGlass.isOn, isViewLoaded else { return }
        var height: CGFloat = 274
        if mode == .checklist {
            view.layoutSubtreeIfNeeded()
            height = min(height, view.frame.height - checklistScrollView.frame.height + checklistStack.frame.height)
        }
        NotchPopoverStyle.resize(self, popover: hostPopover, to: NSSize(width: view.frame.width, height: ceil(height)))
    }

    private func rebuildChecklistView() {
        defer { fitChecklist() }
        // A line is known by its words, so that those under a new one move down and are not new.
        NotchPopoverMotion.rebuild(checklistStack, rows: {
            checklistStack.arrangedSubviews.compactMap { view in
                ((view as? NSButton)?.title ?? (view as? NSTextField)?.stringValue).map { ($0, view) }
            }
        }) { makeChecklistRows() }
    }

    private func makeChecklistRows() {
        checklistStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        checklistLineMapping.removeAll()

        let raw = textView.string
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: "checklist",
                title: "No checklist items yet",
                subtitle: "Type above and press Return to add one."
            )
            checklistStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: checklistStack.widthAnchor, constant: -24).isActive = true
            return
        }

        let lines = raw.components(separatedBy: .newlines)
        for (lineIndex, line) in lines.enumerated() {
            if let parsed = parseChecklistLine(line) {
                let checkbox: FirstMouseButton = NotchGlass.isOn ? NotchCheckButton(checkboxWithTitle: parsed.title, target: self, action: #selector(handleCheckboxToggle(_:)))
                    : FirstMouseButton(checkboxWithTitle: parsed.title, target: self, action: #selector(handleCheckboxToggle(_:)))
                checkbox.tag = checklistLineMapping.count
                checklistLineMapping.append(lineIndex)
                checkbox.state = parsed.isChecked ? .on : .off
                checkbox.lineBreakMode = .byWordWrapping
                checkbox.cell?.wraps = true
                let attrs: [NSAttributedString.Key: Any] = parsed.isChecked ? [
                    .foregroundColor: NotchPopoverStyle.secondaryText,
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                ] : [
                    .foregroundColor: NotchPopoverStyle.primaryText,
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
                ]
                checkbox.attributedTitle = NSAttributedString(string: parsed.title, attributes: attrs)
                (checkbox as? NotchCheckButton)?.wearCircles()
                checklistStack.addArrangedSubview(checkbox)
                checkbox.widthAnchor.constraint(lessThanOrEqualTo: checklistStack.widthAnchor, constant: -2 * NotchPopoverStyle.textInset).isActive = true
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                spacer.heightAnchor.constraint(equalToConstant: 4).isActive = true
                checklistStack.addArrangedSubview(spacer)
            } else if line.hasPrefix("# ") || line.hasPrefix("## ") || line.hasPrefix("### ") {
                let clean = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                let label = NSTextField(wrappingLabelWithString: clean)
                let fontSize: CGFloat = line.hasPrefix("# ") ? 14 : (line.hasPrefix("## ") ? 13 : 12.5)
                label.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
                label.textColor = NotchPopoverStyle.primaryText
                checklistStack.addArrangedSubview(label)
                label.widthAnchor.constraint(lessThanOrEqualTo: checklistStack.widthAnchor, constant: -2 * NotchPopoverStyle.textInset).isActive = true
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                let clean = String(line.dropFirst(2))
                let label = NSTextField(wrappingLabelWithString: "•  \(clean)")
                label.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
                label.textColor = NotchPopoverStyle.primaryText
                checklistStack.addArrangedSubview(label)
                label.widthAnchor.constraint(lessThanOrEqualTo: checklistStack.widthAnchor, constant: -2 * NotchPopoverStyle.textInset).isActive = true
            } else {
                let label = NSTextField(wrappingLabelWithString: line)
                label.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
                label.textColor = NotchGlass.isOn ? NotchPopoverStyle.primaryText : NSColor(white: 1.0, alpha: 0.84)
                checklistStack.addArrangedSubview(label)
                label.widthAnchor.constraint(lessThanOrEqualTo: checklistStack.widthAnchor, constant: -2 * NotchPopoverStyle.textInset).isActive = true
            }
        }
    }

    @objc private func handleCheckboxToggle(_ sender: NSButton) {
        let mapIdx = sender.tag
        guard mapIdx >= 0, mapIdx < checklistLineMapping.count else { return }
        let lineIndex = checklistLineMapping[mapIdx]
        var lines = textView.string.components(separatedBy: .newlines)
        guard lineIndex < lines.count, let parsed = parseChecklistLine(lines[lineIndex]) else { return }
        let newState = (sender.state == .on)
        lines[lineIndex] = "\(parsed.leading)\(parsed.marker)[\(newState ? "x" : " ")] \(parsed.title)"
        replaceText(with: lines.joined(separator: "\n"))
        persistNow()
        rebuildChecklistView()
    }

    // MARK: - Persistence & Actions

    func textDidChange(_ notification: Notification) {
        NotchPopoverRegistry.shared.recordTypingActivity()
        persistNow()
    }

    func persistNow() {
        let key = NotchScratchpadBarItem.padDefaultsKey(for: activePadIndex)
        UserDefaults.standard.set(textView.string, forKey: key)
        if activePadIndex == 0 {
            UserDefaults.standard.set(textView.string, forKey: legacyDefaultsKey)
        }
        updateClearButton()
    }

    private func flashStatus(_ message: String) {
        statusResetWorkItem?.cancel()
        statusLabel.stringValue = message
        let work = DispatchWorkItem { [weak self] in
            self?.statusLabel.stringValue = ""
            self?.statusResetWorkItem = nil
        }
        statusResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    @objc private func copyNote() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(textView.string, forType: .string)
        flashStatus("Copied ✓")
    }

    /// Clears the pad, or puts the text back if it was only just cleared.
    @objc private func clearNote() {
        if let cleared = Self.clearedText[activePadIndex], textView.string.isEmpty {
            Self.clearedText[activePadIndex] = nil
            replaceText(with: cleared)
            flashStatus("Restored")
        } else {
            guard !textView.string.isEmpty else { return }
            Self.clearedText[activePadIndex] = textView.string
            replaceText(with: "")
            flashStatus("Cleared")
        }
        if mode == .checklist {
            rebuildChecklistView()
        }
    }

    private func updateClearButton() {
        // Every change of text comes through here.
        placeholderLabel.isHidden = !textView.string.isEmpty
        let canRestore = textView.string.isEmpty && Self.clearedText[activePadIndex] != nil
        let label = canRestore ? "Undo Clear" : "Clear Pad"
        clearButton.image = notchWingSymbol(canRestore ? "arrow.uturn.backward" : "trash", description: label, size: 12)
        clearButton.toolTip = label
        clearButton.setAccessibilityLabel(label)
        clearButton.isEnabled = canRestore || !textView.string.isEmpty
    }

    /// Edits through the text view so ⌘Z covers changes made by buttons too.
    private func replaceText(with text: String) {
        let whole = NSRange(location: 0, length: (textView.string as NSString).length)
        guard textView.shouldChangeText(in: whole, replacementString: text) else { return }
        textView.textStorage?.replaceCharacters(in: whole, with: text)
        textView.didChangeText()
    }

    /// One undo history per pad, so ⌘Z never brings one pad's text into another.
    func undoManager(for _: NSTextView) -> UndoManager? {
        padUndoManagers[activePadIndex]
    }

    // MARK: - Export & Configurable Markdown Append

    @objc private func chooseMarkdownFile() {
        let pop = hostPopover
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(pop, during: true)

        let panel = NSSavePanel()
        panel.title = "Choose a Text File for Your Notes"
        panel.prompt = "Select"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Brim Scratchpad.md"
        if let mdType = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [mdType, .plainText]
        }
        if let existing = UserDefaults.standard.string(forKey: NotchScratchpadBarItem.exportMarkdownPathDefaultsKey),
           !existing.isEmpty {
            let url = URL(fileURLWithPath: existing)
            panel.directoryURL = url.deletingLastPathComponent()
            panel.nameFieldStringValue = url.lastPathComponent
        }

        panel.begin { [weak self, weak pop] response in
            NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
            NotchApprovalHold.end()
            guard response == .OK, let url = panel.url else { return }
            UserDefaults.standard.set(url.path, forKey: NotchScratchpadBarItem.exportMarkdownPathDefaultsKey)
            self?.updateExportButtonTooltips()
            self?.flashStatus("Target set ✓")
        }
    }

    private func runExportScript(
        _ script: String,
        inputs: [String],
        successMessage: String,
        failureMessage: String,
        isRetry: Bool = false
    ) {
        let pop = hostPopover
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(pop, during: true)
        Self.exportQueue.async { [weak self, weak pop] in
            let started = CFAbsoluteTimeGetCurrent()
            let ok = Self.runOsascript(script, inputs: inputs)
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            DispatchQueue.main.async {
                if !ok, !isRetry, elapsed > 0.35, let self {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak pop] in
                        guard let self else {
                            NotchApprovalHold.protectPopover(pop, during: false)
                            NotchApprovalHold.end()
                            return
                        }
                        self.runExportScript(
                            script,
                            inputs: inputs,
                            successMessage: successMessage,
                            failureMessage: failureMessage,
                            isRetry: true
                        )
                        NotchApprovalHold.end()
                    }
                    return
                }
                NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                NotchApprovalHold.end()
                self?.flashStatus(ok ? successMessage : failureMessage)
            }
        }
    }

    @objc private func sendToAppleNotes() {
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { NSSound.beep(); return }
        flashStatus("Sending…")
        runExportScript(
            "tell application \"Notes\" to make new note with properties {body:item 1 of inputs}",
            inputs: [Self.notesHTML(from: body)],
            successMessage: "In Notes ✓",
            failureMessage: "Couldn’t save to Notes"
        )
    }

    @objc private func sendToReminders() {
        let raw = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { NSSound.beep(); return }
        let lines = raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let title = lines.first ?? raw
        let notes = lines.dropFirst().joined(separator: "\n")
        flashStatus("Saving…")
        runExportScript(
            "tell application \"Reminders\" to make new reminder with properties {name:item 1 of inputs, body:item 2 of inputs}",
            inputs: [title, notes],
            successMessage: "In Reminders ✓",
            failureMessage: "Couldn’t save to Reminders"
        )
    }

    @objc private func appendToMarkdown() {
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { NSSound.beep(); return }
        let ok: Bool
        if let customPath = UserDefaults.standard.string(forKey: NotchScratchpadBarItem.exportMarkdownPathDefaultsKey),
           !customPath.isEmpty {
            ok = Self.appendTimestampedMarkdown(body, to: URL(fileURLWithPath: customPath))
        } else {
            ok = Self.appendDailyMarkdown(body)
        }
        flashStatus(ok ? "Saved .md ✓" : "Save error")
    }

    static func appendTimestampedMarkdown(_ text: String, to fileURL: URL, date: Date = Date()) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let stampFmt = DateFormatter()
            stampFmt.dateFormat = "yyyy-MM-dd HH:mm"
            let entry = "\n## \(stampFmt.string(from: date))\n\n\(text)\n"
            if fm.fileExists(atPath: fileURL.path) {
                // Never fall back to writing a new file here: that would replace
                // the user's notes if the existing one can't be opened.
                let handle = try FileHandle(forWritingTo: fileURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(entry.utf8))
            } else {
                let header = entry.trimmingCharacters(in: CharacterSet.newlines) + "\n"
                try Data(header.utf8).write(to: fileURL, options: .withoutOverwriting)
            }
            return true
        } catch {
            return false
        }
    }

    static func appendDailyMarkdown(_ text: String, baseDirectory: URL? = nil) -> Bool {
        let docs = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("Brim Notes", isDirectory: true)
        guard let dir = docs else { return false }
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "yyyy-MM-dd"
        let fileURL = dir.appendingPathComponent("\(dayFmt.string(from: Date())).md")
        return appendTimestampedMarkdown(text, to: fileURL)
    }

    /// Notes stores HTML, so plain text needs escaping and explicit lines.
    static func notesHTML(from text: String) -> String {
        text.components(separatedBy: .newlines).map { line in
            let escaped = line
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            return "<div>\(escaped.isEmpty ? "<br>" : escaped)</div>"
        }.joined()
    }

    /// Runs `script` with the texts available as `inputs`. They travel through
    /// private UTF-8 files: environment variables garble accents, and command
    /// line arguments are visible to other users of the Mac.
    static func runOsascript(_ script: String, inputs: [String]) -> Bool {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("brim-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let source = """
        on run paths
        set inputs to {}
        repeat with p in paths
        set f to POSIX file (contents of p)
        if (get eof f) is 0 then
        set end of inputs to ""
        else
        set end of inputs to (read f as «class utf8»)
        end if
        end repeat
        \(script)
        end run
        """
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var paths: [String] = []
            for (index, input) in inputs.enumerated() {
                let file = folder.appendingPathComponent("\(index).txt")
                try Data(input.utf8).write(to: file)
                paths.append(file.path)
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", source] + paths
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}

// MARK: - 5. Rich Clipboard Manager (Smart Actions, Keyboard Nav, Ignore List, Ephemeral Privacy Default, Zero Polling)

enum NotchClipSmartActions {
    static let trackingParamNames: Set<String> = [
        "fbclid", "gclid", "mc_cid", "mc_eid", "igshid", "si", "ref_src",
    ]

    static func isTrackingQueryItem(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("utm_") || trackingParamNames.contains(lower)
    }

    static func validWebURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    /// Returns cleaned URL string only if at least one tracking query parameter was removed.
    static func strippingTrackingParams(from text: String) -> String? {
        guard let url = validWebURL(from: text),
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems, !items.isEmpty else {
            return nil
        }
        let cleaned = items.filter { !isTrackingQueryItem($0.name) }
        guard cleaned.count < items.count else { return nil }
        comps.queryItems = cleaned.isEmpty ? nil : cleaned
        return comps.url?.absoluteString
    }

    /// Formats a JSON object or array string with pretty-printing and sorted keys.
    static func prettyPrintedJSON(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
                (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: []),
              obj is [String: Any] || obj is [Any],
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let formatted = String(data: pretty, encoding: .utf8) else {
            return nil
        }
        return formatted
    }

    static func hexString(r: CGFloat, g: CGFloat, b: CGFloat) -> String {
        let ri = Int((max(0, min(1, r)) * 255.0).rounded())
        let gi = Int((max(0, min(1, g)) * 255.0).rounded())
        let bi = Int((max(0, min(1, b)) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    static func rgbString(r: CGFloat, g: CGFloat, b: CGFloat) -> String {
        let ri = Int((max(0, min(1, r)) * 255.0).rounded())
        let gi = Int((max(0, min(1, g)) * 255.0).rounded())
        let bi = Int((max(0, min(1, b)) * 255.0).rounded())
        return "rgb(\(ri), \(gi), \(bi))"
    }

    static func hslString(r: CGFloat, g: CGFloat, b: CGFloat) -> String {
        let rc = Double(max(0, min(1, r)))
        let gc = Double(max(0, min(1, g)))
        let bc = Double(max(0, min(1, b)))
        let maxC = max(rc, gc, bc)
        let minC = min(rc, gc, bc)
        let delta = maxC - minC
        let l = (maxC + minC) / 2.0

        var h = 0.0
        var s = 0.0
        if delta > 0.00001 {
            s = l > 0.5 ? delta / (2.0 - maxC - minC) : delta / (maxC + minC)
            if maxC == rc {
                h = ((gc - bc) / delta) + (gc < bc ? 6.0 : 0.0)
            } else if maxC == gc {
                h = ((bc - rc) / delta) + 2.0
            } else {
                h = ((rc - gc) / delta) + 4.0
            }
            h *= 60.0
        }
        return "hsl(\(Int(h.rounded())), \(Int((s * 100.0).rounded()))%, \(Int((l * 100.0).rounded()))%)"
    }
}

enum NotchClipKind: Equatable {
    case text(String)
    case link(String)
    case color(hex: String, r: CGFloat, g: CGFloat, b: CGFloat)
    case image(pngData: Data, width: Int, height: Int)

    var plainTextValue: String? {
        switch self {
        case .text(let s), .link(let s): return s
        case .color(let hex, _, _, _): return hex
        case .image: return nil
        }
    }

    var previewLabel: String {
        switch self {
        case .text(let s), .link(let s):
            let single = s.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            return single.count > 40 ? String(single.prefix(39)) + "…" : single
        case .color(let hex, _, _, _):
            return hex
        case .image(_, let w, let h):
            return "Image · \(w)×\(h)"
        }
    }

    var dedupKey: String {
        switch self {
        case .text(let s): return "t:\(s)"
        case .link(let s): return "l:\(s)"
        case .color(let hex, _, _, _): return "c:\(hex.lowercased())"
        case .image(let data, let w, let h): return "i:\(w)x\(h):\(data.count):\(data.prefix(64).hashValue)"
        }
    }
}

struct NotchClipEntry {
    let id: UUID
    let kind: NotchClipKind
    let capturedAt: Date
    var isPinned: Bool
    let contentFingerprint: String
    var compactionChecked: Bool
    var isCompacted: Bool

    init(
        id: UUID = UUID(),
        kind: NotchClipKind,
        capturedAt: Date = Date(),
        isPinned: Bool = false,
        contentFingerprint: String? = nil,
        compactionChecked: Bool = false,
        isCompacted: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.capturedAt = capturedAt
        self.isPinned = isPinned
        self.contentFingerprint = contentFingerprint ?? kind.dedupKey
        self.compactionChecked = compactionChecked
        self.isCompacted = isCompacted
    }
}

/// The clipboard history. It outlives the widget, which is rebuilt whenever a
/// layout is applied or the front app changes.
final class NotchClipboardHistory {
    static let shared = NotchClipboardHistory()
    static let didChangeNotification = Notification.Name("BrimClipboardHistoryDidChange")

    static let maxClips = 100
    static let maxFullResImages = 4
    private static let compactImageMaxDimension: CGFloat = 320
    private static let maxImageBytes = 6 * 1024 * 1024
    private static let compactQueue = DispatchQueue(label: "nz.caylum.brim.clipboardCompact", qos: .utility)

    static let pinnedDefaultsKey = "nz.caylum.brim.clipboard.pinnedSnippets"
    static let plainTextDefaultsKey = "nz.caylum.brim.clipboard.plainTextMode"
    static let ignoredBundleIDsDefaultsKey = "brim.clipboard.ignoredBundleIDs"
    static let capturePausedDefaultsKey = "brim.clipboard.capturePaused"
    static let persistPinnedDefaultsKey = "brim.clipboard.persistPinned"

    static let defaultIgnoredBundleIDs: Set<String> = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.Passwords",
        "org.keepassxc.keepassxc",
        "com.dashlane.dashlanephonefinal",
        "com.lastpass.LastPass",
    ]

    private static let concealedTypes: Set<NSPasteboard.PasteboardType> = [
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
        NSPasteboard.PasteboardType("com.agilebits.onepassword"),
    ]

    private(set) var entries: [NotchClipEntry] = []
    private var compactingIDs = Set<UUID>()
    private var lastChangeCount: Int = -1
    private var watchTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastFrontmostApp: String?

    var pasteAsPlainText: Bool {
        get { UserDefaults.standard.bool(forKey: Self.plainTextDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.plainTextDefaultsKey) }
    }

    var isCapturePaused: Bool {
        get { UserDefaults.standard.bool(forKey: Self.capturePausedDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.capturePausedDefaultsKey) }
    }

    var persistPinnedAcrossSleepAndQuit: Bool {
        get { UserDefaults.standard.bool(forKey: Self.persistPinnedDefaultsKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.persistPinnedDefaultsKey)
            if newValue {
                persistPinnedSnippets()
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pinnedDefaultsKey)
            }
        }
    }

    var ignoredBundleIDs: [String] {
        get { UserDefaults.standard.stringArray(forKey: Self.ignoredBundleIDsDefaultsKey) ?? [] }
        set { UserDefaults.standard.set(Array(Set(newValue)).sorted(), forKey: Self.ignoredBundleIDsDefaultsKey) }
    }

    init() {
        if persistPinnedAcrossSleepAndQuit {
            loadPinnedSnippets()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyEphemeralPrivacyPolicy()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyEphemeralPrivacyPolicy()
        }
    }

    // MARK: - Persistence & Privacy Policy

    private func loadPinnedSnippets() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.pinnedDefaultsKey) ?? []
        for text in saved {
            let kind = Self.classifyText(text)
            entries.append(NotchClipEntry(id: UUID(), kind: kind, capturedAt: Date(), isPinned: true))
        }
    }

    private func persistPinnedSnippets() {
        guard persistPinnedAcrossSleepAndQuit else {
            UserDefaults.standard.removeObject(forKey: Self.pinnedDefaultsKey)
            return
        }
        let pinnedTexts = entries.filter(\.isPinned).compactMap { $0.kind.plainTextValue }
        UserDefaults.standard.set(pinnedTexts, forKey: Self.pinnedDefaultsKey)
    }

    func applyEphemeralPrivacyPolicy() {
        if persistPinnedAcrossSleepAndQuit {
            entries.removeAll { !$0.isPinned }
            persistPinnedSnippets()
        } else {
            entries.removeAll()
            UserDefaults.standard.removeObject(forKey: Self.pinnedDefaultsKey)
        }
        notifyChange()
    }

    func isBundleIDIgnored(_ bundleID: String) -> Bool {
        Self.defaultIgnoredBundleIDs.contains(bundleID) || ignoredBundleIDs.contains(bundleID)
    }

    func toggleIgnoredBundleID(_ bundleID: String) {
        var list = ignoredBundleIDs
        if let idx = list.firstIndex(of: bundleID) {
            list.remove(at: idx)
        } else {
            list.append(bundleID)
        }
        ignoredBundleIDs = list
    }

    // MARK: - Classification & Capture

    static func classifyText(_ raw: String) -> NotchClipKind {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rgb = parseHexColor(trimmed) {
            return .color(hex: trimmed, r: rgb.r, g: rgb.g, b: rgb.b)
        }
        if NotchClipSmartActions.validWebURL(from: trimmed) != nil {
            return .link(trimmed)
        }
        return .text(raw)
    }

    static func parseHexColor(_ raw: String) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
        guard raw.hasPrefix("#") else { return nil }
        let hex = String(raw.dropFirst())
        guard hex.count == 6 || hex.count == 3,
              hex.allSatisfy(\.isHexDigit) else { return nil }
        let expanded = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex
        guard let value = UInt32(expanded, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return (r, g, b)
    }

    /// Records the clipboard if it changed. `apps` are the apps that could have
    /// made the copy; if any of them is ignored, the clip is skipped for good.
    func captureCurrentClipboard(
        copiedFrom apps: [String?] = [NSWorkspace.shared.frontmostApplication?.bundleIdentifier],
        userInitiated: Bool = false
    ) {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        if isCapturePaused || apps.contains(where: { $0.map(isBundleIDIgnored) ?? false }) {
            // Skipped, not postponed: otherwise the clip would be picked up as
            // soon as another app comes forward or recording resumes.
            lastChangeCount = pb.changeCount
            return
        }
        guard userInitiated || !needsPastePermission && !waitsForFirstOpen else { return }
        captureClipboard(from: pb)
    }

    static let openedKey = "nz.caylum.touchbarstudio.clipboardOpened"
    /// Someone new has Clipboard before they chose it, and macOS may ask before the first read.
    /// So nothing is read until they open it once.
    var waitsForFirstOpen: Bool { StartingLayout.isNewUser && !UserDefaults.standard.bool(forKey: Self.openedKey) }

    /// macOS can ask before every read. In that case Brim only reads when the
    /// user opens the history, so copying never triggers a prompt.
    var needsPastePermission: Bool {
        guard #available(macOS 15.4, *) else { return false }
        let behavior = NSPasteboard.general.accessBehavior
        return behavior == .ask || behavior == .alwaysDeny
    }

    /// Marks Brim's own write so it is not recorded as a new copy.
    func ignoreOwnWrite(to pb: NSPasteboard) {
        lastChangeCount = pb.changeCount
    }

    func clearUnpinned() {
        entries.removeAll { !$0.isPinned }
        notifyChange()
    }

    func clearAll() {
        entries.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.pinnedDefaultsKey)
        notifyChange()
    }

    // MARK: - Watching

    /// macOS has no "clipboard changed" event, so Brim compares a counter.
    /// Reading the counter does not read the clipboard's contents.
    func startWatching() {
        guard workspaceObservers.isEmpty else { return }
        captureCurrentClipboard()
        lastFrontmostApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                // Catch a copy made just before switching, while we still
                // know which app it came from.
                self?.checkForNewCopy()
            },
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.watchTimer?.invalidate()
                self?.watchTimer = nil
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleWatchTimer()
            },
        ]
        scheduleWatchTimer()
    }

    /// Stops recording. Pass `forgetting` once no layout uses the widget, so
    /// clips don't stay in memory with no way to see or clear them.
    func stopWatching(forgetting: Bool) {
        watchTimer?.invalidate()
        watchTimer = nil
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        if forgetting, !entries.isEmpty { applyEphemeralPrivacyPolicy() }
    }

    private func scheduleWatchTimer() {
        guard watchTimer == nil else { return }
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            // Almost always nothing was copied. Switching apps is noticed separately.
            guard let self, NSPasteboard.general.changeCount != self.lastChangeCount else { return }
            self.checkForNewCopy()
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    private func checkForNewCopy() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        captureCurrentClipboard(copiedFrom: [front, lastFrontmostApp])
        lastFrontmostApp = front
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    func captureClipboard(from pb: NSPasteboard) {
        let currentCount = pb.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        if let types = pb.types, types.contains(where: { Self.concealedTypes.contains($0) }) {
            return
        }

        var candidate: NotchClipKind?
        if let text = pb.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidate = Self.classifyText(text)
        } else if let pngData = pb.data(forType: .png),
                  pngData.count <= Self.maxImageBytes,
                  let img = NSImage(data: pngData) {
            candidate = .image(pngData: pngData, width: max(1, Int(img.size.width)), height: max(1, Int(img.size.height)))
        } else if let tiffData = pb.data(forType: .tiff),
                  tiffData.count <= Self.maxImageBytes,
                  let rep = NSBitmapImageRep(data: tiffData),
                  let pngData = rep.representation(using: .png, properties: [:]),
                  pngData.count <= Self.maxImageBytes {
            candidate = .image(pngData: pngData, width: max(1, rep.pixelsWide), height: max(1, rep.pixelsHigh))
        } else if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let first = urls.first {
            let str = first.isFileURL ? first.path : first.absoluteString
            candidate = Self.classifyText(str)
        }

        guard let kind = candidate else { return }
        let fingerprint = kind.dedupKey
        let existingPin = entries.first { $0.contentFingerprint == fingerprint }?.isPinned ?? false
        entries.removeAll { $0.contentFingerprint == fingerprint }
        let entry = NotchClipEntry(id: UUID(), kind: kind, capturedAt: Date(), isPinned: existingPin, contentFingerprint: fingerprint, compactionChecked: false, isCompacted: false)
        let insertIndex = entries.firstIndex { !$0.isPinned } ?? entries.endIndex
        entries.insert(entry, at: existingPin ? 0 : insertIndex)
        trimOverflow()
        compactOldImages()
        notifyChange()
    }

    func togglePin(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isPinned.toggle()
        entries.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.capturedAt > rhs.capturedAt
        }
        persistPinnedSnippets()
    }

    private func trimOverflow() {
        while entries.count > Self.maxClips, let lastUnpinned = entries.lastIndex(where: { !$0.isPinned }) {
            entries.remove(at: lastUnpinned)
        }
    }

    /// Keeps full-resolution image data only for the 4 most recent image clips
    /// and downscales older images asynchronously on a utility queue to max 320px long edge.
    private func compactOldImages() {
        let imageIndices = entries.indices.filter {
            if case .image = entries[$0].kind { return true }
            return false
        }
        guard imageIndices.count > Self.maxFullResImages else { return }
        let sortedNewestFirst = imageIndices.sorted { entries[$0].capturedAt > entries[$1].capturedAt }
        var jobs: [(id: UUID, data: Data)] = []
        for idx in sortedNewestFirst.dropFirst(Self.maxFullResImages) {
            let entry = entries[idx]
            guard !entry.compactionChecked, !compactingIDs.contains(entry.id),
                  case .image(let data, _, _) = entry.kind else { continue }
            compactingIDs.insert(entry.id)
            jobs.append((id: entry.id, data: data))
        }
        guard !jobs.isEmpty else { return }
        Self.compactQueue.async { [weak self] in
            var results: [(id: UUID, compacted: (data: Data, width: Int, height: Int)?)] = []
            for job in jobs {
                let res = Self.downscaleImageDataIfNeeded(job.data, maxDimension: Self.compactImageMaxDimension)
                results.append((id: job.id, compacted: res))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var changed = false
                for item in results {
                    self.compactingIDs.remove(item.id)
                    guard let idx = self.entries.firstIndex(where: { $0.id == item.id }) else { continue }
                    let current = self.entries[idx]
                    if let compact = item.compacted {
                        self.entries[idx] = NotchClipEntry(
                            id: current.id,
                            kind: .image(pngData: compact.data, width: compact.width, height: compact.height),
                            capturedAt: current.capturedAt,
                            isPinned: current.isPinned,
                            contentFingerprint: current.contentFingerprint,
                            compactionChecked: true,
                            isCompacted: true
                        )
                        changed = true
                    } else if !current.compactionChecked {
                        self.entries[idx] = NotchClipEntry(
                            id: current.id,
                            kind: current.kind,
                            capturedAt: current.capturedAt,
                            isPinned: current.isPinned,
                            contentFingerprint: current.contentFingerprint,
                            compactionChecked: true,
                            isCompacted: current.isCompacted
                        )
                    }
                }
                if changed {
                    self.notifyChange()
                }
            }
        }
    }

    private static func downscaleImageDataIfNeeded(_ data: Data, maxDimension: CGFloat) -> (data: Data, width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let pw = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let ph = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        if max(pw, ph) > 0 && max(pw, ph) <= Int(maxDimension) && data.count <= 45_000 {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let pngBuffer = NSMutableData()
        var pngResult: Data?
        if let dest = CGImageDestinationCreateWithData(pngBuffer, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, cgImage, nil)
            if CGImageDestinationFinalize(dest) {
                pngResult = pngBuffer as Data
            }
        }

        if let png = pngResult, png.count <= 40_000 {
            return png.count < data.count ? (png, cgImage.width, cgImage.height) : nil
        }

        let jpegBuffer = NSMutableData()
        var jpegResult: Data?
        if let dest = CGImageDestinationCreateWithData(jpegBuffer, UTType.jpeg.identifier as CFString, 1, nil) {
            let jpegProps: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: 0.72,
            ]
            CGImageDestinationAddImage(dest, cgImage, jpegProps as CFDictionary)
            if CGImageDestinationFinalize(dest) {
                jpegResult = jpegBuffer as Data
            }
        }

        let best: Data?
        switch (pngResult, jpegResult) {
        case (let p?, let j?): best = (j.count < p.count) ? j : p
        case (let p?, nil): best = p
        case (nil, let j?): best = j
        case (nil, nil): best = nil
        }
        guard let candidate = best, candidate.count < data.count else { return nil }
        return (candidate, cgImage.width, cgImage.height)
    }
}

final class NotchClipboardBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let count = history.entries.count
        if history.isCapturePaused {
            readout.name = "Clips Paused"
        } else if count > 0 {
            readout.kind = .value("\(count)")
        }
        readout.detail = count == 0 ? "Nothing copied yet" : "\(count) copied item\(count == 1 ? "" : "s")"
        return readout
    }

    let history: NotchClipboardHistory
    var entries: [NotchClipEntry] { history.entries }
    /// Backward-compatible plain string view of captured text/link/color clips.
    var clips: [String] { entries.compactMap { $0.kind.plainTextValue } }

    private var openObserver: NSObjectProtocol?
    private var historyObserver: NSObjectProtocol?
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier, history: NotchClipboardHistory = .shared) {
        self.history = history
        super.init(identifier: identifier, title: "")
        attributedTitle = notchWingAttributedTitle("Clips")
        image = notchWingSymbol("clipboard", description: "Clipboard history", size: 14)
        view.toolTip = "Clipboard"
        view.setAccessibilityLabel("Clipboard")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.history.captureCurrentClipboard()
        }

        historyObserver = NotificationCenter.default.addObserver(
            forName: NotchClipboardHistory.didChangeNotification,
            object: history,
            queue: nil
        ) { [weak self] _ in
            self?.refreshPopoverIfOpen()
            self?.noteReadoutChanged()
        }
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
        if let openObserver { NotificationCenter.default.removeObserver(openObserver) }
        if let historyObserver { NotificationCenter.default.removeObserver(historyObserver) }
    }

    func captureClipboard(from pb: NSPasteboard) {
        history.captureClipboard(from: pb)
    }

    // MARK: - Popover & Copy

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        if history.waitsForFirstOpen {
            UserDefaults.standard.set(true, forKey: NotchClipboardHistory.openedKey)
            TouchBarController.shared.syncLiveWidgets()
        }
        history.captureCurrentClipboard(userInitiated: true)
        guard view.window != nil else { return }

        let vc = NotchClipboardPopoverViewController(
            entries: entries,
            plainTextMode: history.pasteAsPlainText,
            isPaused: history.isCapturePaused,
            persistPinned: history.persistPinnedAcrossSleepAndQuit,
            ignoredBundleIDsProvider: { [weak self] in self?.history.ignoredBundleIDs ?? [] },
            onSelect: { [weak self] entry, forcePlain in
                self?.copyAndClose(entry, forcePlainText: forcePlain)
            },
            onCopyString: { [weak self] string in
                self?.copyPlainString(string)
            },
            onTogglePin: { [weak self] id in
                self?.history.togglePin(id: id)
                self?.refreshPopoverIfOpen()
            },
            onTogglePlainText: { [weak self] enabled in
                self?.history.pasteAsPlainText = enabled
            },
            onTogglePause: { [weak self] paused in
                self?.history.isCapturePaused = paused
            },
            onTogglePersistPinned: { [weak self] persist in
                self?.history.persistPinnedAcrossSleepAndQuit = persist
            },
            onToggleIgnoredBundleID: { [weak self] bundleID in
                self?.history.toggleIgnoredBundleID(bundleID)
            },
            onClearUnpinned: { [weak self] in
                self?.history.clearUnpinned()
            },
            onClearAll: { [weak self] in
                self?.history.clearAll()
            },
            onRequestClose: { [weak self] in
                self?.popover?.performClose(nil)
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
        NotchPopoverRegistry.shared.register(pop, activity: .clipboardAndFiles)
    }

    private func refreshPopoverIfOpen() {
        guard let vc = popover?.contentViewController as? NotchClipboardPopoverViewController else { return }
        vc.updateState(
            entries: entries,
            isPaused: history.isCapturePaused,
            persistPinned: history.persistPinnedAcrossSleepAndQuit
        )
    }

    private func copyPlainString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        history.ignoreOwnWrite(to: pb)
    }

    private func copyAndClose(_ entry: NotchClipEntry, forcePlainText: Bool = false) {
        let plain = forcePlainText || history.pasteAsPlainText
        let pb = NSPasteboard.general
        pb.clearContents()
        switch entry.kind {
        case .text(let s):
            pb.setString(s, forType: .string)
        case .link(let s):
            pb.setString(s, forType: .string)
            if !plain {
                pb.setString(s, forType: .URL)
            }
        case .color(let hex, _, _, _):
            pb.setString(hex, forType: .string)
        case .image(let imageData, _, _):
            let isPNG = imageData.count >= 4
                && imageData[imageData.startIndex] == 0x89
                && imageData[imageData.index(imageData.startIndex, offsetBy: 1)] == 0x50
                && imageData[imageData.index(imageData.startIndex, offsetBy: 2)] == 0x4E
                && imageData[imageData.index(imageData.startIndex, offsetBy: 3)] == 0x47
            if isPNG {
                pb.setData(imageData, forType: .png)
                if !plain, let img = NSImage(data: imageData), let tiff = img.tiffRepresentation {
                    pb.setData(tiff, forType: .tiff)
                }
            } else if let img = NSImage(data: imageData), let tiff = img.tiffRepresentation {
                if let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    pb.setData(png, forType: .png)
                }
                if !plain {
                    pb.setData(tiff, forType: .tiff)
                }
            } else {
                pb.setData(imageData, forType: .png)
            }
        }
        history.ignoreOwnWrite(to: pb)
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            guard closed === popover else { return }
        }
        popover = nil
    }
}

private final class NotchClipRowView: NSView {
    let entryID: UUID
    let rowIndex: Int
    var isSelected: Bool = false { didSet { updateAppearance(); updatePin() } }
    var isHovered: Bool = false { didSet { updateAppearance(); updatePin() } }
    weak var pin: NSButton?
    var keepsPin = false
    private func updatePin() {
        guard let pin else { return }
        let alpha: CGFloat = keepsPin || isSelected || isHovered ? 1 : 0
        guard pin.alphaValue != alpha else { return }
        let from = pin.layer?.presentation()?.opacity ?? Float(pin.alphaValue)
        pin.alphaValue = alpha
        guard window?.isVisible == true else { return }
        let fade = NotchMotion.hover.animation("opacity")
        fade.fromValue = from
        pin.layer?.add(fade, forKey: "pin")
    }
    var onHoverChanged: ((Int, Bool) -> Void)?
    var menuProvider: (() -> NSMenu)?

    private var trackingArea: NSTrackingArea?

    init(entryID: UUID, rowIndex: Int) {
        self.entryID = entryID
        self.rowIndex = rowIndex
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = NotchPopoverStyle.controlRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHoverChanged?(rowIndex, true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHoverChanged?(rowIndex, false)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }

    private func light(_ color: NSColor) {
        NotchPopoverMotion.ease(self, "backgroundColor", to: color.cgColor, NotchMotion.hover)
    }

    private func updateAppearance() {
        if isSelected {
            light(NotchPopoverStyle.accent.withAlphaComponent(0.18))
            layer?.borderWidth = 1
            layer?.borderColor = NotchPopoverStyle.outline(NotchPopoverStyle.accent.withAlphaComponent(0.55)).cgColor
        } else if isHovered {
            light(NSColor(white: 1.0, alpha: 0.08))
            layer?.borderWidth = 0
            layer?.borderColor = NSColor.clear.cgColor
        } else {
            light(NSColor(white: 1.0, alpha: NotchGlass.isOn ? 0 : 0.03))
            layer?.borderWidth = 0
            layer?.borderColor = NSColor.clear.cgColor
        }
    }
}

final class NotchClipboardPopoverViewController: NSViewController, NSSearchFieldDelegate {
    private static let popoverWidth: CGFloat = NotchPopoverStyle.listWidth
    private static let searchTopGap: CGFloat = 8
    private static let searchHeight: CGFloat = 24
    private static var searchBottomGap: CGFloat { NotchGlass.isOn ? NotchPopoverStyle.sectionSpacing : 8 }
    private static let scrollBottomGap: CGFloat = 6
    private static var rowSpacing: CGFloat { NotchPopoverStyle.rowGap(4) }
    private static let baseRowHeight: CGFloat = 30
    private static let chipRowExtraHeight: CGFloat = 23
    private static let emptyStateHeight: CGFloat = 104

    /// Tallest the list may be: everything around it stays on screen too.
    private static var maxListHeight: CGFloat {
        NotchPopoverStyle.listHeightLimit(NotchPopoverStyle.maxScrollableListHeight, chrome: NotchPopoverStyle.headerHeight
            + searchTopGap + searchHeight + searchBottomGap + scrollBottomGap + NotchPopoverStyle.footerHeight)
    }

    weak var hostPopover: NSPopover?
    private var entries: [NotchClipEntry]
    private var filteredEntries: [NotchClipEntry] = []
    private var rowViews: [NotchClipRowView] = []
    private var selectedIndex: Int = 0
    private var plainTextMode: Bool
    private var isPaused: Bool
    private var persistPinned: Bool

    private let ignoredBundleIDsProvider: () -> [String]
    private let onSelect: (NotchClipEntry, Bool) -> Void
    private let onCopyString: (String) -> Void
    private let onTogglePin: (UUID) -> Void
    private let onTogglePlainText: (Bool) -> Void
    private let onTogglePause: (Bool) -> Void
    private let onTogglePersistPinned: (Bool) -> Void
    private let onToggleIgnoredBundleID: (String) -> Void
    private let onClearUnpinned: () -> Void
    private let onClearAll: () -> Void
    private let onRequestClose: () -> Void

    private let searchField = FirstMouseSearchField.make()
    private let scrollView = NotchFadingScrollView()
    private let listStack = NSStackView()
    private let docView = NotchFlippedView()
    private var scrollHeightConstraint: NSLayoutConstraint?
    private let statusBadge = NSTextField(labelWithString: "")
    private let feedbackLabel = NSTextField(labelWithString: "")
    private var settingsButton: FirstMouseButton!
    private var feedbackResetWork: DispatchWorkItem?
    private var keyMonitor: Any?

    init(
        entries: [NotchClipEntry],
        plainTextMode: Bool,
        isPaused: Bool,
        persistPinned: Bool,
        ignoredBundleIDsProvider: @escaping () -> [String],
        onSelect: @escaping (NotchClipEntry, Bool) -> Void,
        onCopyString: @escaping (String) -> Void,
        onTogglePin: @escaping (UUID) -> Void,
        onTogglePlainText: @escaping (Bool) -> Void,
        onTogglePause: @escaping (Bool) -> Void,
        onTogglePersistPinned: @escaping (Bool) -> Void,
        onToggleIgnoredBundleID: @escaping (String) -> Void,
        onClearUnpinned: @escaping () -> Void,
        onClearAll: @escaping () -> Void,
        onRequestClose: @escaping () -> Void
    ) {
        self.entries = entries
        self.plainTextMode = plainTextMode
        self.isPaused = isPaused
        self.persistPinned = persistPinned
        self.ignoredBundleIDsProvider = ignoredBundleIDsProvider
        self.onSelect = onSelect
        self.onCopyString = onCopyString
        self.onTogglePin = onTogglePin
        self.onTogglePlainText = onTogglePlainText
        self.onTogglePause = onTogglePause
        self.onTogglePersistPinned = onTogglePersistPinned
        self.onToggleIgnoredBundleID = onToggleIgnoredBundleID
        self.onClearUnpinned = onClearUnpinned
        self.onClearAll = onClearAll
        self.onRequestClose = onRequestClose
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeKeyMonitor()
        feedbackResetWork?.cancel()
        feedbackResetWork = nil
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        installKeyMonitor()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        removeKeyMonitor()
    }

    override func loadView() {
        let width: CGFloat = Self.popoverWidth
        let inset = NotchPopoverStyle.contentInset
        let initialListHeight = min(
            Self.maxListHeight,
            max(Self.emptyStateHeight, CGFloat(entries.count) * (Self.baseRowHeight + Self.rowSpacing))
        )
        let chromeHeight = NotchPopoverStyle.headerHeight
            + Self.searchTopGap
            + Self.searchHeight
            + Self.searchBottomGap
            + Self.scrollBottomGap
            + NotchPopoverStyle.footerHeight
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: chromeHeight + initialListHeight))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        statusBadge.font = NotchPopoverStyle.secondaryFont
        statusBadge.translatesAutoresizingMaskIntoConstraints = false

        settingsButton = NotchPopoverStyle.makeOverflowMenuButton(
            symbolName: "ellipsis.circle",
            accessibilityLabel: "Clipboard Settings"
        ) { [weak self] in
            self?.buildOptionsMenu() ?? NSMenu()
        }
        updateStatusBadge()

        let header = NotchPopoverStyle.makeHeader(
            title: "Clipboard",
            trailingViews: [statusBadge, settingsButton],
            showsDivider: true
        )

        searchField.placeholderString = "Search"
        searchField.font = NotchPopoverStyle.bodyFont
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = Self.rowSpacing
        listStack.translatesAutoresizingMaskIntoConstraints = false

        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(listStack)
        scrollView.documentView = docView

        feedbackLabel.font = NotchPopoverStyle.secondaryFont
        feedbackLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.accent
        feedbackLabel.alignment = .right
        feedbackLabel.setContentHuggingPriority(.required, for: .horizontal)
        feedbackLabel.translatesAutoresizingMaskIntoConstraints = false

        let hintStack = NSStackView(views: [
            NotchPopoverStyle.makeKeyHint("↩ Copy"),
            NotchPopoverStyle.makeKeyHint(NotchGlass.isOn ? "⌘1–9 Quick Copy" : "⌘1–9 Quick copy"),
        ])
        hintStack.orientation = .horizontal
        hintStack.alignment = .centerY
        hintStack.spacing = 4

        let footer = NotchPopoverStyle.makeFooterBar(
            leadingViews: [hintStack],
            trailingViews: [feedbackLabel],
            showsDivider: true
        )

        root.addSubview(header)
        root.addSubview(searchField)
        root.addSubview(scrollView)
        root.addSubview(footer)

        let heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: initialListHeight)
        scrollHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            searchField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Self.searchTopGap),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: NotchPopoverStyle.textInset),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.textInset),
            searchField.heightAnchor.constraint(equalToConstant: Self.searchHeight),

            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: Self.searchBottomGap),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            heightConstraint,
            scrollView.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -Self.scrollBottomGap),

            listStack.topAnchor.constraint(equalTo: docView.topAnchor),
            listStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        view = root
        rebuildRows()
        updatePreferredSize(resetScrollToTop: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        updatePreferredSize(resetScrollToTop: true)
    }

    private static func column(_ icon: NSImage) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            icon.draw(in: NSRect(x: rect.midX - icon.size.width / 2, y: rect.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height))
            return true
        }
        image.isTemplate = icon.isTemplate
        image.accessibilityDescription = icon.accessibilityDescription
        return image
    }

    private func measuredListHeight() -> CGFloat {
        guard !filteredEntries.isEmpty else { return Self.emptyStateHeight }
        var total: CGFloat = 0
        for (idx, entry) in filteredEntries.enumerated() {
            let hasChips = (idx == selectedIndex) && hasSmartActionChips(for: entry)
            total += Self.baseRowHeight + (hasChips ? Self.chipRowExtraHeight : 0)
            if idx < filteredEntries.count - 1 {
                total += Self.rowSpacing
            }
        }
        return total
    }

    private func updatePreferredSize(resetScrollToTop: Bool = false) {
        let naturalHeight = measuredListHeight()
        let visibleListHeight = min(
            Self.maxListHeight,
            max(NotchGlass.isOn && !filteredEntries.isEmpty ? 0 : Self.emptyStateHeight, naturalHeight)
        )
        scrollHeightConstraint?.constant = visibleListHeight

        let chromeHeight = NotchPopoverStyle.headerHeight
            + Self.searchTopGap
            + Self.searchHeight
            + Self.searchBottomGap
            + Self.scrollBottomGap
            + NotchPopoverStyle.footerHeight
        NotchPopoverStyle.updatePopoverSize(
            for: self,
            popover: hostPopover,
            width: Self.popoverWidth,
            height: chromeHeight + visibleListHeight
        )
        if resetScrollToTop && isViewLoaded {
            view.layoutSubtreeIfNeeded()
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    // MARK: - Keyboard Navigation

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.view.window, event.window === win else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if event.keyCode == 53 { // ESC
                StudioSimulator.popUpUsedEscape()
                self.onRequestClose()
                return nil
            }

            if mods.contains(.command), let chars = event.charactersIgnoringModifiers,
               let digit = Int(chars), (1...9).contains(digit) {
                let idx = digit - 1
                if idx < self.filteredEntries.count {
                    self.onSelect(self.filteredEntries[idx], false)
                    return nil
                }
            }

            let isComposing = (win.firstResponder as? NSTextView)?.hasMarkedText() == true
            switch event.keyCode {
            case 125: // Down arrow
                if isComposing { return event }
                self.moveSelection(by: 1)
                return nil
            case 126: // Up arrow
                if isComposing { return event }
                self.moveSelection(by: -1)
                return nil
            case 36, 76: // Return / Enter
                if isComposing { return event }
                guard !self.filteredEntries.isEmpty else { return nil }
                let safeIdx = max(0, min(self.filteredEntries.count - 1, self.selectedIndex))
                let forcePlain = mods.contains(.shift)
                self.onSelect(self.filteredEntries[safeIdx], forcePlain)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func hasSmartActionChips(for entry: NotchClipEntry) -> Bool {
        switch entry.kind {
        case .link, .color:
            return true
        case .text(let raw):
            return NotchClipSmartActions.validWebURL(from: raw) != nil
                || NotchClipSmartActions.strippingTrackingParams(from: raw) != nil
                || NotchClipSmartActions.prettyPrintedJSON(from: raw) != nil
        case .image:
            return false
        }
    }

    private func moveSelection(by delta: Int) {
        guard !filteredEntries.isEmpty else { return }
        let previous = selectedIndex
        let next = max(0, min(filteredEntries.count - 1, selectedIndex + delta))
        guard next != previous else { return }
        selectedIndex = next
        let prevHadChips = (0..<filteredEntries.count).contains(previous) && hasSmartActionChips(for: filteredEntries[previous])
        let nextHasChips = hasSmartActionChips(for: filteredEntries[next])
        if prevHadChips || nextHasChips {
            rebuildRows()
        } else {
            updateRowHighlightsOnly()
        }
        scrollSelectedRowIntoView()
    }

    private func scrollSelectedRowIntoView() {
        guard selectedIndex >= 0, selectedIndex < rowViews.count else { return }
        let row = rowViews[selectedIndex]
        row.scrollToVisible(row.bounds.insetBy(dx: 0, dy: -6))
    }

    // MARK: - State & Row Rendering

    func updateState(entries newEntries: [NotchClipEntry], isPaused: Bool, persistPinned: Bool) {
        let shouldResetScroll = newEntries.count < self.entries.count || newEntries.isEmpty
        self.entries = newEntries
        self.isPaused = isPaused
        self.persistPinned = persistPinned
        updateStatusBadge()
        rebuildRows()
        if shouldResetScroll {
            updatePreferredSize(resetScrollToTop: true)
        }
    }

    private func updateStatusBadge() {
        if isPaused {
            NotchPopoverStyle.warn(statusBadge, "Paused", .systemOrange)
            NotchPopoverStyle.styleActionButton(settingsButton, style: .ghost, active: true)
        } else if NotchClipboardHistory.shared.needsPastePermission {
            NotchPopoverStyle.warn(statusBadge, "Needs permission", .systemOrange)
            NotchPopoverStyle.styleActionButton(settingsButton, style: .ghost, active: true)
        } else if persistPinned {
            statusBadge.stringValue = "Keeps pinned"
            statusBadge.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.accent
            NotchPopoverStyle.styleActionButton(settingsButton, style: .ghost, active: false)
        } else {
            statusBadge.stringValue = "Clears at sleep"
            statusBadge.textColor = NotchPopoverStyle.secondaryText
            NotchPopoverStyle.styleActionButton(settingsButton, style: .ghost, active: false)
        }
    }

    private func flashFeedback(_ message: String) {
        feedbackResetWork?.cancel()
        feedbackLabel.stringValue = message
        let work = DispatchWorkItem { [weak self] in
            self?.feedbackLabel.stringValue = ""
            self?.feedbackResetWork = nil
        }
        feedbackResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    func controlTextDidChange(_ obj: Notification) {
        NotchPopoverRegistry.shared.recordTypingActivity()
        selectedIndex = 0
        rebuildRows()
        updatePreferredSize(resetScrollToTop: true)
    }

    private func rebuildRows() {
        NotchPopoverMotion.rebuild(listStack, rows: { rowViews.map { ($0.entryID, $0 as NSView) } }) { makeRows() }
    }

    private func makeRows() {
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rowViews.removeAll()

        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        filteredEntries = query.isEmpty ? entries : entries.filter {
            $0.kind.previewLabel.lowercased().contains(query)
        }

        if filteredEntries.isEmpty {
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: isPaused ? "pause.circle" : "doc.on.clipboard",
                title: entries.isEmpty
                    ? (isPaused ? "Recording is paused" : "Nothing copied yet")
                    : "No clips match “\(searchField.stringValue)”",
                subtitle: entries.isEmpty
                    ? (isPaused ? "Resume recording from the ⋯ menu."
                        : NotchClipboardHistory.shared.needsPastePermission ? "To record every copy, see the ⋯ menu." : "Anything you copy appears here.")
                    : "Try a different word."
            )
            listStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            updatePreferredSize()
            return
        }

        selectedIndex = max(0, min(filteredEntries.count - 1, selectedIndex))

        for (idx, entry) in filteredEntries.enumerated() {
            let isSelected = (idx == selectedIndex)
            let row = NotchClipRowView(entryID: entry.id, rowIndex: idx)
            row.isSelected = isSelected
            row.onHoverChanged = { [weak self] hoveredIdx, entered in
                guard let self, entered, hoveredIdx != self.selectedIndex else { return }
                let previous = self.selectedIndex
                self.selectedIndex = hoveredIdx
                let prevHadChips = (0..<self.filteredEntries.count).contains(previous) && self.hasSmartActionChips(for: self.filteredEntries[previous])
                let nextHasChips = (0..<self.filteredEntries.count).contains(hoveredIdx) && self.hasSmartActionChips(for: self.filteredEntries[hoveredIdx])
                if prevHadChips || nextHasChips {
                    self.rebuildRows()
                } else {
                    self.updateRowHighlightsOnly()
                }
            }
            row.menuProvider = { [weak self] in
                self?.makeContextMenu(for: entry) ?? NSMenu()
            }

            let rowTitle: String
            if case .image = entry.kind, entry.isCompacted {
                rowTitle = "\(entry.kind.previewLabel) (compact)"
            } else {
                rowTitle = entry.kind.previewLabel
            }

            let btn = FirstMouseButton(title: rowTitle, target: self, action: #selector(handleSelect(_:)))
            btn.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.alignment = .left
            btn.lineBreakMode = .byTruncatingTail
            btn.font = NSFont.systemFont(ofSize: 11.5, weight: entry.isPinned || isSelected ? NotchPopoverStyle.weight(.semibold) : .regular)
            btn.contentTintColor = NotchPopoverStyle.primaryText
            btn.imagePosition = .imageLeading
            btn.translatesAutoresizingMaskIntoConstraints = false

            switch entry.kind {
            case .color(_, let r, let g, let b):
                let swatch = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
                    let radius = NotchPopoverStyle.microRadius
                    NSColor(red: r, green: g, blue: b, alpha: 1.0).setFill()
                    NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius).fill()
                    NSColor(white: 1.0, alpha: 0.35).setStroke()
                    NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius).stroke()
                    return true
                }
                btn.image = swatch
            case .image(let pngData, _, _):
                if let img = NSImage(data: pngData) {
                    btn.image = img.resize(maxSize: NSSize(width: 22, height: 18))
                }
            case .link:
                btn.image = notchWingSymbol("link", description: "Link", size: 12, color: NotchPopoverStyle.accent)
            case .text:
                btn.image = notchWingSymbol("doc.text", description: "Text", size: 12)
            }

            let indexLabel = NSTextField(labelWithString: idx < 9 ? "\(idx + 1)" : "")
            indexLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: NotchPopoverStyle.weight(.medium))
            indexLabel.textColor = NotchPopoverStyle.mutedHintText
            indexLabel.alignment = .right
            indexLabel.translatesAutoresizingMaskIntoConstraints = false

            let pinBtn = FirstMouseButton(title: "", target: self, action: #selector(handlePin(_:)))
            pinBtn.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            pinBtn.bezelStyle = .inline
            pinBtn.isBordered = false
            pinBtn.image = notchWingSymbol(
                entry.isPinned ? "pin.fill" : "pin",
                description: entry.isPinned ? "Unpin" : "Pin snippet",
                size: 11,
                color: NotchGlass.isOn ? NotchPopoverStyle.secondaryText : entry.isPinned ? NotchPopoverStyle.accent : NSColor(white: 1.0, alpha: 0.42)
            )
            if NotchGlass.isOn {
                // Shown when pinned or on the row in hand; there for keys and VoiceOver either way.
                (row.pin, row.keepsPin) = (pinBtn, entry.isPinned)
                row.isSelected = isSelected
                // Every glyph takes the same room, so every row's words start in line.
                if let icon = btn.image { btn.image = Self.column(icon) }
            }
            pinBtn.toolTip = entry.isPinned ? "Unpin snippet" : "Pin snippet to top"
            pinBtn.translatesAutoresizingMaskIntoConstraints = false

            let topRow = NSView()
            topRow.translatesAutoresizingMaskIntoConstraints = false
            topRow.addSubview(indexLabel)
            topRow.addSubview(btn)
            topRow.addSubview(pinBtn)
            row.addSubview(topRow)

            NSLayoutConstraint.activate([
                topRow.topAnchor.constraint(equalTo: row.topAnchor, constant: 3),
                topRow.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: NotchPopoverStyle.rowPad(6)),
                topRow.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -4),
                topRow.heightAnchor.constraint(equalToConstant: 24),

                indexLabel.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
                indexLabel.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
                indexLabel.widthAnchor.constraint(equalToConstant: 12),

                btn.leadingAnchor.constraint(equalTo: indexLabel.trailingAnchor, constant: 4),
                btn.trailingAnchor.constraint(equalTo: pinBtn.leadingAnchor, constant: -4),
                btn.topAnchor.constraint(equalTo: topRow.topAnchor),
                btn.bottomAnchor.constraint(equalTo: topRow.bottomAnchor),

                pinBtn.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
                pinBtn.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
                pinBtn.widthAnchor.constraint(equalToConstant: 22),
                pinBtn.heightAnchor.constraint(equalToConstant: 22),
            ])

            let chips = isSelected ? makeSmartActionChips(for: entry) : []
            if !chips.isEmpty {
                let chipRow = NSStackView(views: chips)
                chipRow.orientation = .horizontal
                chipRow.alignment = .centerY
                chipRow.spacing = 4
                chipRow.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(chipRow)
                NSLayoutConstraint.activate([
                    chipRow.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 2),
                    chipRow.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: NotchPopoverStyle.rowPad(6) + 16),
                    chipRow.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -6),
                    chipRow.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -5),
                ])
            } else {
                topRow.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -3).isActive = true
            }

            rowViews.append(row)
            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
        }
        updatePreferredSize()
    }

    private func updateRowHighlightsOnly() {
        for (idx, row) in rowViews.enumerated() {
            row.isSelected = (idx == selectedIndex)
        }
    }

    // MARK: - Smart Actions (Chips + Context Menu)

    private func makeSmartActionChips(for entry: NotchClipEntry) -> [NSView] {
        var chips: [NSView] = []
        switch entry.kind {
        case .link(let raw):
            chips.append(makeChipButton(title: "Open", symbol: "safari", entryID: entry.id, action: #selector(handleOpenURL(_:))))
            if NotchClipSmartActions.strippingTrackingParams(from: raw) != nil {
                chips.append(makeChipButton(title: NotchGlass.isOn ? "Remove Tracking" : "Remove tracking", symbol: "wand.and.stars", entryID: entry.id, action: #selector(handleStripTracking(_:))))
            }
        case .color:
            chips.append(makeChipButton(title: "HEX", entryID: entry.id, action: #selector(handleCopyHEX(_:))))
            chips.append(makeChipButton(title: "RGB", entryID: entry.id, action: #selector(handleCopyRGB(_:))))
            chips.append(makeChipButton(title: "HSL", entryID: entry.id, action: #selector(handleCopyHSL(_:))))
        case .text(let raw):
            if NotchClipSmartActions.validWebURL(from: raw) != nil {
                chips.append(makeChipButton(title: "Open", symbol: "safari", entryID: entry.id, action: #selector(handleOpenURL(_:))))
            }
            if NotchClipSmartActions.strippingTrackingParams(from: raw) != nil {
                chips.append(makeChipButton(title: NotchGlass.isOn ? "Remove Tracking" : "Remove tracking", symbol: "wand.and.stars", entryID: entry.id, action: #selector(handleStripTracking(_:))))
            }
            if NotchClipSmartActions.prettyPrintedJSON(from: raw) != nil {
                chips.append(makeChipButton(title: "Format JSON", symbol: "curlybraces", entryID: entry.id, action: #selector(handleFormatJSON(_:))))
            }
        case .image:
            break
        }
        return chips
    }

    private func makeChipButton(title: String, symbol: String? = nil, entryID: UUID, action: Selector) -> FirstMouseButton {
        let btn = NotchPopoverStyle.makeActionButton(
            title: title,
            symbolName: symbol,
            style: .compact,
            target: self,
            action: action
        )
        btn.identifier = NSUserInterfaceItemIdentifier(entryID.uuidString)
        btn.horizontalPadding = 6
        btn.buttonHeight = 19
        btn.heightAnchor.constraint(equalToConstant: 19).isActive = true
        return btn
    }

    private func makeContextMenu(for entry: NotchClipEntry) -> NSMenu {
        let menu = NSMenu()

        let pasteItem = NSMenuItem(title: "Copy", action: #selector(handleContextCopy(_:)), keyEquivalent: "")
        pasteItem.target = self
        pasteItem.representedObject = entry.id
        menu.addItem(pasteItem)

        let plainItem = NSMenuItem(title: "Copy as Plain Text", action: #selector(handleContextCopyPlain(_:)), keyEquivalent: "")
        plainItem.target = self
        plainItem.representedObject = entry.id
        menu.addItem(plainItem)

        menu.addItem(.separator())

        switch entry.kind {
        case .link(let raw):
            let openItem = NSMenuItem(title: "Open Link", action: #selector(handleOpenURL(_:)), keyEquivalent: "")
            openItem.target = self
            openItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            menu.addItem(openItem)

            if NotchClipSmartActions.strippingTrackingParams(from: raw) != nil {
                let stripItem = NSMenuItem(title: "Remove Link Tracking", action: #selector(handleStripTracking(_:)), keyEquivalent: "")
                stripItem.target = self
                stripItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
                menu.addItem(stripItem)
            }
        case .color:
            let hexItem = NSMenuItem(title: "Copy as HEX", action: #selector(handleCopyHEX(_:)), keyEquivalent: "")
            hexItem.target = self
            hexItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            menu.addItem(hexItem)

            let rgbItem = NSMenuItem(title: "Copy as RGB(…)", action: #selector(handleCopyRGB(_:)), keyEquivalent: "")
            rgbItem.target = self
            rgbItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            menu.addItem(rgbItem)

            let hslItem = NSMenuItem(title: "Copy as HSL(…)", action: #selector(handleCopyHSL(_:)), keyEquivalent: "")
            hslItem.target = self
            hslItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            menu.addItem(hslItem)
        case .text(let raw):
            if NotchClipSmartActions.validWebURL(from: raw) != nil {
                let openItem = NSMenuItem(title: "Open Link", action: #selector(handleOpenURL(_:)), keyEquivalent: "")
                openItem.target = self
                openItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
                menu.addItem(openItem)
            }
            if NotchClipSmartActions.strippingTrackingParams(from: raw) != nil {
                let stripItem = NSMenuItem(title: "Remove Link Tracking", action: #selector(handleStripTracking(_:)), keyEquivalent: "")
                stripItem.target = self
                stripItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
                menu.addItem(stripItem)
            }
            if NotchClipSmartActions.prettyPrintedJSON(from: raw) != nil {
                let jsonItem = NSMenuItem(title: "Format & Copy JSON", action: #selector(handleFormatJSON(_:)), keyEquivalent: "")
                jsonItem.target = self
                jsonItem.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
                menu.addItem(jsonItem)
            }
        case .image:
            break
        }

        menu.addItem(.separator())
        let pinItem = NSMenuItem(title: entry.isPinned ? "Unpin Snippet" : "Pin Snippet", action: #selector(handleContextPin(_:)), keyEquivalent: "")
        pinItem.target = self
        pinItem.representedObject = entry.id
        menu.addItem(pinItem)
        return menu
    }

    private func entry(from sender: Any?) -> NotchClipEntry? {
        if let btn = sender as? NSControl, let raw = btn.identifier?.rawValue, let id = UUID(uuidString: raw) {
            return entries.first { $0.id == id }
        }
        if let item = sender as? NSMenuItem, let raw = item.identifier?.rawValue, let id = UUID(uuidString: raw) {
            return entries.first { $0.id == id }
        }
        return nil
    }

    @objc private func handleOpenURL(_ sender: Any?) {
        guard let entry = entry(from: sender),
              let text = entry.kind.plainTextValue,
              let url = NotchClipSmartActions.validWebURL(from: text) else { return }
        NSWorkspace.shared.open(url)
        flashFeedback("Opened")
    }

    @objc private func handleStripTracking(_ sender: Any?) {
        guard let entry = entry(from: sender),
              let text = entry.kind.plainTextValue,
              let cleaned = NotchClipSmartActions.strippingTrackingParams(from: text) else { return }
        onCopyString(cleaned)
        flashFeedback("Copied clean link ✓")
    }

    @objc private func handleCopyHEX(_ sender: Any?) {
        guard let entry = entry(from: sender),
              case .color(_, let r, let g, let b) = entry.kind else { return }
        onCopyString(NotchClipSmartActions.hexString(r: r, g: g, b: b))
        flashFeedback("Copied HEX ✓")
    }

    @objc private func handleCopyRGB(_ sender: Any?) {
        guard let entry = entry(from: sender),
              case .color(_, let r, let g, let b) = entry.kind else { return }
        onCopyString(NotchClipSmartActions.rgbString(r: r, g: g, b: b))
        flashFeedback("Copied RGB ✓")
    }

    @objc private func handleCopyHSL(_ sender: Any?) {
        guard let entry = entry(from: sender),
              case .color(_, let r, let g, let b) = entry.kind else { return }
        onCopyString(NotchClipSmartActions.hslString(r: r, g: g, b: b))
        flashFeedback("Copied HSL ✓")
    }

    @objc private func handleFormatJSON(_ sender: Any?) {
        guard let entry = entry(from: sender),
              let text = entry.kind.plainTextValue,
              let formatted = NotchClipSmartActions.prettyPrintedJSON(from: text) else { return }
        onCopyString(formatted)
        flashFeedback("Formatted JSON ✓")
    }

    // MARK: - Options / Ignore Apps Menu

    private func buildOptionsMenu() -> NSMenu {
        let menu = NSMenu()

        if NotchClipboardHistory.shared.needsPastePermission {
            let allow = NSMenuItem(title: "Allow Recording Every Copy…", action: #selector(openPasteSettings), keyEquivalent: "")
            allow.target = self
            menu.addItem(allow)
            menu.addItem(.separator())
        }

        let pauseItem = NSMenuItem(title: "Pause Recording", action: #selector(handleTogglePause), keyEquivalent: "")
        pauseItem.target = self
        pauseItem.state = isPaused ? .on : .off
        menu.addItem(pauseItem)

        let plainItem = NSMenuItem(title: "Always Copy as Plain Text", action: #selector(handleTogglePlainText), keyEquivalent: "")
        plainItem.target = self
        plainItem.state = plainTextMode ? .on : .off
        menu.addItem(plainItem)

        let persistItem = NSMenuItem(title: "Keep Pinned Clips After Sleep or Quit", action: #selector(handleTogglePersistPinned), keyEquivalent: "")
        persistItem.target = self
        persistItem.state = persistPinned ? .on : .off
        menu.addItem(persistItem)

        menu.addItem(.separator())

        let customIgnored = ignoredBundleIDsProvider()
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           let frontID = frontApp.bundleIdentifier,
           frontID != Bundle.main.bundleIdentifier {
            let name = frontApp.localizedName ?? frontID
            let isIgnored = customIgnored.contains(frontID) || NotchClipboardHistory.defaultIgnoredBundleIDs.contains(frontID)
            let ignoreFront = NSMenuItem(
                title: "Ignore \(name)",
                action: #selector(handleToggleIgnoredApp(_:)),
                keyEquivalent: ""
            )
            ignoreFront.target = self
            ignoreFront.representedObject = frontID
            ignoreFront.state = isIgnored ? .on : .off
            ignoreFront.isEnabled = !NotchClipboardHistory.defaultIgnoredBundleIDs.contains(frontID)
            menu.addItem(ignoreFront)
        }

        if !customIgnored.isEmpty {
            let headerItem = NSMenuItem(title: "Ignored Apps", action: nil, keyEquivalent: "")
            headerItem.isEnabled = false
            menu.addItem(headerItem)
            for bundleID in customIgnored {
                let appName = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
                    ?? bundleID.split(separator: ".").last.map(String.init)
                    ?? bundleID
                let item = NSMenuItem(title: appName, action: #selector(handleToggleIgnoredApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = bundleID
                item.state = .on
                menu.addItem(item)
            }
        } else {
            let note = NSMenuItem(title: "Password managers are always ignored", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }

        menu.addItem(.separator())

        let clearUnpinned = NSMenuItem(title: "Clear Unpinned", action: #selector(handleClearUnpinned), keyEquivalent: "")
        clearUnpinned.target = self
        menu.addItem(clearUnpinned)

        let clearAll = NSMenuItem(title: "Clear All History", action: #selector(handleClearAll), keyEquivalent: "")
        clearAll.target = self
        menu.addItem(clearAll)

        return menu
    }

    @objc private func openPasteSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleTogglePause() {
        isPaused.toggle()
        onTogglePause(isPaused)
        updateStatusBadge()
        flashFeedback(isPaused ? "Recording paused" : "Recording resumed")
    }

    @objc private func handleTogglePlainText() {
        plainTextMode.toggle()
        onTogglePlainText(plainTextMode)
        flashFeedback(plainTextMode ? "Plain text on" : "Plain text off")
    }

    @objc private func handleTogglePersistPinned() {
        persistPinned.toggle()
        onTogglePersistPinned(persistPinned)
        updateStatusBadge()
        flashFeedback(persistPinned ? "Pinned clips are kept" : "Clears at sleep")
    }

    @objc private func handleToggleIgnoredApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        onToggleIgnoredBundleID(bundleID)
        flashFeedback("Ignored apps updated")
    }

    // MARK: - Selection & Pin Handlers

    @objc private func handleSelect(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let id = UUID(uuidString: raw),
              let entry = entries.first(where: { $0.id == id }) else { return }
        let forcePlain = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        onSelect(entry, forcePlain)
    }

    @objc private func handleContextCopy(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let entry = entries.first(where: { $0.id == id }) else { return }
        onSelect(entry, false)
    }

    @objc private func handleContextCopyPlain(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let entry = entries.first(where: { $0.id == id }) else { return }
        onSelect(entry, true)
    }

    @objc private func handlePin(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let id = UUID(uuidString: raw) else { return }
        onTogglePin(id)
    }

    @objc private func handleContextPin(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onTogglePin(id)
    }

    @objc private func handleClearUnpinned() {
        onClearUnpinned()
        flashFeedback("Cleared unpinned")
    }

    @objc private func handleClearAll() {
        onClearAll()
        flashFeedback("Cleared all")
    }
}

// MARK: - 6. Rich Now Playing Popover (Shared by MusicBarItem & NotchMiniMediaBarItem)

/// What is playing, for the music tile.
struct NotchTrack: Equatable {
    let title: String
    let artist: String
    let isPlaying: Bool
    let duration: TimeInterval
    let position: TimeInterval
    let fetchedAt: Date
    let player: String
    let artworkURL: String

    var key: String { "\(player)|\(artist)|\(title)" }
    var progress: Double? {
        guard duration > 0 else { return nil }
        return min(1, max(0, (position + (isPlaying ? Date().timeIntervalSince(fetchedAt) : 0)) / duration))
    }
}

final class NotchNowPlayingPopoverViewController: NSViewController {
    weak var hostPopover: NSPopover?

    private enum ActivePlayer: String {
        case spotify = "com.spotify.client"
        case music = "com.apple.Music"

        var displayName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            }
        }
    }

    private enum TransportCommand {
        case previous
        case playPause
        case next
    }

    private struct NowPlayingSnapshot {
        let player: ActivePlayer?
        let title: String
        let artist: String
        let isPlaying: Bool
        let duration: TimeInterval
        let position: TimeInterval
        let artworkURL: String
        let fetchedAt: Date

        var trackKey: String {
            guard let player else { return "" }
            return "\(player.rawValue)|\(artist)|\(title)|\(artworkURL)"
        }
    }

    private static var queryQueue: DispatchQueue { PlayerLink.queue }
    private static let playerStateStopped: OSType = 0x6b505353 // 'kPSS'
    private static let playerStatePlaying: OSType = 0x6b505350 // 'kPSP'
    private static let playerStatePaused: OSType = 0x6b505370  // 'kPSp'

    /// Placed by its own edges: a symbol's margins would push the picture off the pop-up's lines.
    private final class ArtworkView: NSImageView {
        override var alignmentRectInsets: NSEdgeInsets { NotchGlass.isOn ? NSEdgeInsets() : super.alignmentRectInsets }
    }
    private let artworkView = ArtworkView()
    private let titleLabel = NSTextField(labelWithString: "Nothing Playing")
    private let artistLabel = NSTextField(labelWithString: "Play music in Spotify or Music")
    private let playerBadgeLabel = NSTextField(labelWithString: "")
    private let playerBadgeView = NSView()
    private let elapsedLabel = NSTextField(labelWithString: "0:00")
    private let durationLabel = NSTextField(labelWithString: "0:00")
    private let progressSlider = FirstMouseSlider.make(value: 0)
    private let prevButton = NotchTransportButton(title: "", target: nil, action: nil)
    private let playPauseButton = NotchTransportButton(title: "", target: nil, action: nil)
    private let nextButton = NotchTransportButton(title: "", target: nil, action: nil)
    private let openPlayerButton = FirstMouseButton(title: "Open Player", target: nil, action: nil)

    private var snapshot = NowPlayingSnapshot(
        player: nil,
        title: "",
        artist: "",
        isPlaying: false,
        duration: 0,
        position: 0,
        artworkURL: "",
        fetchedAt: Date()
    )

    private var tickTimer: Timer?
    private var delayedRefreshWork: DispatchWorkItem?
    private var spotifyObserver: NSObjectProtocol?
    private var musicObserver: NSObjectProtocol?
    private var isObserving = false
    private var isScrubbing = false
    private var isFetching = false
    private var lastArtworkKey = ""
    private var lastEndRefreshTime: Date = .distantPast
    private var artworkTask: URLSessionDataTask?
    private var viewVisible = false
#if STUDIO_SELF_TEST
    static var checksKeepOffline = false

    func checkShow(title: String, artist: String) {
        applySnapshot(NowPlayingSnapshot(player: title.isEmpty ? nil : .spotify, title: title, artist: artist, isPlaying: true,
                                         duration: 3725, position: 1810, artworkURL: "", fetchedAt: Date()), fetchArtwork: false)
    }
#endif

    deinit {
        teardownLiveUpdates()
    }

    override func loadView() {
        let width: CGFloat = 304
        let height: CGFloat = NotchGlass.isOn ? 189 : 144
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        artworkView.translatesAutoresizingMaskIntoConstraints = false
        artworkView.wantsLayer = true
        artworkView.layer?.cornerRadius = 8
        artworkView.layer?.masksToBounds = true
        artworkView.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1.0).cgColor
        artworkView.layer?.borderWidth = 0.75
        artworkView.layer?.borderColor = NSColor(white: 1.0, alpha: 0.12).cgColor
        artworkView.imageScaling = .scaleProportionallyUpOrDown
        artworkView.imageAlignment = .alignCenter
        artworkView.image = fallbackArtworkImage()
        root.addSubview(artworkView)

        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = NSColor(white: 1.0, alpha: 0.95)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(titleLabel)

        playerBadgeView.translatesAutoresizingMaskIntoConstraints = false
        playerBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        playerBadgeView.setContentHuggingPriority(.required, for: .horizontal)
        playerBadgeView.wantsLayer = true
        playerBadgeView.layer?.cornerRadius = 4
        // On glass the player is a status in plain words, not something to press.
        playerBadgeView.layer?.backgroundColor = NotchPalette.current.rim.withAlphaComponent(NotchGlass.isOn ? 0 : 0.18).cgColor
        playerBadgeView.layer?.borderWidth = 0.6
        playerBadgeView.layer?.borderColor = NotchPopoverStyle.outline(NotchPalette.current.rim.withAlphaComponent(0.42)).cgColor
        playerBadgeView.isHidden = true

        playerBadgeLabel.font = NSFont.systemFont(ofSize: 9.5, weight: NotchPopoverStyle.weight(.semibold, glass: .medium))
        playerBadgeLabel.textColor = NotchPalette.current.rim
        if NotchGlass.isOn {
            (playerBadgeLabel.font, playerBadgeLabel.textColor) = (NotchPopoverStyle.secondaryFont, NotchPopoverStyle.secondaryText)
        }
        playerBadgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        playerBadgeLabel.translatesAutoresizingMaskIntoConstraints = false
        playerBadgeView.addSubview(playerBadgeLabel)
        root.addSubview(playerBadgeView)

        artistLabel.font = NSFont.systemFont(ofSize: 11.5, weight: NotchPopoverStyle.weight(.medium))
        artistLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NSColor(white: 1.0, alpha: 0.64)
        artistLabel.lineBreakMode = .byTruncatingTail
        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(artistLabel)

        elapsedLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: NotchPopoverStyle.weight(.medium))
        elapsedLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NSColor(white: 1.0, alpha: 0.62)
        elapsedLabel.alignment = .left
        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(elapsedLabel)

        durationLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: NotchPopoverStyle.weight(.medium))
        durationLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NSColor(white: 1.0, alpha: 0.62)
        durationLabel.alignment = .right
        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(durationLabel)

        progressSlider.translatesAutoresizingMaskIntoConstraints = false
        progressSlider.isContinuous = true
        progressSlider.isEnabled = false
        progressSlider.controlSize = .small
        progressSlider.target = self
        progressSlider.action = #selector(sliderChanged(_:))
        root.addSubview(progressSlider)

        configureTransportButton(prevButton, symbol: "backward.fill", tooltip: "Previous Track", action: #selector(handlePrev))
        configureTransportButton(playPauseButton, symbol: "play.fill", tooltip: "Play / Pause", action: #selector(handlePlayPause))
        configureTransportButton(nextButton, symbol: "forward.fill", tooltip: "Next Track", action: #selector(handleNext))

        let controlsStack = NSStackView(views: [prevButton, playPauseButton, nextButton])
        controlsStack.orientation = .horizontal
        controlsStack.alignment = .centerY
        controlsStack.spacing = 10
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(controlsStack)

        openPlayerButton.bezelStyle = .inline
        openPlayerButton.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        openPlayerButton.contentTintColor = NotchPalette.current.rim
        openPlayerButton.image = notchWingSymbol("arrow.up.forward.app", description: "Open Player", size: 11,
                                                 color: NotchGlass.isOn ? NotchPopoverStyle.primaryText : NotchPalette.current.rim)
        openPlayerButton.imagePosition = .imageLeading
        openPlayerButton.target = self
        openPlayerButton.action = #selector(handleOpenPlayer)
        openPlayerButton.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(openPlayerButton)

        let edge = NotchPopoverStyle.textInset
        NSLayoutConstraint.activate([
            artworkView.topAnchor.constraint(equalTo: root.topAnchor, constant: edge),
            artworkView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: edge),
            artworkView.widthAnchor.constraint(equalToConstant: 52),
            artworkView.heightAnchor.constraint(equalToConstant: 52),

            playerBadgeView.topAnchor.constraint(equalTo: artworkView.topAnchor, constant: 2),
            playerBadgeView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -edge),
            playerBadgeView.heightAnchor.constraint(equalToConstant: 16),

            playerBadgeLabel.leadingAnchor.constraint(equalTo: playerBadgeView.leadingAnchor, constant: 5),
            playerBadgeLabel.trailingAnchor.constraint(equalTo: playerBadgeView.trailingAnchor, constant: NotchGlass.isOn ? 0 : -5),
            playerBadgeLabel.centerYAnchor.constraint(equalTo: playerBadgeView.centerYAnchor),

            titleLabel.topAnchor.constraint(equalTo: artworkView.topAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: playerBadgeView.leadingAnchor, constant: -8),

            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            artistLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            artistLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -edge),

            progressSlider.topAnchor.constraint(equalTo: artworkView.bottomAnchor, constant: 14),
            progressSlider.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: edge + 36),
            progressSlider.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -edge - 36),

            elapsedLabel.centerYAnchor.constraint(equalTo: progressSlider.centerYAnchor),
            elapsedLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: edge),
            elapsedLabel.widthAnchor.constraint(equalToConstant: 34),

            durationLabel.centerYAnchor.constraint(equalTo: progressSlider.centerYAnchor),
            durationLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -edge),
            durationLabel.widthAnchor.constraint(equalToConstant: 34),

            controlsStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: NotchGlass.isOn ? 12.5 : 12),
            controlsStack.heightAnchor.constraint(equalToConstant: 28),
        ])
        if NotchGlass.isOn {
            // "Open Spotify" is the pop-up's last row, under a hairline.
            let line = NotchPopoverStyle.makeDivider()
            root.addSubview(line)
            openPlayerButton.heightAnchor.constraint(equalToConstant: 30).isActive = true
            NotchPopoverStyle.plainRow(openPlayerButton)
            NSLayoutConstraint.activate([
                line.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                line.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                line.topAnchor.constraint(equalTo: controlsStack.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing - 1),
                openPlayerButton.topAnchor.constraint(equalTo: line.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing),
                openPlayerButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: NotchPopoverStyle.contentInset),
                openPlayerButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.contentInset),
                openPlayerButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -NotchPopoverStyle.contentInset),
            ])
        } else {
            NSLayoutConstraint.activate([
                controlsStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -11),
                openPlayerButton.centerYAnchor.constraint(equalTo: controlsStack.centerYAnchor),
                openPlayerButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -edge),
                openPlayerButton.heightAnchor.constraint(equalToConstant: 22),
            ])
        }

        view = root
    }

    private func configureTransportButton(_ btn: FirstMouseButton, symbol: String, tooltip: String, action: Selector) {
        btn.bezelStyle = .rounded
        btn.isBordered = false
        btn.image = notchWingSymbol(symbol, description: tooltip, size: 14, color: NSColor(white: 1.0, alpha: 0.92))
        btn.toolTip = tooltip
        btn.target = self
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        // Under the pointer, a round light behind this one, as on Apple's.
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 14
        (btn.restingBackgroundColor, btn.hoverBackgroundColor, btn.pressedBackgroundColor) = (.clear, NSColor(white: 1, alpha: 0.18), NSColor(white: 1, alpha: 0.32))
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 28),
            btn.heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    private func fallbackArtworkImage() -> NSImage? {
        let note = notchWingSymbol("music.note", description: "Now Playing", size: 22, color: NotchPalette.current.rim)
        guard NotchGlass.isOn, let note, note.size.height > 0 else { return note }
        // Half the tile's size, in the middle of it: the image view would stretch it over all.
        let tile = NSImage(size: NSSize(width: 52, height: 52), flipped: false) { rect in
            let size = NSSize(width: note.size.width * 26 / note.size.height, height: 26)
            note.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            return true
        }
        tile.accessibilityDescription = "Now Playing"
        return tile
    }

    override func viewWillAppear() {
        super.viewWillAppear()
#if STUDIO_SELF_TEST
        if Self.checksKeepOffline { return }
#endif
        viewVisible = true
        setupLiveUpdates()
        refreshPlayerState(fetchArtwork: true)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        viewVisible = false
        teardownLiveUpdates()
    }

    private func setupLiveUpdates() {
        if !isObserving {
            let dnc = DistributedNotificationCenter.default()
            spotifyObserver = dnc.addObserver(
                forName: Notification.Name("com.spotify.client.PlaybackStateChanged"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleRefresh(delay: 0.08, fetchArtwork: true)
            }
            musicObserver = dnc.addObserver(
                forName: Notification.Name("com.apple.Music.playerInfo"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleRefresh(delay: 0.08, fetchArtwork: true)
            }
            isObserving = true
        }

        if tickTimer == nil {
            let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.handleTick()
            }
            RunLoop.main.add(timer, forMode: .common)
            tickTimer = timer
        }
    }

    func teardownLiveUpdates() {
        tickTimer?.invalidate()
        tickTimer = nil
        delayedRefreshWork?.cancel()
        delayedRefreshWork = nil
        artworkTask?.cancel()
        artworkTask = nil
        if isObserving {
            let dnc = DistributedNotificationCenter.default()
            if let spotifyObserver {
                dnc.removeObserver(spotifyObserver)
                self.spotifyObserver = nil
            }
            if let musicObserver {
                dnc.removeObserver(musicObserver)
                self.musicObserver = nil
            }
            isObserving = false
        }
    }

    private func scheduleRefresh(delay: TimeInterval, fetchArtwork: Bool) {
        delayedRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.delayedRefreshWork = nil
            self?.refreshPlayerState(fetchArtwork: fetchArtwork)
        }
        delayedRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func handleTick() {
        guard viewVisible, !isScrubbing else { return }
        guard snapshot.player != nil, snapshot.duration > 0 else { return }
        let elapsed = min(
            snapshot.duration,
            max(0, snapshot.position + (snapshot.isPlaying ? Date().timeIntervalSince(snapshot.fetchedAt) : 0))
        )
        progressSlider.doubleValue = elapsed
        elapsedLabel.stringValue = Self.formatTime(elapsed)
        if snapshot.isPlaying && elapsed >= snapshot.duration - 0.1 {
            let now = Date()
            if now.timeIntervalSince(lastEndRefreshTime) >= 3.0 {
                lastEndRefreshTime = now
                refreshPlayerState(fetchArtwork: true)
            }
        }
    }

    @discardableResult
    private func refreshPlayerState(fetchArtwork: Bool, isRetry: Bool = false) -> Bool {
        guard !isFetching else { return false }
        let spotifyRunning = PlayerLink.isRunning(ActivePlayer.spotify.rawValue)
        let musicRunning = PlayerLink.isRunning(ActivePlayer.music.rawValue)
        guard spotifyRunning || musicRunning else {
            applySnapshot(NowPlayingSnapshot(player: nil, title: "", artist: "", isPlaying: false, duration: 0, position: 0, artworkURL: "", fetchedAt: Date()), fetchArtwork: false)
            return false
        }

        isFetching = true
        let pop = hostPopover
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(pop, during: true)
        Self.queryQueue.async(qos: .userInitiated) { [weak self, weak pop] in
            var spotifySnap: NowPlayingSnapshot?
            var spotifyElapsed: TimeInterval = 0
            if spotifyRunning {
                let started = CFAbsoluteTimeGetCurrent()
                spotifySnap = Self.querySpotify()
                spotifyElapsed = CFAbsoluteTimeGetCurrent() - started
            }

            var musicSnap: NowPlayingSnapshot?
            var musicElapsed: TimeInterval = 0
            if musicRunning {
                let started = CFAbsoluteTimeGetCurrent()
                musicSnap = Self.queryMusic()
                musicElapsed = CFAbsoluteTimeGetCurrent() - started
            }

            let spotifyPrompted = spotifyRunning && spotifySnap == nil && spotifyElapsed > 0.35
            let musicPrompted = musicRunning && musicSnap == nil && musicElapsed > 0.35
            let shouldRetry = !isRetry && (spotifyPrompted || musicPrompted)

            let chosen: NowPlayingSnapshot
            if let s = spotifySnap, s.isPlaying {
                chosen = s
            } else if let m = musicSnap, m.isPlaying {
                chosen = m
            } else if let s = spotifySnap, !s.title.isEmpty {
                chosen = s
            } else if let m = musicSnap, !m.title.isEmpty {
                chosen = m
            } else {
                chosen = NowPlayingSnapshot(player: nil, title: "", artist: "", isPlaying: false, duration: 0, position: 0, artworkURL: "", fetchedAt: Date())
            }

            DispatchQueue.main.async { [weak self, weak pop] in
                if let self {
                    self.isFetching = false
                    if self.viewVisible {
                        self.applySnapshot(chosen, fetchArtwork: fetchArtwork)
                    }
                    if shouldRetry, self.viewVisible {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak pop] in
                            guard let self, self.viewVisible else {
                                NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                                NotchApprovalHold.end()
                                return
                            }
                            let startedRetry = self.refreshPlayerState(fetchArtwork: fetchArtwork, isRetry: true)
                            if !startedRetry {
                                NotchApprovalHold.protectPopover(self.hostPopover ?? pop, during: false)
                            }
                            NotchApprovalHold.end()
                        }
                        return
                    }
                }
                NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                NotchApprovalHold.end()
            }
        }
        return true
    }

    private func applySnapshot(_ next: NowPlayingSnapshot, fetchArtwork: Bool) {
        let trackChanged = next.trackKey != lastArtworkKey
        snapshot = next

        if let player = next.player, !next.title.isEmpty {
            titleLabel.stringValue = next.title
            artistLabel.stringValue = next.artist.isEmpty ? player.displayName : next.artist
            NotchPopoverStyle.truncatesName(titleLabel)
            NotchPopoverStyle.truncatesName(artistLabel)
            playerBadgeLabel.stringValue = player.displayName
            playerBadgeView.isHidden = false
            setOpenPlayerTitle("Open \(player.displayName)")

            let hasDuration = next.duration > 0
            progressSlider.isEnabled = hasDuration
            progressSlider.maxValue = max(1, next.duration)
            if !isScrubbing {
                let clamped = hasDuration ? min(next.duration, max(0, next.position)) : 0
                progressSlider.doubleValue = clamped
                elapsedLabel.stringValue = Self.formatTime(clamped)
            }
            durationLabel.stringValue = Self.formatTime(next.duration)
            playPauseButton.image = notchWingSymbol(
                next.isPlaying ? "pause.fill" : "play.fill",
                description: next.isPlaying ? "Pause" : "Play",
                size: 15,
                color: NSColor(white: 1.0, alpha: 0.96)
            )
            if trackChanged {
                lastEndRefreshTime = .distantPast
                lastArtworkKey = next.trackKey
                artworkTask?.cancel()
                artworkTask = nil
                artworkView.image = fallbackArtworkImage()
                if fetchArtwork {
                    loadArtwork(for: next)
                }
            } else if fetchArtwork && artworkTask == nil && artworkView.image == nil {
                loadArtwork(for: next)
            }
        } else {
            lastArtworkKey = ""
            artworkTask?.cancel()
            artworkTask = nil
            artworkView.image = fallbackArtworkImage()
            titleLabel.stringValue = "Nothing Playing"
            artistLabel.stringValue = "Play music in Spotify or Music"
            NotchPopoverStyle.truncatesName(titleLabel)
            NotchPopoverStyle.truncatesName(artistLabel)
            playerBadgeView.isHidden = true
            progressSlider.isEnabled = false
            progressSlider.doubleValue = 0
            elapsedLabel.stringValue = "0:00"
            durationLabel.stringValue = "0:00"
            setOpenPlayerTitle("Open Player")
            playPauseButton.image = notchWingSymbol("play.fill", description: "Play", size: 15, color: NSColor(white: 1.0, alpha: 0.90))
        }
    }

    private func setOpenPlayerTitle(_ title: String) {
        openPlayerButton.title = title
        // A new title needs the row's words again.
        NotchPopoverStyle.plainRow(openPlayerButton)
    }

    private func loadArtwork(for snap: NowPlayingSnapshot) {
        artworkTask?.cancel()
        artworkTask = nil
        guard let player = snap.player else {
            artworkView.image = fallbackArtworkImage()
            return
        }

        let expectedKey = snap.trackKey
        switch player {
        case .spotify:
            guard let url = URL(string: snap.artworkURL),
                  url.scheme?.lowercased() == "https" else {
                artworkView.image = fallbackArtworkImage()
                return
            }
            let request = URLRequest(url: url, timeoutInterval: 5.0)
            let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
                let maxArtworkBytes = 5 * 1024 * 1024
                let validStatus: Bool
                if let http = response as? HTTPURLResponse {
                    validStatus = (200..<300).contains(http.statusCode)
                } else {
                    validStatus = (error == nil)
                }
                let decoded: NSImage?
                if error == nil, validStatus, let data, !data.isEmpty, data.count <= maxArtworkBytes {
                    decoded = NSImage(data: data)
                } else {
                    decoded = nil
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.viewVisible, self.lastArtworkKey == expectedKey else { return }
                    self.artworkTask = nil
                    self.artworkView.image = decoded ?? self.fallbackArtworkImage()
                }
            }
            artworkTask = task
            task.resume()

        case .music:
            let musicRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: ActivePlayer.music.rawValue).isEmpty
            guard musicRunning else {
                artworkView.image = fallbackArtworkImage()
                return
            }
            let pop = hostPopover
            NotchApprovalHold.begin()
            NotchApprovalHold.protectPopover(pop, during: true)
            Self.queryQueue.async(qos: .userInitiated) { [weak self, weak pop] in
                let image = Self.fetchAppleMusicArtwork()
                DispatchQueue.main.async { [weak self, weak pop] in
                    NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                    NotchApprovalHold.end()
                    guard let self, self.viewVisible, self.lastArtworkKey == expectedKey else { return }
                    self.artworkView.image = image ?? self.fallbackArtworkImage()
                }
            }
        }
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        guard let player = snapshot.player, snapshot.duration > 0 else { return }
        let target = min(snapshot.duration, max(0, sender.doubleValue))
        elapsedLabel.stringValue = Self.formatTime(target)

        let eventType = NSApp.currentEvent?.type
        if eventType == .leftMouseDown || eventType == .leftMouseDragged {
            isScrubbing = true
            return
        }

        isScrubbing = false
        let updated = NowPlayingSnapshot(
            player: player,
            title: snapshot.title,
            artist: snapshot.artist,
            isPlaying: snapshot.isPlaying,
            duration: snapshot.duration,
            position: target,
            artworkURL: snapshot.artworkURL,
            fetchedAt: Date()
        )
        snapshot = updated
        performScrub(player: player, target: target, isRetry: false)
    }

    @discardableResult
    private func performScrub(player: ActivePlayer, target: TimeInterval, isRetry: Bool) -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty else {
            scheduleRefresh(delay: 0.25, fetchArtwork: false)
            return false
        }
        let pop = hostPopover
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(pop, during: true)
        Self.queryQueue.async(qos: .userInitiated) { [weak self, weak pop] in
            let started = CFAbsoluteTimeGetCurrent()
            if let app = PlayerLink.object(for: player.rawValue) as? SBApplication {
                switch player {
                case .spotify:
                    (app as SpotifyApplication).setPlayerPosition?(target)
                case .music:
                    (app as MusicApplication).setPlayerPosition?(target)
                }
            }
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            let shouldRetry = !isRetry && elapsed > 0.35
            DispatchQueue.main.async { [weak self, weak pop] in
                if shouldRetry, let self, self.viewVisible {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak pop] in
                        guard let self, self.viewVisible else {
                            NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                            NotchApprovalHold.end()
                            return
                        }
                        let startedRetry = self.performScrub(player: player, target: target, isRetry: true)
                        if !startedRetry {
                            NotchApprovalHold.protectPopover(self.hostPopover ?? pop, during: false)
                        }
                        NotchApprovalHold.end()
                    }
                    return
                }
                NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                NotchApprovalHold.end()
                self?.scheduleRefresh(delay: 0.25, fetchArtwork: false)
            }
        }
        return true
    }

    @objc private func handlePrev() {
        sendCommand(.previous, auxKey: NX_KEYTYPE_PREVIOUS)
    }

    @objc private func handlePlayPause() {
        sendCommand(.playPause, auxKey: NX_KEYTYPE_PLAY)
    }

    @objc private func handleNext() {
        sendCommand(.next, auxKey: NX_KEYTYPE_NEXT)
    }

    private func sendCommand(_ command: TransportCommand, auxKey: Int32) {
        if let player = snapshot.player {
            performCommand(command, player: player, auxKey: auxKey, isRetry: false)
        } else {
            HIDPostAuxKey(auxKey)
            scheduleRefresh(delay: 0.25, fetchArtwork: true)
        }
    }

    @discardableResult
    private func performCommand(_ command: TransportCommand, player: ActivePlayer, auxKey: Int32, isRetry: Bool) -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty else {
            HIDPostAuxKey(auxKey)
            scheduleRefresh(delay: 0.25, fetchArtwork: true)
            return false
        }
        let pop = hostPopover
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(pop, during: true)
        Self.queryQueue.async(qos: .userInitiated) { [weak self, weak pop] in
            let started = CFAbsoluteTimeGetCurrent()
            if let app = PlayerLink.object(for: player.rawValue) as? SBApplication {
                switch player {
                case .spotify:
                    let sp = app as SpotifyApplication
                    switch command {
                    case .previous: sp.previousTrack?()
                    case .playPause: sp.playpause?()
                    case .next: sp.nextTrack?()
                    }
                case .music:
                    let mp = app as MusicApplication
                    switch command {
                    case .previous: mp.previousTrack?()
                    case .playPause: mp.playpause?()
                    case .next: mp.nextTrack?()
                    }
                }
            }
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            let shouldRetry = !isRetry && elapsed > 0.35
            DispatchQueue.main.async { [weak self, weak pop] in
                if shouldRetry, let self, self.viewVisible {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak pop] in
                        guard let self, self.viewVisible else {
                            NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                            NotchApprovalHold.end()
                            return
                        }
                        let startedRetry = self.performCommand(command, player: player, auxKey: auxKey, isRetry: true)
                        if !startedRetry {
                            NotchApprovalHold.protectPopover(self.hostPopover ?? pop, during: false)
                        }
                        NotchApprovalHold.end()
                    }
                    return
                }
                NotchApprovalHold.protectPopover(self?.hostPopover ?? pop, during: false)
                NotchApprovalHold.end()
                self?.scheduleRefresh(delay: 0.16, fetchArtwork: true)
            }
        }
        return true
    }

    @objc private func handleOpenPlayer() {
        let bundleID: String
        if let active = snapshot.player {
            bundleID = active.rawValue
        } else if !NSRunningApplication.runningApplications(withBundleIdentifier: ActivePlayer.spotify.rawValue).isEmpty {
            bundleID = ActivePlayer.spotify.rawValue
        } else {
            bundleID = ActivePlayer.music.rawValue
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    private static func normalizedArtworkURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed) else {
            return trimmed
        }
        if components.scheme?.lowercased() == "http" {
            components.scheme = "https"
            return components.string ?? trimmed
        }
        return trimmed
    }

    /// What a player says about its song: the names even when it has stopped, the rest only when it hasn't.
    struct PlayerSong {
        let name: String
        let artist: String
        let isPlaying: Bool
        let track: NotchTrack?
    }

    /// One visit to Spotify or Music. Call on PlayerLink.queue: it talks to the player.
    static func song(in bundleIdentifier: String) -> PlayerSong? {
        guard let player = ActivePlayer(rawValue: bundleIdentifier), let read = read(player) else { return nil }
        let track = read.snapshot.map {
            NotchTrack(title: $0.title, artist: $0.artist, isPlaying: $0.isPlaying, duration: $0.duration,
                       position: $0.position, fetchedAt: $0.fetchedAt, player: bundleIdentifier, artworkURL: $0.artworkURL)
        }
        return PlayerSong(name: read.name, artist: read.artist, isPlaying: read.isPlaying, track: track)
    }

    /// Fetches the cover for a song. `completion` runs on the main thread.
    static func loadArtwork(for track: NotchTrack, completion: @escaping (NSImage?) -> Void) {
        if track.player == ActivePlayer.music.rawValue {
            queryQueue.async {
                let image = fetchAppleMusicArtwork()
                DispatchQueue.main.async { completion(image) }
            }
            return
        }
        guard let url = URL(string: track.artworkURL), url.scheme?.lowercased() == "https" else { return completion(nil) }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 5)) { data, response, _ in
            let isOK = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            let image = isOK ? data.flatMap { $0.count <= 5 * 1024 * 1024 ? NSImage(data: $0) : nil } : nil
            DispatchQueue.main.async { completion(image) }
        }.resume()
    }

    private static func querySpotify() -> NowPlayingSnapshot? { read(.spotify)?.snapshot }

    private static func queryMusic() -> NowPlayingSnapshot? { read(.music)?.snapshot }

    private static func read(_ player: ActivePlayer) -> (name: String, artist: String, isPlaying: Bool, snapshot: NowPlayingSnapshot?)? {
        guard let app = PlayerLink.object(for: player.rawValue) else { return nil }
        let state: OSType
        var name = "", artist = "", artworkURL = ""
        var duration: TimeInterval = 0
        var position: () -> TimeInterval
        switch player {
        case .spotify:
            guard let spotify = app as? SpotifyApplication else { return nil }
            state = spotify.playerState ?? 0
            guard let track = spotify.currentTrack else { return nil }
            (name, artist) = (track.name ?? "", track.artist ?? "")
            if state != playerStateStopped {
                let raw = track.duration ?? 0
                duration = raw > 10_000 ? Double(raw) / 1000.0 : Double(raw)
                artworkURL = normalizedArtworkURL(track.artworkUrl ?? "")
            }
            position = { spotify.playerPosition ?? 0 }
        case .music:
            guard let music = app as? MusicApplication else { return nil }
            state = music.playerState ?? 0
            guard let track = music.currentTrack else { return nil }
            (name, artist) = (track.name ?? "", track.artist ?? "")
            if state != playerStateStopped { duration = track.duration ?? 0 }
            position = { music.playerPosition ?? 0 }
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPlaying = state == playerStatePlaying
        let snapshot = state == playerStateStopped || name.isEmpty ? nil : NowPlayingSnapshot(
            player: player, title: name, artist: artist, isPlaying: isPlaying, duration: duration,
            position: position(), artworkURL: artworkURL, fetchedAt: Date())
        return (name, artist, isPlaying, snapshot)
    }

    private static func fetchAppleMusicArtwork() -> NSImage? {
        guard let mp = PlayerLink.object(for: ActivePlayer.music.rawValue) as? MusicApplication else {
            return nil
        }
        guard let artworks = mp.currentTrack?.artworks?(),
              let first = artworks.firstObject as? MusicArtwork else {
            return nil
        }
        if let raw = first.rawData as? Data, !raw.isEmpty, let image = NSImage(data: raw) {
            return image
        }
        if let image = first.data {
            return image
        }
        return nil
    }
}

// MARK: - 7. Mini Media Controls (Now Playing / Prev / Play-Pause / Next)

final class NotchMiniMediaBarItem: NSCustomTouchBarItem, NSPopoverDelegate {
    // Retained so each CustomButtonCell.parentItem weak reference remains alive.
    private var buttonItems: [CustomButtonTouchBarItem] = []
    private var popover: NSPopover?

    override init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier)

        let infoItem = CustomButtonTouchBarItem(
            identifier: NSTouchBarItem.Identifier("\(identifier.rawValue).info"),
            title: ""
        )
        infoItem.image = notchWingSymbol("music.note", description: "Now Playing", size: 13)
        infoItem.view.toolTip = "Now Playing (Artwork, Scrub & Controls)"
        infoItem.view.setAccessibilityLabel("Now Playing")
        infoItem.setWidth(value: NotchPopoverStyle.minIconControlWidth)
        infoItem.notchIdentity = NotchIdentity("", "music.note", .pink)
        infoItem.actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.toggleNowPlayingPopover()
        })

        let specs: [(suffix: String, symbol: String, label: String, key: Int32)] = [
            ("prev", "backward.fill", "Previous Track", NX_KEYTYPE_PREVIOUS),
            ("play", "playpause.fill", "Play or Pause", NX_KEYTYPE_PLAY),
            ("next", "forward.fill", "Next Track", NX_KEYTYPE_NEXT),
        ]

        let transportItems = specs.map { spec -> CustomButtonTouchBarItem in
            let item = CustomButtonTouchBarItem(
                identifier: NSTouchBarItem.Identifier("\(identifier.rawValue).\(spec.suffix)"),
                title: ""
            )
            item.image = notchWingSymbol(spec.symbol, description: spec.label, size: 13)
            item.view.toolTip = spec.label
            item.view.setAccessibilityLabel(spec.label)
            item.setWidth(value: NotchPopoverStyle.minIconControlWidth)
            item.notchIdentity = NotchIdentity("", spec.symbol, .pink)
            item.keepsNotchOpen = true
            item.actions.append(ItemAction(trigger: .singleTap) {
                HIDPostAuxKey(spec.key)
            })
            return item
        }

        let items = [infoItem] + transportItems
        buttonItems = items

        let stack = NSStackView(views: items.map { $0.view })
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fillEqually
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        view = stack
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        (popover?.contentViewController as? NotchNowPlayingPopoverViewController)?.teardownLiveUpdates()
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
    }

    private func toggleNowPlayingPopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }
        let vc = NotchNowPlayingPopoverViewController()
        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        // Explicit media aspect-ratio width exception (album artwork + scrub/transport card).
        pop.contentSize = NSSize(width: 304, height: 144)
        pop.contentViewController = vc
        vc.hostPopover = pop
        popover = pop
        let anchorView = buttonItems.first?.view ?? view
        pop.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            guard closed === popover else { return }
        }
        if let vc = popover?.contentViewController as? NotchNowPlayingPopoverViewController {
            vc.teardownLiveUpdates()
        }
        popover = nil
    }
}

#if STUDIO_SELF_TEST
extension NotchClipboardBarItem {
    static func auditPopover() -> NSViewController {
        NotchPopoverChecks.runOnce()
        return NotchClipboardPopoverViewController(
            entries: [.init(kind: .text("Review lecture notes")), .init(kind: .link("https://example.com"))],
            plainTextMode: false, isPaused: false, persistPinned: false, ignoredBundleIDsProvider: { [] },
            onSelect: { _, _ in }, onCopyString: { _ in }, onTogglePin: { _ in }, onTogglePlainText: { _ in },
            onTogglePause: { _ in }, onTogglePersistPinned: { _ in }, onToggleIgnoredBundleID: { _ in },
            onClearUnpinned: {}, onClearAll: {}, onRequestClose: {})
    }
}
#endif
