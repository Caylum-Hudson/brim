//
//  NotchUtilityWingItems.swift
//  MTMR
//

import AVFoundation
import Cocoa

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
        popover?.delegate = nil
        popover?.close()
        stopAndReleaseSession()
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        let vc = NotchMirrorPopoverViewController()
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentSize = NSSize(width: 264, height: 198)
        pop.contentViewController = vc

        popover = pop
        mirrorVC = vc
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        authorizeAndStartCamera(in: vc)
    }

    func popoverDidClose(_ notification: Notification) {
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
            AVCaptureDevice.requestAccess(for: .video) { [weak self, weak vc] granted in
                DispatchQueue.main.async {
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

private final class NotchMirrorPopoverViewController: NSViewController {
    private let containerView = NSView()
    private let previewHostView = NSView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let settingsButton = FirstMouseButton(title: "Open Settings", target: nil, action: nil)

    override func loadView() {
        containerView.frame = NSRect(x: 0, y: 0, width: 264, height: 198)
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = NSColor(white: 0.08, alpha: 1.0).cgColor

        previewHostView.frame = containerView.bounds.insetBy(dx: 8, dy: 8)
        previewHostView.autoresizingMask = [.width, .height]
        previewHostView.wantsLayer = true
        previewHostView.layer?.cornerRadius = 10
        previewHostView.layer?.masksToBounds = true
        previewHostView.layer?.backgroundColor = NSColor(white: 0.04, alpha: 1.0).cgColor
        containerView.addSubview(previewHostView)

        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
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

        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor, constant: -10),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: containerView.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -20),

            settingsButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            settingsButton.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
        ])

        view = containerView
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        if let preview = previewHostView.layer?.sublayers?.first as? AVCaptureVideoPreviewLayer {
            preview.frame = previewHostView.bounds
        }
    }

    func showMessage(_ message: String, showSettingsButton: Bool) {
        statusLabel.stringValue = message
        statusLabel.isHidden = false
        settingsButton.isHidden = !showSettingsButton
    }

    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        statusLabel.isHidden = true
        settingsButton.isHidden = true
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
        view.setAccessibilityLabel("Active Brim profile")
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
    private var isPinned = false
    private var pinObserver: NSObjectProtocol?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        setWidth(value: 32)
        view.setAccessibilityLabel("Pin notch open")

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
            view.toolTip = "Pin notch open"
        }
    }
}

// MARK: - 4. Quick Scratchpad (Zero Timers, UserDefaults Persisted)

final class NotchScratchpadBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    static let defaultsKey = "nz.caylum.touchbarstudio.scratchpad"

    private var popover: NSPopover?
    private weak var noteVC: NotchScratchpadPopoverViewController?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = notchWingAttributedTitle("Note")
        image = notchWingSymbol("note.text", description: "Quick Note", size: 14)
        view.toolTip = "Quick Scratchpad (auto-saved)"
        view.setAccessibilityLabel("Quick Scratchpad")
        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        noteVC?.persistNow()
        popover?.delegate = nil
        popover?.close()
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        let vc = NotchScratchpadPopoverViewController(defaultsKey: Self.defaultsKey)
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentSize = NSSize(width: 308, height: 228)
        pop.contentViewController = vc

        popover = pop
        noteVC = vc
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        vc.focusEditor()
    }

    func popoverDidClose(_ notification: Notification) {
        noteVC?.persistNow()
        noteVC = nil
        popover = nil
    }
}

