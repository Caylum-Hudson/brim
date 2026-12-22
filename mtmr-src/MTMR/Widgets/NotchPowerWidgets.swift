//
//  NotchPowerWidgets.swift
//  MTMR
//
//  High-utility native macOS widgets for Brim:
//  1. NotchRecentTrayBarItem  — Recent Screenshots & Downloads Tray (drag-out, Copy, OCR, AirDrop, Trash)
//  2. NotchAppVolumeBarItem   — Per-App Volume Mixer (Master + Scriptable Apps + macOS 14.2+ CoreAudio Process Taps)
//  3. NotchKeepAwakeBarItem   — Keep Mac Awake (native IOPMAssertion Caffeine with timer)
//  4. NotchRunawayAlertBarItem — Smart Runaway-App Monitor (native Darwin proc_pidinfo + Quit / Force Quit)
//

import AudioToolbox
import Cocoa
import CoreAudio
import Darwin
import IOKit.pwr_mgt

// MARK: - Shared Styling Helpers

private var powerWidgetAccent: NSColor { NotchPalette.current.rim }

private func powerWidgetAttributedTitle(_ text: String, color: NSColor = NSColor(white: 1.0, alpha: 0.94)) -> NSAttributedString {
    let attrs: [NSAttributedString.Key: Any] = [
        .foregroundColor: color,
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .baselineOffset: 0.5,
    ]
    let attributed = NSMutableAttributedString(string: text, attributes: attrs)
    attributed.setAlignment(.center, range: NSRange(location: 0, length: attributed.length))
    return attributed
}

private func powerWidgetSymbol(_ name: String, description: String, size: CGFloat = 14.5, color: NSColor? = nil) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: description) else { return nil }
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

private func relativeAgeString(from date: Date) -> String {
    let sec = max(0, Int(Date().timeIntervalSince(date)))
    if sec < 60 { return "\(sec)s ago" }
    if sec < 3600 { return "\(sec / 60)m ago" }
    if sec < 86400 { return "\(sec / 3600)h ago" }
    return "\(sec / 86400)d ago"
}

// MARK: - 1. Recent Screenshots & Downloads Tray (0% Idle CPU)

struct NotchRecentFile: Equatable {
    let url: URL
    let name: String
    let date: Date
    let isScreenshot: Bool
    let isImage: Bool
}

enum NotchRecentScanner {
    private static let ignoredExtensions: Set<String> = ["download", "crdownload", "part", "tmp"]

