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
    private let settingsButton = NSButton(title: "Open Settings", target: nil, action: nil)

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
        view.setAccessibilityLabel("Active Touch Bar profile")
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
        pop.contentSize = NSSize(width: 280, height: 196)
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

private final class NotchScratchpadPopoverViewController: NSViewController, NSTextViewDelegate {
    private let defaultsKey: String
    private let textView = NSTextView()
    private let copyButton = NSButton(title: "Copy", target: nil, action: nil)
    private let clearButton = NSButton(title: "Clear", target: nil, action: nil)
    private var copyResetWorkItem: DispatchWorkItem?

    init(defaultsKey: String) {
        self.defaultsKey = defaultsKey
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        copyResetWorkItem?.cancel()
        copyResetWorkItem = nil
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 196))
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

        root.addSubview(header)
        root.addSubview(divider)
        root.addSubview(scrollView)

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
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
        ])

        view = root
    }

    func focusEditor() {
        view.window?.makeKey()
        view.window?.makeFirstResponder(textView)
    }

    func textDidChange(_ notification: Notification) {
        persistNow()
    }

    func persistNow() {
        UserDefaults.standard.set(textView.string, forKey: defaultsKey)
    }

    @objc private func copyNote() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(textView.string, forType: .string)

        copyResetWorkItem?.cancel()
        copyButton.title = "Copied"
        let reset = DispatchWorkItem { [weak self] in
            self?.copyButton.title = "Copy"
            self?.copyResetWorkItem = nil
        }
        copyResetWorkItem = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: reset)
    }

    @objc private func clearNote() {
        textView.string = ""
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}

// MARK: - 5. Recent Clipboard Strip (Zero Polling Timers)

final class NotchClipboardBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    private static let maxClips = 5
    private static let concealedTypes: Set<NSPasteboard.PasteboardType> = [
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
        NSPasteboard.PasteboardType("com.agilebits.onepassword"),
    ]

    private(set) var clips: [String] = []
    private var lastChangeCount: Int = -1
    private var openObserver: NSObjectProtocol?
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = notchWingAttributedTitle("Clips")
        image = notchWingSymbol("clipboard", description: "Recent Clips", size: 14)
        view.toolTip = "Recent clipboard items (read only when notch opens or clicked)"
        view.setAccessibilityLabel("Recent Clipboard Strip")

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

        let candidate: String?
        if let text = pb.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidate = text
        } else if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let first = urls.first {
            candidate = first.isFileURL ? first.path : first.absoluteString
        } else {
            candidate = nil
        }

        guard let value = candidate else { return }
        clips.removeAll { $0 == value }
        clips.insert(value, at: 0)
        if clips.count > Self.maxClips {
            clips.removeLast(clips.count - Self.maxClips)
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
            clips: clips,
            onSelect: { [weak self] clip in
                self?.copyAndClose(clip)
            },
            onClear: { [weak self] in
                self?.clips.removeAll()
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

    private func copyAndClose(_ clip: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(clip, forType: .string)
        lastChangeCount = pb.changeCount
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
    }
}

private final class NotchClipboardPopoverViewController: NSViewController {
    private let clips: [String]
    private let onSelect: (String) -> Void
    private let onClear: () -> Void

    init(clips: [String], onSelect: @escaping (String) -> Void, onClear: @escaping () -> Void) {
        self.clips = clips
        self.onSelect = onSelect
        self.onClear = onClear
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = 292
        let rowHeight: CGFloat = 28
        let height: CGFloat = clips.isEmpty ? 76 : CGFloat(clips.count) * (rowHeight + 4) + 56

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let header = NSTextField(labelWithString: "Recent Clips")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.90)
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

        if clips.isEmpty {
            let empty = NSTextField(labelWithString: "No clips captured yet.")
            empty.font = NSFont.systemFont(ofSize: 12, weight: .regular)
            empty.textColor = NSColor(white: 1.0, alpha: 0.50)
            stack.addArrangedSubview(empty)
        } else {
            let clearButton = NSButton(title: "Clear", target: self, action: #selector(handleClear))
            clearButton.bezelStyle = .inline
            clearButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            clearButton.contentTintColor = NSColor(white: 1.0, alpha: 0.65)
            clearButton.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(clearButton)
            NSLayoutConstraint.activate([
                clearButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
                clearButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            ])

            for (index, clip) in clips.enumerated() {
                let singleLine = clip
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                let preview = singleLine.count > 40 ? String(singleLine.prefix(39)) + "…" : singleLine
                let rowButton = NSButton(title: preview, target: self, action: #selector(handleSelect(_:)))
                rowButton.tag = index
                rowButton.bezelStyle = .rounded
                rowButton.alignment = .left
                rowButton.lineBreakMode = .byTruncatingTail
                rowButton.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
                rowButton.toolTip = clip.count > 300 ? String(clip.prefix(300)) + "…" : clip
                rowButton.translatesAutoresizingMaskIntoConstraints = false
                rowButton.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
                stack.addArrangedSubview(rowButton)
                rowButton.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        view = root
    }

    @objc private func handleSelect(_ sender: NSButton) {
        guard clips.indices.contains(sender.tag) else { return }
        onSelect(clips[sender.tag])
    }

    @objc private func handleClear() {
        onClear()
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