final class NotchScratchpadPopoverViewController: NSViewController, NSTextViewDelegate {
    private let defaultsKey: String
    private let textView = NSTextView()
    private let copyButton = FirstMouseButton(title: "Copy", target: nil, action: nil)
    private let clearButton = FirstMouseButton(title: "Clear", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var statusResetWorkItem: DispatchWorkItem?
    private static let exportQueue = DispatchQueue(label: "nz.caylum.brim.scratchpadExport", qos: .userInitiated)

    init(defaultsKey: String) {
        self.defaultsKey = defaultsKey
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        statusResetWorkItem?.cancel()
        statusResetWorkItem = nil
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 308, height: 228))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let titleLabel = NSTextField(labelWithString: "Quick Note")
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = NSColor(white: 1.0, alpha: 0.90)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        copyButton.bezelStyle = .inline
        copyButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy note")
        copyButton.imagePosition = .imageLeading
        copyButton.contentTintColor = notchWingAccent
        copyButton.target = self
        copyButton.action = #selector(copyNote)
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        clearButton.bezelStyle = .inline
        clearButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        clearButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Clear note")
        clearButton.imagePosition = .imageLeading
        clearButton.contentTintColor = NSColor(white: 1.0, alpha: 0.72)
        clearButton.target = self
        clearButton.action = #selector(clearNote)
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)
        header.addSubview(copyButton)
        header.addSubview(clearButton)

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.10).cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        textView.delegate = self
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        textView.textColor = NSColor(white: 1.0, alpha: 0.94)
        textView.insertionPointColor = notchWingAccent
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = UserDefaults.standard.string(forKey: defaultsKey) ?? ""

        scrollView.documentView = textView

        let footerDivider = NSView()
        footerDivider.wantsLayer = true
        footerDivider.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        footerDivider.translatesAutoresizingMaskIntoConstraints = false

        let sendNotesBtn = makeExportButton(title: "Notes", symbol: "note.text.badge.plus", action: #selector(sendToAppleNotes))
        let sendRemBtn = makeExportButton(title: "Remind", symbol: "checklist", action: #selector(sendToReminders))
        let sendMdBtn = makeExportButton(title: "Daily .md", symbol: "doc.badge.plus", action: #selector(appendToMarkdown))

        statusLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        statusLabel.textColor = notchWingAccent
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let footer = NSStackView(views: [sendNotesBtn, sendRemBtn, sendMdBtn, statusLabel])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 6
        footer.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(header)
        root.addSubview(divider)
        root.addSubview(scrollView)
        root.addSubview(footerDivider)
        root.addSubview(footer)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            header.heightAnchor.constraint(equalToConstant: 24),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            clearButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            clearButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            copyButton.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -8),
            copyButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            divider.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            divider.heightAnchor.constraint(equalToConstant: 1),

            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 2),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 2),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -2),
            scrollView.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -2),

            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            footerDivider.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -4),
            footerDivider.heightAnchor.constraint(equalToConstant: 1),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -7),
            footer.heightAnchor.constraint(equalToConstant: 24),
        ])

        view = root
    }

    private func makeExportButton(title: String, symbol: String, action: Selector) -> NSButton {
        let btn = FirstMouseButton(title: title, target: self, action: action)
        btn.bezelStyle = .inline
        btn.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        btn.imagePosition = .imageLeading
        btn.contentTintColor = NSColor(white: 1.0, alpha: 0.85)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    func focusEditor() {
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKey()
        view.window?.makeFirstResponder(textView)
    }

    func textDidChange(_ notification: Notification) {
        persistNow()
    }

    func persistNow() {
        UserDefaults.standard.set(textView.string, forKey: defaultsKey)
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

    @objc private func clearNote() {
        textView.string = ""
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        flashStatus("Cleared")
    }

    @objc private func sendToAppleNotes() {
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { NSSound.beep(); return }
        flashStatus("Sending…")
        Self.exportQueue.async { [weak self] in
            let ok = Self.runOsascript(
                "set noteBody to system attribute \"BRIM_NOTE_BODY\"\ntell application \"Notes\"\nmake new note at folder \"Notes\" with properties {body:noteBody}\nend tell",
                env: ["BRIM_NOTE_BODY": body]
            )
            DispatchQueue.main.async {
                self?.flashStatus(ok ? "In Notes ✓" : "Notes failed")
            }
        }
    }

    @objc private func sendToReminders() {
        let raw = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { NSSound.beep(); return }
        let lines = raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let title = lines.first ?? raw
        let notes = lines.dropFirst().joined(separator: "\n")
        flashStatus("Saving…")
        Self.exportQueue.async { [weak self] in
            let ok = Self.runOsascript(
                "set rTitle to system attribute \"BRIM_REM_TITLE\"\nset rBody to system attribute \"BRIM_REM_BODY\"\ntell application \"Reminders\"\nmake new reminder with properties {name:rTitle, body:rBody}\nend tell",
                env: ["BRIM_REM_TITLE": title, "BRIM_REM_BODY": notes]
            )
            DispatchQueue.main.async {
                self?.flashStatus(ok ? "Reminder ✓" : "Denied")
            }
        }
    }

    @objc private func appendToMarkdown() {
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { NSSound.beep(); return }
        let ok = Self.appendDailyMarkdown(body)
        flashStatus(ok ? "Saved .md ✓" : "Save error")
    }

    static func appendDailyMarkdown(_ text: String, baseDirectory: URL? = nil) -> Bool {
        let docs = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("Brim Notes", isDirectory: true)
        guard let dir = docs else { return false }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dayFmt = DateFormatter()
            dayFmt.dateFormat = "yyyy-MM-dd"
            let timeFmt = DateFormatter()
            timeFmt.dateFormat = "HH:mm"
            let now = Date()
            let fileURL = dir.appendingPathComponent("\(dayFmt.string(from: now)).md")
            let entry = "\n- **\(timeFmt.string(from: now))** — \(text.replacingOccurrences(of: "\n", with: "\n  "))\n"
            if FileManager.default.fileExists(atPath: fileURL.path),
               let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                if let data = entry.data(using: .utf8) { handle.write(data) }
            } else {
                let header = "# \(dayFmt.string(from: now))\n" + entry
                try header.write(to: fileURL, atomically: true, encoding: .utf8)
            }
            return true
        } catch {
            return false
        }
    }

    private static func runOsascript(_ script: String, env: [String: String]) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        var mergedEnv = ProcessInfo.processInfo.environment
        for (k, v) in env { mergedEnv[k] = v }
        proc.environment = mergedEnv
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}