    static func screenshotFolderURL() -> URL {
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !custom.isEmpty {
            let expanded = (custom as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    static func downloadsFolderURL() -> URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    static func scanRecentFiles(limit: Int = 6, directories: [(url: URL, screenshotsOnly: Bool)]? = nil) -> [NotchRecentFile] {
        let targets = directories ?? [
            (url: downloadsFolderURL(), screenshotsOnly: false),
            (url: screenshotFolderURL(), screenshotsOnly: true),
        ]
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .addedToDirectoryDateKey, .isRegularFileKey, .isHiddenKey]
        var seen = Set<String>()
        var found: [NotchRecentFile] = []

        for target in targets {
            guard let items = try? fm.contentsOfDirectory(
                at: target.url,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for url in items {
                let path = url.standardizedFileURL.path
                guard !seen.contains(path) else { continue }
                let ext = url.pathExtension.lowercased()
                guard !ignoredExtensions.contains(ext) else { continue }

                guard let vals = try? url.resourceValues(forKeys: keys),
                      vals.isRegularFile == true,
                      vals.isHidden != true else { continue }

                let isImg = NotchFileUtilities.isImageFile(url)
                let isScreenRecording = ext == "mov" || ext == "mp4"
                if target.screenshotsOnly && !isImg && !isScreenRecording {
                    continue
                }

                let date = vals.addedToDirectoryDate ?? vals.contentModificationDate ?? Date.distantPast
                seen.insert(path)
                found.append(NotchRecentFile(
                    url: url,
                    name: url.lastPathComponent,
                    date: date,
                    isScreenshot: target.screenshotsOnly,
                    isImage: isImg
                ))
            }
        }

        found.sort { $0.date > $1.date }
        return Array(found.prefix(limit))
    }
}

final class NotchRecentTrayBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    private static let scanQueue = DispatchQueue(label: "nz.caylum.brim.recentTray", qos: .userInitiated)
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = powerWidgetAttributedTitle("Recents")
        image = powerWidgetSymbol("photo.stack", description: "Recent Screenshots & Downloads", size: 14)
        view.toolTip = "Recent Screenshots & Downloads — drag straight into any app"
        view.setAccessibilityLabel("Recent Screenshots & Downloads")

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
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        Self.scanQueue.async { [weak self] in
            let files = NotchRecentScanner.scanRecentFiles(limit: 6)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.view.window != nil else { return }
                let vc = NotchRecentTrayPopoverViewController(files: files) { [weak self] in
                    self?.popover?.performClose(nil)
                }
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
}

private final class DraggableRecentRowView: NSView, NSDraggingSource {
    let file: NotchRecentFile
    private let onActionFeedback: (String) -> Void
    private let onRemoved: (URL) -> Void
    private var dragStart: NSPoint?

    init(file: NotchRecentFile, onActionFeedback: @escaping (String) -> Void, onRemoved: @escaping (URL) -> Void) {
        self.file = file
        self.onActionFeedback = onActionFeedback
        self.onRemoved = onRemoved
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.06).cgColor
        setupSubviews()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSubviews() {
        let thumbView = NSImageView()
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.wantsLayer = true
        thumbView.layer?.cornerRadius = 5
        thumbView.layer?.masksToBounds = true
        let icon = NSWorkspace.shared.icon(forFile: file.url.path)
        icon.size = NSSize(width: 28, height: 28)
        thumbView.image = icon
        if file.isImage {
            DispatchQueue.global(qos: .userInitiated).async { [weak thumbView, url = file.url] in
                if let img = NSImage(contentsOf: url) {
                    let resized = img.resize(maxSize: NSSize(width: 56, height: 56))
                    DispatchQueue.main.async { thumbView?.image = resized }
                }
            }
        }

        let nameLabel = NSTextField(labelWithString: file.name)
        nameLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        nameLabel.textColor = NSColor(white: 1.0, alpha: 0.92)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let meta = (file.isScreenshot ? "Capture · " : "Download · ") + relativeAgeString(from: file.date)
        let metaLabel = NSTextField(labelWithString: meta)
        metaLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        metaLabel.textColor = NSColor(white: 1.0, alpha: 0.48)
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        let copyBtn = makeRowButton(symbol: "doc.on.doc", tip: "Copy to clipboard", action: #selector(copyFile))
        let dropBtn = makeRowButton(symbol: "antenna.radiowaves.left.and.right", tip: "Send via AirDrop", action: #selector(airDropFile))
        let trashBtn = makeRowButton(symbol: "trash", tip: "Move to Trash", action: #selector(trashFile))

        var actionsViews: [NSView] = [copyBtn]
        if file.isImage {
            let ocrBtn = makeRowButton(symbol: "text.viewfinder", tip: "Grab Text (OCR → Clipboard)", action: #selector(ocrFile))
            actionsViews.append(ocrBtn)
        }
        actionsViews.append(contentsOf: [dropBtn, trashBtn])

        let actionsStack = NSStackView(views: actionsViews)
        actionsStack.orientation = .horizontal
        actionsStack.spacing = 4
        actionsStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(thumbView)
        addSubview(nameLabel)
        addSubview(metaLabel)
        addSubview(actionsStack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 42),

            thumbView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            thumbView.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 28),
            thumbView.heightAnchor.constraint(equalToConstant: 28),

            nameLabel.leadingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionsStack.leadingAnchor, constant: -6),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),

            metaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            metaLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionsStack.leadingAnchor, constant: -6),
            metaLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            actionsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            actionsStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func makeRowButton(symbol: String, tip: String, action: Selector) -> NSButton {
        let btn = NSButton(title: "", target: self, action: action)
        btn.bezelStyle = .inline
        btn.isBordered = false
        btn.image = powerWidgetSymbol(symbol, description: tip, size: 12, color: NSColor(white: 1.0, alpha: 0.78))
        btn.toolTip = tip
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.widthAnchor.constraint(equalToConstant: 22).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return btn
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let cur = convert(event.locationInWindow, from: nil)
        guard hypot(cur.x - start.x, cur.y - start.y) >= 4 else { return }
        dragStart = nil

        let draggingItem = NSDraggingItem(pasteboardWriter: file.url as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: file.url.path)
        icon.size = NSSize(width: 32, height: 32)
        draggingItem.setDraggingFrame(NSRect(x: cur.x - 16, y: cur.y - 16, width: 32, height: 32), contents: icon)
        let session = beginDraggingSession(with: [draggingItem], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    @objc private func copyFile() {
        let pb = NSPasteboard.general
        pb.clearContents()
        if file.isImage, let img = NSImage(contentsOf: file.url) {
            pb.writeObjects([img, file.url as NSURL])
        } else {
            pb.writeObjects([file.url as NSURL])
        }
        onActionFeedback("Copied ✓")
    }

    @objc private func ocrFile() {
        onActionFeedback("OCR…")
        NotchFileUtilities.recognizeText(fromFile: file.url) { [weak self] text in
            guard let text, !text.isEmpty else {
                NSSound.beep()
                self?.onActionFeedback("No text")
                return
            }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            self?.onActionFeedback("Text copied ✓")
        }
    }

    @objc private func airDropFile() {
        NotchAirDropView.performAirDrop(items: [file.url])
    }

    @objc private func trashFile() {
        do {
            try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
            onRemoved(file.url)
            onActionFeedback("Moved to Trash")
        } catch {
            NSSound.beep()
        }
    }
}

private final class NotchRecentTrayPopoverViewController: NSViewController {
    private var files: [NotchRecentFile]
    private let onDismiss: () -> Void
    private let stack = NSStackView()
    private let statusLabel = NSTextField(labelWithString: "Drag any item out")

    init(files: [NotchRecentFile], onDismiss: @escaping () -> Void) {
        self.files = files
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = 352
        let height: CGFloat = files.isEmpty ? 96 : CGFloat(files.count) * 48 + 56
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let header = NSTextField(labelWithString: "Recent Captures & Downloads")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        statusLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        statusLabel.textColor = powerWidgetAccent
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(statusLabel)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            statusLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -10),
        ])

        view = root
        rebuildRows()
    }

    private func rebuildRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if files.isEmpty {
            let empty = NSTextField(labelWithString: "No recent screenshots or downloads found.")
            empty.font = NSFont.systemFont(ofSize: 11.5)
            empty.textColor = NSColor(white: 1.0, alpha: 0.5)
            stack.addArrangedSubview(empty)
            return
        }
        for file in files {
            let row = DraggableRecentRowView(
                file: file,
                onActionFeedback: { [weak self] msg in
                    self?.statusLabel.stringValue = msg
                },
                onRemoved: { [weak self] removedURL in
                    self?.files.removeAll { $0.url == removedURL }
                    self?.rebuildRows()
                }
            )
            row.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }
}

// MARK: - 2. Per-App Volume Mixer (Master + Native App Sliders + macOS 14.2+ CoreAudio Process Mute Taps)

struct AudioAppEntry {
    let pid: pid_t
    let name: String
    let bundleID: String
    let icon: NSImage?
    let supportsVolumeSlider: Bool
    var volume: Float
    var isMuted: Bool
    let audioProcessObjectID: AudioObjectID?
}

final class AppAudioMixerEngine {
    static let shared = AppAudioMixerEngine()
    private let queue = DispatchQueue(label: "nz.caylum.brim.audioMixer", qos: .userInitiated)
    private var activeMuteTaps: [pid_t: AudioObjectID] = [:]
    private var terminateObserver: NSObjectProtocol?

    private static let scriptableApps: [String: (appName: String, prop: String, maxVal: Float)] = [
        "com.spotify.client": ("Spotify", "sound volume", 100),
        "com.apple.Music": ("Music", "sound volume", 100),
        "org.videolan.vlc": ("VLC", "audio volume", 256),
    ]

    private init() {
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.releaseAllTaps()
        }
    }

    deinit {
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
        releaseAllTaps()
    }

    func releaseAllTaps() {
        if #available(macOS 14.2, *) {
            for (_, tapID) in activeMuteTaps {
                AudioHardwareDestroyProcessTap(tapID)
            }
        }
        activeMuteTaps.removeAll()
    }

    // Master System Volume (CoreAudio)
    func masterVolume() -> (volume: Float, muted: Bool) {
        guard let dev = defaultOutputDeviceID() else { return (0.5, false) }
        var vol: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol)

        var muteVal: UInt32 = 0
        var mSize = UInt32(MemoryLayout<UInt32>.size)
        var mAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(dev, &mAddr, 0, nil, &mSize, &muteVal)
        return (min(1, max(0, vol)), muteVal != 0)
    }