// MARK: - 5. Rich Clipboard Manager (Images, Colors, Links, Pinned Snippets, Plain-Text Mode, Zero Polling)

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
            return single.count > 38 ? String(single.prefix(37)) + "…" : single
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
}

final class NotchClipboardBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    static let maxClips = 20
    private static let maxImageBytes = 6 * 1024 * 1024
    private static let pinnedDefaultsKey = "nz.caylum.brim.clipboard.pinnedSnippets"
    private static let plainTextDefaultsKey = "nz.caylum.brim.clipboard.plainTextMode"

    private static let concealedTypes: Set<NSPasteboard.PasteboardType> = [
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
        NSPasteboard.PasteboardType("com.agilebits.onepassword"),
    ]

    private(set) var entries: [NotchClipEntry] = []
    /// Backward-compatible plain string view of captured text/link/color clips.
    var clips: [String] { entries.compactMap { $0.kind.plainTextValue } }
    var pasteAsPlainText: Bool {
        get { UserDefaults.standard.bool(forKey: Self.plainTextDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.plainTextDefaultsKey) }
    }

    private var lastChangeCount: Int = -1
    private var openObserver: NSObjectProtocol?
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = notchWingAttributedTitle("Clips")
        image = notchWingSymbol("clipboard", description: "Recent Clips", size: 14)
        view.toolTip = "Rich Clipboard (images, colors, links, pinned snippets — skips password managers)"
        view.setAccessibilityLabel("Recent Clipboard Strip")

        loadPinnedSnippets()

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.captureCurrentClipboard()
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        popover?.delegate = nil
        popover?.close()
        if let openObserver {
            NotificationCenter.default.removeObserver(openObserver)
            self.openObserver = nil
        }
    }

    private func loadPinnedSnippets() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.pinnedDefaultsKey) ?? []
        for text in saved {
            let kind = Self.classifyText(text)
            entries.append(NotchClipEntry(id: UUID(), kind: kind, capturedAt: Date(), isPinned: true))
        }
    }

    private func persistPinnedSnippets() {
        let pinnedTexts = entries.filter(\.isPinned).compactMap { $0.kind.plainTextValue }
        UserDefaults.standard.set(pinnedTexts, forKey: Self.pinnedDefaultsKey)
    }

    static func classifyText(_ raw: String) -> NotchClipKind {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rgb = parseHexColor(trimmed) {
            return .color(hex: trimmed, r: rgb.r, g: rgb.g, b: rgb.b)
        }
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           url.host?.isEmpty == false {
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

    func captureCurrentClipboard() {
        captureClipboard(from: .general)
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
        let existingPin = entries.first { $0.kind.dedupKey == kind.dedupKey }?.isPinned ?? false
        entries.removeAll { $0.kind.dedupKey == kind.dedupKey }
        let entry = NotchClipEntry(id: UUID(), kind: kind, capturedAt: Date(), isPinned: existingPin)
        let insertIndex = entries.firstIndex { !$0.isPinned } ?? entries.endIndex
        entries.insert(entry, at: existingPin ? 0 : insertIndex)
        trimOverflow()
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

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        captureCurrentClipboard()
        guard view.window != nil else { return }

        let vc = NotchClipboardPopoverViewController(
            entries: entries,
            plainTextMode: pasteAsPlainText,
            onSelect: { [weak self] entry in
                self?.copyAndClose(entry)
            },
            onTogglePin: { [weak self] id in
                guard let self else { return }
                self.togglePin(id: id)
                self.refreshPopoverIfOpen()
            },
            onTogglePlainText: { [weak self] enabled in
                self?.pasteAsPlainText = enabled
            },
            onClearUnpinned: { [weak self] in
                self?.entries.removeAll { !$0.isPinned }
                self?.popover?.performClose(nil)
            }
        )

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        popover = pop
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    private func refreshPopoverIfOpen() {
        guard let vc = popover?.contentViewController as? NotchClipboardPopoverViewController else { return }
        vc.updateEntries(entries)
    }

    private func copyAndClose(_ entry: NotchClipEntry) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch entry.kind {
        case .text(let s):
            pb.setString(s, forType: .string)
        case .link(let s):
            pb.setString(s, forType: .string)
            if !pasteAsPlainText {
                pb.setString(s, forType: .URL)
            }
        case .color(let hex, _, _, _):
            pb.setString(hex, forType: .string)
        case .image(let pngData, _, _):
            pb.setData(pngData, forType: .png)
            if let img = NSImage(data: pngData), let tiff = img.tiffRepresentation {
                pb.setData(tiff, forType: .tiff)
            }
        }
        lastChangeCount = pb.changeCount
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
    }
}

private final class NotchClipboardPopoverViewController: NSViewController, NSSearchFieldDelegate {
    private var entries: [NotchClipEntry]
    private var plainTextMode: Bool
    private let onSelect: (NotchClipEntry) -> Void
    private let onTogglePin: (UUID) -> Void
    private let onTogglePlainText: (Bool) -> Void
    private let onClearUnpinned: () -> Void

    private let searchField = FirstMouseSearchField()
    private let listStack = NSStackView()
    private let plainBtn = FirstMouseButton(checkboxWithTitle: "Plain text", target: nil, action: nil)

    init(
        entries: [NotchClipEntry],
        plainTextMode: Bool,
        onSelect: @escaping (NotchClipEntry) -> Void,
        onTogglePin: @escaping (UUID) -> Void,
        onTogglePlainText: @escaping (Bool) -> Void,
        onClearUnpinned: @escaping () -> Void
    ) {
        self.entries = entries
        self.plainTextMode = plainTextMode
        self.onSelect = onSelect
        self.onTogglePin = onTogglePin
        self.onTogglePlainText = onTogglePlainText
        self.onClearUnpinned = onClearUnpinned
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = 326
        let height: CGFloat = entries.isEmpty ? 124 : min(340, max(168, CGFloat(entries.count) * 34 + 94))
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let header = NSTextField(labelWithString: "Clipboard")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        let badge = NSTextField(labelWithString: "Passwords skipped")
        badge.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        badge.textColor = notchWingAccent
        badge.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(badge)

        plainBtn.state = plainTextMode ? .on : .off
        plainBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        plainBtn.target = self
        plainBtn.action = #selector(handlePlainToggle)
        plainBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(plainBtn)

        let clearButton = FirstMouseButton(title: "Clear", target: self, action: #selector(handleClear))
        clearButton.bezelStyle = .inline
        clearButton.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        clearButton.contentTintColor = NSColor(white: 1.0, alpha: 0.65)
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(clearButton)

        searchField.placeholderString = "Filter clips…"
        searchField.font = NSFont.systemFont(ofSize: 11.5)
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(searchField)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.translatesAutoresizingMaskIntoConstraints = false

        let docView = NSView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(listStack)
        scroll.documentView = docView
        root.addSubview(scroll)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            badge.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            badge.leadingAnchor.constraint(equalTo: header.trailingAnchor, constant: 8),

            clearButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            clearButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            plainBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            plainBtn.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -8),

            searchField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            searchField.heightAnchor.constraint(equalToConstant: 24),

            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),

            listStack.topAnchor.constraint(equalTo: docView.topAnchor),
            listStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            docView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])

        view = root
        rebuildRows()
    }

    func updateEntries(_ newEntries: [NotchClipEntry]) {
        entries = newEntries
        rebuildRows()
    }

    func controlTextDidChange(_ obj: Notification) {
        rebuildRows()
    }

    private func rebuildRows() {
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = query.isEmpty ? entries : entries.filter {
            $0.kind.previewLabel.lowercased().contains(query)
        }

        if filtered.isEmpty {
            let empty = NSTextField(labelWithString: entries.isEmpty ? "Copy text, links, hex colors, or screenshots." : "No matching clips.")
            empty.font = NSFont.systemFont(ofSize: 11.5)
            empty.textColor = NSColor(white: 1.0, alpha: 0.5)
            listStack.addArrangedSubview(empty)
            return
        }

        for entry in filtered {
            let row = NSView()
            row.translatesAutoresizingMaskIntoConstraints = false
            row.heightAnchor.constraint(equalToConstant: 30).isActive = true

            let btn = FirstMouseButton(title: entry.kind.previewLabel, target: self, action: #selector(handleSelect(_:)))
            btn.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            btn.bezelStyle = .rounded
            btn.alignment = .left
            btn.lineBreakMode = .byTruncatingTail
            btn.font = NSFont.systemFont(ofSize: 11.5, weight: entry.isPinned ? .semibold : .regular)
            btn.imagePosition = .imageLeading
            btn.translatesAutoresizingMaskIntoConstraints = false

            switch entry.kind {
            case .color(_, let r, let g, let b):
                let swatch = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
                    NSColor(red: r, green: g, blue: b, alpha: 1.0).setFill()
                    NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).fill()
                    NSColor(white: 1.0, alpha: 0.35).setStroke()
                    NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).stroke()
                    return true
                }
                btn.image = swatch
            case .image(let pngData, _, _):
                if let img = NSImage(data: pngData) {
                    btn.image = img.resize(maxSize: NSSize(width: 22, height: 18))
                }
            case .link:
                btn.image = notchWingSymbol("link", description: "Link", size: 12, color: notchWingAccent)
            case .text:
                btn.image = notchWingSymbol("doc.text", description: "Text", size: 12)
            }

            let pinBtn = FirstMouseButton(title: "", target: self, action: #selector(handlePin(_:)))
            pinBtn.identifier = NSUserInterfaceItemIdentifier(entry.id.uuidString)
            pinBtn.bezelStyle = .inline
            pinBtn.isBordered = false
            pinBtn.image = notchWingSymbol(
                entry.isPinned ? "pin.fill" : "pin",
                description: entry.isPinned ? "Unpin" : "Pin snippet",
                size: 11,
                color: entry.isPinned ? notchWingAccent : NSColor(white: 1.0, alpha: 0.45)
            )
            pinBtn.toolTip = entry.isPinned ? "Unpin snippet" : "Pin snippet to top"
            pinBtn.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(btn)
            row.addSubview(pinBtn)
            NSLayoutConstraint.activate([
                btn.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                btn.trailingAnchor.constraint(equalTo: pinBtn.leadingAnchor, constant: -4),
                btn.topAnchor.constraint(equalTo: row.topAnchor),
                btn.bottomAnchor.constraint(equalTo: row.bottomAnchor),

                pinBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                pinBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                pinBtn.widthAnchor.constraint(equalToConstant: 22),
                pinBtn.heightAnchor.constraint(equalToConstant: 22),
            ])

            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
        }
    }

    @objc private func handleSelect(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let id = UUID(uuidString: raw),
              let entry = entries.first(where: { $0.id == id }) else { return }
        onSelect(entry)
    }

    @objc private func handlePin(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let id = UUID(uuidString: raw) else { return }
        onTogglePin(id)
    }

    @objc private func handlePlainToggle() {
        plainTextMode = (plainBtn.state == .on)
        onTogglePlainText(plainTextMode)
    }

    @objc private func handleClear() {
        onClearUnpinned()
    }
}

// MARK: - 6. Mini Media Controls (Prev / Play-Pause / Next)

final class NotchMiniMediaBarItem: NSCustomTouchBarItem {
    // Retained so each CustomButtonCell.parentItem weak reference remains alive.
    private var buttonItems: [CustomButtonTouchBarItem] = []

    override init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier)

        let specs: [(suffix: String, symbol: String, label: String, key: Int32)] = [
            ("prev", "backward.fill", "Previous Track", NX_KEYTYPE_PREVIOUS),
            ("play", "playpause.fill", "Play or Pause", NX_KEYTYPE_PLAY),
            ("next", "forward.fill", "Next Track", NX_KEYTYPE_NEXT),
        ]

        let items = specs.map { spec -> CustomButtonTouchBarItem in
            let item = CustomButtonTouchBarItem(
                identifier: NSTouchBarItem.Identifier("\(identifier.rawValue).\(spec.suffix)"),
                title: ""
            )
            item.image = notchWingSymbol(spec.symbol, description: spec.label, size: 13)
            item.view.toolTip = spec.label
            item.view.setAccessibilityLabel(spec.label)
            item.setWidth(value: 28)
            item.actions.append(ItemAction(trigger: .singleTap) {
                HIDPostAuxKey(spec.key)
            })
            return item
        }

        buttonItems = items

        let stack = NSStackView(views: items.map { $0.view })
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fillEqually
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
        view = stack
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