    func setMasterVolume(_ volume: Float) {
        guard let dev = defaultOutputDeviceID() else { return }
        var vol = Float32(min(1, max(0, volume)))
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &vol)
    }

    func setMasterMuted(_ muted: Bool) {
        guard let dev = defaultOutputDeviceID() else { return }
        var muteVal: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &muteVal)
    }

    func discoverAudioApps(completion: @escaping ([AudioAppEntry]) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            var byPID: [pid_t: AudioAppEntry] = [:]
            let running = NSWorkspace.shared.runningApplications
            let myPID = ProcessInfo.processInfo.processIdentifier

            // 1. Discover real active CoreAudio output processes on macOS 14.2+
            if #available(macOS 14.2, *) {
                for (pid, procObjID, isRunningOutput) in self.coreAudioProcessObjects() {
                    guard pid != myPID, isRunningOutput || self.activeMuteTaps[pid] != nil else { continue }
                    guard let app = running.first(where: { $0.processIdentifier == pid }),
                          let name = app.localizedName, !name.isEmpty else { continue }
                    let bundleID = app.bundleIdentifier ?? ""
                    let isScriptable = Self.scriptableApps[bundleID] != nil
                    let vol = isScriptable ? (self.readScriptableVolume(bundleID: bundleID) ?? 0.8) : (self.activeMuteTaps[pid] != nil ? 0 : 1.0)
                    byPID[pid] = AudioAppEntry(
                        pid: pid,
                        name: name,
                        bundleID: bundleID,
                        icon: app.icon,
                        supportsVolumeSlider: isScriptable,
                        volume: vol,
                        isMuted: self.activeMuteTaps[pid] != nil || (isScriptable && vol <= 0.01),
                        audioProcessObjectID: procObjID
                    )
                }
            }

            // 2. Always include running scriptable media players (Spotify, Music, VLC)
            for app in running {
                guard let bundleID = app.bundleIdentifier,
                      Self.scriptableApps[bundleID] != nil,
                      byPID[app.processIdentifier] == nil,
                      let name = app.localizedName else { continue }
                let vol = self.readScriptableVolume(bundleID: bundleID) ?? 0.8
                byPID[app.processIdentifier] = AudioAppEntry(
                    pid: app.processIdentifier,
                    name: name,
                    bundleID: bundleID,
                    icon: app.icon,
                    supportsVolumeSlider: true,
                    volume: vol,
                    isMuted: vol <= 0.01,
                    audioProcessObjectID: nil
                )
            }

            let sorted = byPID.values.sorted {
                if $0.supportsVolumeSlider != $1.supportsVolumeSlider { return $0.supportsVolumeSlider }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            DispatchQueue.main.async { completion(sorted) }
        }
    }

    func setAppVolume(_ entry: AudioAppEntry, volume: Float) {
        let clamped = min(1, max(0, volume))
        queue.async {
            guard let spec = Self.scriptableApps[entry.bundleID] else { return }
            let scaled = Int((clamped * spec.maxVal).rounded())
            _ = Self.runScript("tell application \"\(spec.appName)\" to set \(spec.prop) to \(scaled)")
        }
    }

    func toggleAppMute(_ entry: AudioAppEntry, completion: @escaping (Bool, String?) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            if entry.supportsVolumeSlider, let spec = Self.scriptableApps[entry.bundleID] {
                let target = entry.isMuted ? Int((0.75 * spec.maxVal).rounded()) : 0
                let ok = Self.runScript("tell application \"\(spec.appName)\" to set \(spec.prop) to \(target)")
                DispatchQueue.main.async { completion(!entry.isMuted && ok, ok ? nil : "Grant Automation access") }
                return
            }

            if #available(macOS 14.2, *), let procObjID = entry.audioProcessObjectID {
                if let existingTap = self.activeMuteTaps.removeValue(forKey: entry.pid) {
                    AudioHardwareDestroyProcessTap(existingTap)
                    DispatchQueue.main.async { completion(false, nil) }
                    return
                }
                let tapDesc = CATapDescription(stereoMixdownOfProcesses: [procObjID])
                tapDesc.muteBehavior = .mutedWhenTapped
                tapDesc.name = "Brim Mute \(entry.name)"
                var tapID: AudioObjectID = kAudioObjectUnknown
                let status = AudioHardwareCreateProcessTap(tapDesc, &tapID)
                if status == noErr && tapID != kAudioObjectUnknown {
                    self.activeMuteTaps[entry.pid] = tapID
                    DispatchQueue.main.async { completion(true, nil) }
                } else {
                    DispatchQueue.main.async { completion(false, "Allow System Audio Recording in Settings") }
                }
                return
            }

            DispatchQueue.main.async { completion(false, "Requires macOS 14.2+") }
        }
    }

    @available(macOS 14.2, *)
    private func coreAudioProcessObjects() -> [(pid: pid_t, objectID: AudioObjectID, isRunningOutput: Bool)] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        var result: [(pid_t, AudioObjectID, Bool)] = []
        for objID in ids {
            var pid: pid_t = 0
            var pSize = UInt32(MemoryLayout<pid_t>.size)
            var pAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(objID, &pAddr, 0, nil, &pSize, &pid) == noErr, pid > 0 else { continue }

            var runningOut: UInt32 = 0
            var rSize = UInt32(MemoryLayout<UInt32>.size)
            var rAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(objID, &rAddr, 0, nil, &rSize, &runningOut)
            result.append((pid, objID, runningOut != 0))
        }
        return result
    }

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private func readScriptableVolume(bundleID: String) -> Float? {
        guard let spec = Self.scriptableApps[bundleID] else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "tell application \"\(spec.appName)\" to return \(spec.prop)"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               let val = Float(str) {
                return min(1, max(0, val / spec.maxVal))
            }
        } catch {}
        return nil
    }

    @discardableResult
    private static func runScript(_ source: String) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}

final class NotchAppVolumeBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = powerWidgetAttributedTitle("Mixer")
        image = powerWidgetSymbol("slider.horizontal.3", description: "App Volume Mixer", size: 14)
        view.toolTip = "Per-App Volume Mixer — adjust Spotify, Music, or mute individual noisy apps"
        view.setAccessibilityLabel("Per-App Volume Mixer")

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
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }

        let master = AppAudioMixerEngine.shared.masterVolume()
        AppAudioMixerEngine.shared.discoverAudioApps { [weak self] apps in
            guard let self, self.view.window != nil else { return }
            let vc = NotchAppVolumePopoverViewController(master: master, apps: apps)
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

    func popoverDidClose(_ notification: Notification) {
        popover = nil
    }
}

private final class NotchAppVolumePopoverViewController: NSViewController {
    private let master: (volume: Float, muted: Bool)
    private var apps: [AudioAppEntry]
    private var masterMuted: Bool
    private let masterSlider = NSSlider(value: 0.5, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let masterMuteBtn = NSButton(title: "", target: nil, action: nil)
    private let noteLabel = NSTextField(labelWithString: "")

    init(master: (volume: Float, muted: Bool), apps: [AudioAppEntry]) {
        self.master = master
        self.masterMuted = master.muted
        self.apps = apps
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = 312
        let height: CGFloat = max(134, CGFloat(apps.count) * 40 + 104)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let header = NSTextField(labelWithString: "Audio Mixer")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        noteLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        noteLabel.textColor = powerWidgetAccent
        noteLabel.alignment = .right
        noteLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(noteLabel)

        // Master row
        let masterRow = NSView()
        masterRow.translatesAutoresizingMaskIntoConstraints = false
        masterRow.wantsLayer = true
        masterRow.layer?.cornerRadius = 8
        masterRow.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.07).cgColor

        let masterLabel = NSTextField(labelWithString: "Master")
        masterLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        masterLabel.textColor = .white
        masterLabel.translatesAutoresizingMaskIntoConstraints = false

        masterSlider.doubleValue = Double(master.volume)
        masterSlider.target = self
        masterSlider.action = #selector(masterSliderChanged)
        masterSlider.translatesAutoresizingMaskIntoConstraints = false

        masterMuteBtn.bezelStyle = .inline
        masterMuteBtn.isBordered = false
        masterMuteBtn.target = self
        masterMuteBtn.action = #selector(toggleMasterMute)
        masterMuteBtn.translatesAutoresizingMaskIntoConstraints = false
        updateMasterMuteIcon()

        masterRow.addSubview(masterLabel)
        masterRow.addSubview(masterSlider)
        masterRow.addSubview(masterMuteBtn)
        root.addSubview(masterRow)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            noteLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            noteLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            masterRow.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            masterRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            masterRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            masterRow.heightAnchor.constraint(equalToConstant: 36),

            masterLabel.leadingAnchor.constraint(equalTo: masterRow.leadingAnchor, constant: 10),
            masterLabel.centerYAnchor.constraint(equalTo: masterRow.centerYAnchor),
            masterLabel.widthAnchor.constraint(equalToConstant: 56),

            masterSlider.leadingAnchor.constraint(equalTo: masterLabel.trailingAnchor, constant: 6),
            masterSlider.trailingAnchor.constraint(equalTo: masterMuteBtn.leadingAnchor, constant: -8),
            masterSlider.centerYAnchor.constraint(equalTo: masterRow.centerYAnchor),

            masterMuteBtn.trailingAnchor.constraint(equalTo: masterRow.trailingAnchor, constant: -8),
            masterMuteBtn.centerYAnchor.constraint(equalTo: masterRow.centerYAnchor),
            masterMuteBtn.widthAnchor.constraint(equalToConstant: 24),
            masterMuteBtn.heightAnchor.constraint(equalToConstant: 24),

            stack.topAnchor.constraint(equalTo: masterRow.bottomAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -10),
        ])

        if apps.isEmpty {
            let empty = NSTextField(labelWithString: "No active audio apps playing right now.")
            empty.font = NSFont.systemFont(ofSize: 11.5)
            empty.textColor = NSColor(white: 1.0, alpha: 0.48)
            stack.addArrangedSubview(empty)
        } else {
            for (idx, app) in apps.enumerated() {
                let row = makeAppRow(app: app, index: idx)
                stack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        view = root
    }

    private func makeAppRow(app: AudioAppEntry, index: Int) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: 34).isActive = true

        let iconView = NSImageView()
        iconView.image = app.icon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: app.name)
        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = NSColor(white: 1.0, alpha: 0.9)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        let muteBtn = NSButton(title: app.isMuted ? "Muted" : "Mute", target: self, action: #selector(handleAppMute(_:)))
        muteBtn.tag = index
        muteBtn.bezelStyle = .inline
        muteBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        muteBtn.contentTintColor = app.isMuted ? NSColor.systemRed : NSColor(white: 1.0, alpha: 0.8)
        muteBtn.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(iconView)
        row.addSubview(label)
        row.addSubview(muteBtn)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.widthAnchor.constraint(equalToConstant: 82),

            muteBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -4),
            muteBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            muteBtn.widthAnchor.constraint(equalToConstant: 46),
        ])

        if app.supportsVolumeSlider {
            let slider = NSSlider(value: Double(app.volume), minValue: 0, maxValue: 1, target: self, action: #selector(handleAppSlider(_:)))
            slider.tag = index
            slider.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(slider)
            NSLayoutConstraint.activate([
                slider.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
                slider.trailingAnchor.constraint(equalTo: muteBtn.leadingAnchor, constant: -8),
                slider.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])
        } else {
            let playing = NSTextField(labelWithString: app.isMuted ? "Silenced" : "Playing")
            playing.font = NSFont.systemFont(ofSize: 10.5)
            playing.textColor = app.isMuted ? NSColor.systemRed : powerWidgetAccent
            playing.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(playing)
            NSLayoutConstraint.activate([
                playing.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
                playing.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])
        }

        return row
    }

    private func updateMasterMuteIcon() {
        masterMuteBtn.image = powerWidgetSymbol(
            masterMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            description: masterMuted ? "Unmute" : "Mute",
            size: 13,
            color: masterMuted ? NSColor.systemRed : powerWidgetAccent
        )
    }

    @objc private func masterSliderChanged() {
        let val = Float(masterSlider.doubleValue)
        AppAudioMixerEngine.shared.setMasterVolume(val)
        if masterMuted && val > 0.01 {
            masterMuted = false
            AppAudioMixerEngine.shared.setMasterMuted(false)
            updateMasterMuteIcon()
        }
    }

    @objc private func toggleMasterMute() {
        masterMuted.toggle()
        AppAudioMixerEngine.shared.setMasterMuted(masterMuted)
        updateMasterMuteIcon()
    }

    @objc private func handleAppSlider(_ sender: NSSlider) {
        guard apps.indices.contains(sender.tag) else { return }
        let val = Float(sender.doubleValue)
        apps[sender.tag].volume = val
        apps[sender.tag].isMuted = val <= 0.01
        AppAudioMixerEngine.shared.setAppVolume(apps[sender.tag], volume: val)
    }

    @objc private func handleAppMute(_ sender: NSButton) {
        guard apps.indices.contains(sender.tag) else { return }
        let idx = sender.tag
        AppAudioMixerEngine.shared.toggleAppMute(apps[idx]) { [weak self] nowMuted, errMsg in
            guard let self, self.apps.indices.contains(idx) else { return }
            self.apps[idx].isMuted = nowMuted
            sender.title = nowMuted ? "Muted" : "Mute"
            sender.contentTintColor = nowMuted ? NSColor.systemRed : NSColor(white: 1.0, alpha: 0.8)
            if let errMsg { self.noteLabel.stringValue = errMsg }
        }
    }
}

// MARK: - 3. Keep Awake / Caffeine (Native IOPMAssertion, 0% Idle CPU)

final class NotchKeepAwakeBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    private var assertionID: IOPMAssertionID = 0
    private(set) var isAwakeActive = false
    private var expiresAt: Date?
    private var countdownTimer: Timer?
    private var terminateObserver: NSObjectProtocol?
    private var popover: NSPopover?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        view.setAccessibilityLabel("Keep Mac Awake")
        updateAppearance()

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.deactivate()
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
        popover?.delegate = nil
        popover?.close()
        deactivate(updateUI: false)
    }

    @discardableResult
    func activate(durationMinutes: Int?) -> Bool {
        deactivate(updateUI: false)
        let reason = "Brim Keep Awake active" as CFString
        var newID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &newID
        )
        guard status == kIOReturnSuccess else { return false }
        assertionID = newID
        isAwakeActive = true
        if let mins = durationMinutes, mins > 0 {
            expiresAt = Date().addingTimeInterval(TimeInterval(mins * 60))
            let t = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
                self?.checkCountdown()
            }
            t.tolerance = 5.0
            countdownTimer = t
        } else {
            expiresAt = nil
        }
        updateAppearance()
        return true
    }

    func deactivate(updateUI: Bool = true) {
        countdownTimer?.invalidate()
        countdownTimer = nil
        expiresAt = nil
        if isAwakeActive && assertionID != 0 {
            IOPMAssertionRelease(assertionID)
        }
        assertionID = 0
        isAwakeActive = false
        if updateUI {
            updateAppearance()
        }
    }

    private func checkCountdown() {
        guard let expiresAt else { return }
        if Date() >= expiresAt {
            deactivate()
        } else {
            updateAppearance()
        }
    }

    private func updateAppearance() {
        if isAwakeActive {
            let label: String
            if let expiresAt {
                let mins = max(1, Int(ceil(expiresAt.timeIntervalSinceNow / 60)))
                label = "\(mins)m"
            } else {
                label = "Awake"
            }
            attributedTitle = powerWidgetAttributedTitle(label, color: powerWidgetAccent)
            image = powerWidgetSymbol("cup.and.saucer.fill", description: "Keeping Mac Awake", size: 14, color: powerWidgetAccent)
            backgroundColor = powerWidgetAccent.withAlphaComponent(0.20)
            view.toolTip = "Keep Mac Awake: Active (\(label)) — click to adjust or turn off"
        } else {
            attributedTitle = powerWidgetAttributedTitle("Awake")
            image = powerWidgetSymbol("cup.and.saucer", description: "Keep Mac Awake", size: 14)
            backgroundColor = nil
            view.toolTip = "Keep Mac Awake (prevents display sleep for 30m, 1h, 2h, or indefinitely)"
        }
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else {
            if isAwakeActive { deactivate() } else { _ = activate(durationMinutes: 60) }
            return
        }
        let vc = KeepAwakePopoverViewController(isActive: isAwakeActive, expiresAt: expiresAt) { [weak self] choice in
            if let mins = choice {
                _ = self?.activate(durationMinutes: mins == 0 ? nil : mins)
            } else {
                self?.deactivate()
            }
            self?.popover?.performClose(nil)
        }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        popover = pop
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
    }
}

private final class KeepAwakePopoverViewController: NSViewController {
    private let isActive: Bool
    private let expiresAt: Date?
    /// nil = turn off, 0 = indefinite, >0 = minutes
    private let onPick: (Int?) -> Void

    init(isActive: Bool, expiresAt: Date?, onPick: @escaping (Int?) -> Void) {
        self.isActive = isActive
        self.expiresAt = expiresAt
        self.onPick = onPick
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 224, height: isActive ? 196 : 164))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let statusText: String
        if isActive {
            if let expiresAt {
                let mins = max(1, Int(ceil(expiresAt.timeIntervalSinceNow / 60)))
                statusText = "Awake · \(mins)m left"
            } else {
                statusText = "Awake · Indefinite"
            }
        } else {
            statusText = "Keep Mac Awake"
        }

        let header = NSTextField(labelWithString: statusText)
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = isActive ? powerWidgetAccent : NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let presets: [(String, Int)] = [
            ("For 30 minutes", 30),
            ("For 1 hour", 60),
            ("For 2 hours", 120),
            ("Until turned off", 0),
        ]
        for (title, mins) in presets {
            let btn = NSButton(title: title, target: self, action: #selector(pickPreset(_:)))
            btn.tag = mins
            btn.bezelStyle = .rounded
            btn.alignment = .left
            btn.font = NSFont.systemFont(ofSize: 11.5)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
            stack.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        if isActive {
            let offBtn = NSButton(title: "Allow Sleep Again", target: self, action: #selector(turnOff))
            offBtn.bezelStyle = .rounded
            offBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            offBtn.contentTintColor = NSColor.systemOrange
            offBtn.translatesAutoresizingMaskIntoConstraints = false
            offBtn.heightAnchor.constraint(equalToConstant: 28).isActive = true
            stack.addArrangedSubview(offBtn)
            offBtn.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -10),
        ])

        view = root
    }

    @objc private func pickPreset(_ sender: NSButton) { onPick(sender.tag) }
    @objc private func turnOff() { onPick(nil) }
}

// MARK: - 4. Smart Runaway-App Monitor (On-Demand Darwin proc_pidinfo, 0% Idle CPU)

struct RunawayAppReading {
    let pid: pid_t
    let name: String
    let icon: NSImage?
    let cpuPercent: Double
}

final class RunawayAppSampler {
    private var previousSample: (time: CFAbsoluteTime, cpuNs: [pid_t: UInt64])?
    private let timebaseInfo: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Samples running GUI applications using native Darwin proc_pidinfo (sub-millisecond, zero subprocesses).
    func sampleTopApps(limit: Int = 6) -> [RunawayAppReading] {
        let now = CFAbsoluteTimeGetCurrent()
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy != .prohibited && $0.processIdentifier > 0 && !$0.isTerminated
        }
        var currentNs: [pid_t: UInt64] = [:]
        currentNs.reserveCapacity(apps.count)

        for app in apps {
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.size)
            let ret = proc_pidinfo(app.processIdentifier, PROC_PIDTASKINFO, 0, &info, size)
            guard ret == size else { continue }
            let rawTime = info.pti_total_user &+ info.pti_total_system
            let ns = timebaseInfo.denom > 0 ? (rawTime / UInt64(timebaseInfo.denom)) * UInt64(timebaseInfo.numer) : rawTime
            currentNs[app.processIdentifier] = ns
        }

        defer { previousSample = (time: now, cpuNs: currentNs) }
        guard let prev = previousSample, now > prev.time + 0.1 else {
            return apps.prefix(limit).compactMap { app in
                guard let name = app.localizedName, !name.isEmpty else { return nil }
                return RunawayAppReading(pid: app.processIdentifier, name: name, icon: app.icon, cpuPercent: 0)
            }
        }

        let elapsedNs = (now - prev.time) * 1_000_000_000.0
        var readings: [RunawayAppReading] = []
        for app in apps {
            let pid = app.processIdentifier
            guard let cur = currentNs[pid],
                  let old = prev.cpuNs[pid],
                  cur >= old,
                  let name = app.localizedName, !name.isEmpty else { continue }
            let pct = (Double(cur - old) / elapsedNs) * 100.0
            readings.append(RunawayAppReading(pid: pid, name: name, icon: app.icon, cpuPercent: pct))
        }
        readings.sort { $0.cpuPercent > $1.cpuPercent }
        return Array(readings.prefix(limit))
    }
}

final class NotchRunawayAlertBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    private static let alertThreshold: Double = 85.0
    private let sampler = RunawayAppSampler()
    private let sampleQueue = DispatchQueue(label: "nz.caylum.brim.runaway", qos: .utility)
    private var openObserver: NSObjectProtocol?
    private var popover: NSPopover?
    private var latestReadings: [RunawayAppReading] = []

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = powerWidgetAttributedTitle("Calm")
        image = powerWidgetSymbol("flame", description: "Runaway App Monitor", size: 14)
        view.toolTip = "Smart Runaway-App Monitor — spots CPU hogs on demand (0% idle CPU)"
        view.setAccessibilityLabel("Runaway App Monitor")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        // Baseline sample on launch + on-demand check whenever notch opens (0% idle CPU when closed!)
        sampleQueue.async { [weak self] in _ = self?.sampler.sampleTopApps(limit: 6) }
        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshReadings(openPopoverAfter: false)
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

    func refreshReadings(openPopoverAfter: Bool) {
        sampleQueue.async { [weak self] in
            guard let self else { return }
            let readings = self.sampler.sampleTopApps(limit: 6)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.latestReadings = readings
                self.updateButtonSummary(readings)
                if openPopoverAfter {
                    self.presentPopover(with: readings)
                }
            }
        }
    }

    private func updateButtonSummary(_ readings: [RunawayAppReading]) {
        if let hot = readings.first, hot.cpuPercent >= Self.alertThreshold {
            let short = hot.name.count > 10 ? String(hot.name.prefix(9)) + "…" : hot.name
            attributedTitle = powerWidgetAttributedTitle("\(short) \(Int(hot.cpuPercent))%", color: NSColor.systemOrange)
            image = powerWidgetSymbol("flame.fill", description: "High CPU App", size: 14, color: NSColor.systemOrange)
            backgroundColor = NSColor.systemOrange.withAlphaComponent(0.22)
            view.toolTip = "High CPU: \(hot.name) using \(Int(hot.cpuPercent))% CPU — click to inspect or quit"
        } else {
            attributedTitle = powerWidgetAttributedTitle("Calm")
            image = powerWidgetSymbol("checkmark.shield", description: "System Calm", size: 14, color: powerWidgetAccent)
            backgroundColor = nil
            if let top = readings.first, top.cpuPercent >= 1 {
                view.toolTip = "All apps calm (top: \(top.name) \(Int(top.cpuPercent))%) — click for top CPU apps"
            } else {
                view.toolTip = "All apps calm — click for top CPU apps"
            }
        }
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }
        refreshReadings(openPopoverAfter: true)
    }

    private func presentPopover(with readings: [RunawayAppReading]) {
        guard view.window != nil else { return }
        let vc = RunawayAppsPopoverViewController(
            readings: readings,
            onQuit: { [weak self] pid, force in
                if let app = NSRunningApplication(processIdentifier: pid) {
                    if force { _ = app.forceTerminate() } else { _ = app.terminate() }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self?.refreshReadings(openPopoverAfter: false)
                }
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

    func popoverDidClose(_ notification: Notification) {
        popover = nil
    }
}

private final class RunawayAppsPopoverViewController: NSViewController {
    private var readings: [RunawayAppReading]
    private let onQuit: (pid_t, Bool) -> Void
    private let stack = NSStackView()

    init(readings: [RunawayAppReading], onQuit: @escaping (pid_t, Bool) -> Void) {
        self.readings = readings
        self.onQuit = onQuit
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = 320
        let height: CGFloat = max(108, CGFloat(readings.count) * 38 + 54)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let header = NSTextField(labelWithString: "Top CPU Apps")
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = NSColor(white: 1.0, alpha: 0.92)
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        let sub = NSTextField(labelWithString: "Sampled on open · 0% idle")
        sub.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        sub.textColor = NSColor(white: 1.0, alpha: 0.45)
        sub.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sub)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            sub.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            sub.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -10),
        ])

        view = root
        rebuildRows()
    }

    private func rebuildRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (idx, item) in readings.enumerated() {
            let row = NSView()
            row.translatesAutoresizingMaskIntoConstraints = false
            row.wantsLayer = true
            row.layer?.cornerRadius = 7
            row.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.055).cgColor
            row.heightAnchor.constraint(equalToConstant: 32).isActive = true

            let iconView = NSImageView()
            iconView.image = item.icon
            iconView.imageScaling = .scaleProportionallyUpOrDown
            iconView.translatesAutoresizingMaskIntoConstraints = false

            let name = NSTextField(labelWithString: item.name)
            name.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
            name.textColor = NSColor(white: 1.0, alpha: 0.92)
            name.lineBreakMode = .byTruncatingTail
            name.translatesAutoresizingMaskIntoConstraints = false

            let pct = NSTextField(labelWithString: String(format: "%.0f%%", item.cpuPercent))
            pct.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            pct.textColor = item.cpuPercent >= 85 ? NSColor.systemOrange : powerWidgetAccent
            pct.alignment = .right
            pct.translatesAutoresizingMaskIntoConstraints = false

            let quitBtn = NSButton(title: "Quit", target: self, action: #selector(quitApp(_:)))
            quitBtn.tag = idx
            quitBtn.bezelStyle = .inline
            quitBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            quitBtn.contentTintColor = NSColor(white: 1.0, alpha: 0.85)
            quitBtn.toolTip = "Quit \(item.name) (Option-click to Force Quit)"
            quitBtn.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(iconView)
            row.addSubview(name)
            row.addSubview(pct)
            row.addSubview(quitBtn)

            NSLayoutConstraint.activate([
                iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 6),
                iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 18),
                iconView.heightAnchor.constraint(equalToConstant: 18),

                name.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
                name.trailingAnchor.constraint(lessThanOrEqualTo: pct.leadingAnchor, constant: -6),
                name.centerYAnchor.constraint(equalTo: row.centerYAnchor),

                pct.trailingAnchor.constraint(equalTo: quitBtn.leadingAnchor, constant: -8),
                pct.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                pct.widthAnchor.constraint(equalToConstant: 44),

                quitBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -6),
                quitBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])

            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    @objc private func quitApp(_ sender: NSButton) {
        guard readings.indices.contains(sender.tag) else { return }
        let item = readings[sender.tag]
        let force = NSEvent.modifierFlags.contains(.option)
        onQuit(item.pid, force)
        readings.remove(at: sender.tag)
        rebuildRows()
    }
}
