//
//  NotchPowerWidgets.swift
//  MTMR
//
//  High-utility native macOS widgets for Brim:
//  1. NotchRecentTrayBarItem  — Recent Screenshots & Downloads Tray (drag-out, Copy, OCR, AirDrop, Trash)
//  2. NotchAppVolumeBarItem   — Per-App Volume Mixer (Master + Scriptable Apps + macOS 14.2+ CoreAudio Process Taps)
//  3. NotchKeepAwakeBarItem   — Keep Mac Awake (timer, low-battery and app rules; the session itself is in KeepAwakeProcess)
//  4. NotchRunawayAlertBarItem — Smart Runaway-App Monitor (native Darwin proc_pidinfo + Quit / Force Quit)
//

import AudioToolbox
import Carbon
import Cocoa
import CoreAudio
import Darwin
import IOKit.ps
import Vision

// MARK: - Shared Styling Helpers
// (FirstMouseButton, FirstMouseSlider, FirstMouseSearchField live in NotchSharedUI.swift)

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

private final class PowerFlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private final class PowerPassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class PowerCapsuleView: NSView {
    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2.0
    }
}

// MARK: - 1. Recent Screenshots & Downloads Tray (0% Idle CPU)

struct NotchRecentFile: Equatable {
    let url: URL
    let name: String
    let date: Date
    let isScreenshot: Bool
    let isImage: Bool
}

enum NotchRecentFilter: Int, CaseIterable {
    case all = 0
    case screenshots = 1
    case downloads = 2

    var title: String {
        switch self {
        case .all: return "All"
        case .screenshots: return "Screenshots"
        case .downloads: return "Downloads"
        }
    }
}

enum NotchRecentPinStore {
    static let pinnedPathsKey = "brim.recentTray.pinnedPaths"

    static func pinnedPaths() -> [String] {
        UserDefaults.standard.stringArray(forKey: pinnedPathsKey) ?? []
    }

    static func pinnedSet() -> Set<String> {
        Set(pinnedPaths())
    }

    static func isPinned(_ url: URL) -> Bool {
        pinnedSet().contains(url.standardizedFileURL.path)
    }

    @discardableResult
    static func togglePin(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        var current = pinnedPaths()
        if let idx = current.firstIndex(of: path) {
            current.remove(at: idx)
            UserDefaults.standard.set(current, forKey: pinnedPathsKey)
            return false
        } else {
            current.insert(path, at: 0)
            UserDefaults.standard.set(current, forKey: pinnedPathsKey)
            return true
        }
    }

    static func resolvePinnedFiles(screenshotFolder: URL) -> [NotchRecentFile] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .addedToDirectoryDateKey, .isRegularFileKey]
        let ssPath = screenshotFolder.standardizedFileURL.path
        var validPaths: [String] = []
        var result: [NotchRecentFile] = []
        for path in pinnedPaths() {
            let url = URL(fileURLWithPath: path)
            guard fm.fileExists(atPath: path),
                  let vals = try? url.resourceValues(forKeys: keys),
                  vals.isRegularFile == true else { continue }
            validPaths.append(path)
            let isImg = NotchFileUtilities.isImageFile(url)
            let isSS = path.hasPrefix(ssPath + "/") && (isImg || ["mov", "mp4"].contains(url.pathExtension.lowercased()))
            let date = vals.addedToDirectoryDate ?? vals.contentModificationDate ?? Date.distantPast
            result.append(NotchRecentFile(
                url: url,
                name: url.lastPathComponent,
                date: date,
                isScreenshot: isSS,
                isImage: isImg
            ))
        }
        if validPaths.count != pinnedPaths().count {
            UserDefaults.standard.set(validPaths, forKey: pinnedPathsKey)
        }
        return result
    }
}

enum NotchRecentScanner {
    private static let ignoredExtensions: Set<String> = [
        "download", "crdownload", "part", "tmp", "partial", "opdownload",
    ]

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
                let name = url.lastPathComponent
                guard !name.hasPrefix(".") else { continue }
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
                    name: name,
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
    static let thumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        return cache
    }()
    private var popover: NSPopover?
    private var scanGeneration: UInt = 0

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = powerWidgetAttributedTitle("Recents")
        image = powerWidgetSymbol("photo.stack", description: "Recent Screenshots & Downloads", size: 14)
        view.toolTip = "Recent Files. Your latest screenshots and downloads."
        view.setAccessibilityLabel("Recent Files")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        scanGeneration &+= 1
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            scanGeneration &+= 1
            popover.performClose(nil)
            return
        }
        guard view.window != nil, (view.window as? StudioSimulator)?.isNotchOpen != false else { return }
        scanGeneration &+= 1
        let gen = scanGeneration
        NotchPopoverRegistry.shared.beginPendingPopover()

        Self.scanQueue.async { [weak self] in
            guard self != nil else {
                DispatchQueue.main.async {
                    NotchPopoverRegistry.shared.endPendingPopover()
                }
                return
            }
            let scanned = NotchRecentScanner.scanRecentFiles(limit: 24)
            let pinned = NotchRecentPinStore.resolvePinnedFiles(screenshotFolder: NotchRecentScanner.screenshotFolderURL())
            var seen = Set<String>()
            var combined: [NotchRecentFile] = []
            for item in pinned {
                let p = item.url.standardizedFileURL.path
                if seen.insert(p).inserted { combined.append(item) }
            }
            for item in scanned {
                let p = item.url.standardizedFileURL.path
                if seen.insert(p).inserted { combined.append(item) }
            }
            DispatchQueue.main.async { [weak self] in
                defer { NotchPopoverRegistry.shared.endPendingPopover() }
                guard let self,
                      self.scanGeneration == gen,
                      self.view.window != nil,
                      (self.view.window as? StudioSimulator)?.isNotchOpen != false else { return }
                if let existing = self.popover {
                    NotchPopoverRegistry.shared.unregister(existing)
                    existing.delegate = nil
                    existing.close()
                    self.popover = nil
                }
                let vc = NotchRecentTrayPopoverViewController(files: combined) { [weak self] in
                    self?.popover?.performClose(nil)
                }
                let pop = NotchPopover()
                NotchPopoverStyle.dress(pop)
                pop.behavior = .transient
                pop.delegate = self
                pop.appearance = NSAppearance(named: .darkAqua)
                pop.contentViewController = vc
                vc.hostPopover = pop
                self.popover = pop
                pop.show(relativeTo: self.view.bounds, of: self.view, preferredEdge: .minY)
                NotchPopoverRegistry.shared.register(pop, activity: .clipboardAndFiles)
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
}

private final class DraggableRecentRowView: NotchQuietRow, NSDraggingSource {
    let file: NotchRecentFile
    let isPinned: Bool
    private let onActionFeedback: (String) -> Void
    private let onRemoved: (URL) -> Void
    private let onTogglePin: (URL) -> Void
    private let onStageToShelf: ((URL) -> Void)?
    private var dragStart: NSPoint?

    init(
        file: NotchRecentFile,
        isPinned: Bool,
        onActionFeedback: @escaping (String) -> Void,
        onRemoved: @escaping (URL) -> Void,
        onTogglePin: @escaping (URL) -> Void,
        onStageToShelf: ((URL) -> Void)? = nil
    ) {
        self.file = file
        self.isPinned = isPinned
        self.onActionFeedback = onActionFeedback
        self.onRemoved = onRemoved
        self.onTogglePin = onTogglePin
        self.onStageToShelf = onStageToShelf
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = NotchPopoverStyle.groupRadius
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor(white: 1.0, alpha: NotchGlass.isOn ? 0 : isPinned ? 0.09 : 0.06).cgColor
        layer?.borderWidth = NotchPopoverStyle.separatorHeight
        layer?.borderColor = NotchPopoverStyle.outline(isPinned ? NotchPopoverStyle.accent.withAlphaComponent(0.42) : NotchPopoverStyle.cardBorderColor).cgColor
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
        // Concentric inner radius: groupRadius (12) - inset (4) = controlRadius (8)
        thumbView.layer?.cornerRadius = NotchPopoverStyle.controlRadius
        thumbView.layer?.cornerCurve = .continuous
        thumbView.layer?.masksToBounds = true
        let cacheKey = file.url.standardizedFileURL.path as NSString
        if file.isImage, let cached = NotchRecentTrayBarItem.thumbnailCache.object(forKey: cacheKey) {
            thumbView.image = cached
        } else {
            let icon = NSWorkspace.shared.icon(forFile: file.url.path)
            icon.size = NSSize(width: 40, height: 40)
            thumbView.image = icon
            if file.isImage {
                DispatchQueue.global(qos: .userInitiated).async { [weak thumbView, url = file.url] in
                    if let img = NSImage(contentsOf: url) {
                        let resized = img.resize(maxSize: NSSize(width: 80, height: 80))
                        NotchRecentTrayBarItem.thumbnailCache.setObject(resized, forKey: cacheKey)
                        DispatchQueue.main.async { thumbView?.image = resized }
                    }
                }
            }
        }

        let nameLabel = NSTextField(labelWithString: file.name)
        nameLabel.font = NotchPopoverStyle.bodyMediumFont
        nameLabel.textColor = NotchPopoverStyle.primaryText
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let prefix = isPinned ? "Pinned · " : ""
        let meta = prefix + (file.isScreenshot ? "Capture · " : "Download · ") + relativeAgeString(from: file.date)
        let metaLabel = NSTextField(labelWithString: meta)
        metaLabel.font = NotchPopoverStyle.secondaryFont
        metaLabel.textColor = isPinned ? NotchPopoverStyle.accent.withAlphaComponent(0.88) : NotchPopoverStyle.secondaryText
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        let pinBtn = NotchPopoverStyle.makeActionButton(
            title: "",
            symbolName: isPinned ? "pin.fill" : "pin",
            style: .ghost,
            target: self,
            action: #selector(togglePin)
        )
        pinBtn.toolTip = isPinned ? "Unpin file" : "Pin file to top"
        pinBtn.setAccessibilityLabel(isPinned ? "Unpin file" : "Pin file")
        pinBtn.contentTintColor = isPinned ? NotchPopoverStyle.accent : NotchPopoverStyle.secondaryText
        pinBtn.horizontalPadding = 0
        pinBtn.buttonHeight = 24
        NSLayoutConstraint.activate([
            pinBtn.widthAnchor.constraint(equalToConstant: 24),
            pinBtn.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight),
        ])

        let primaryBtn: FirstMouseButton
        if file.isImage {
            primaryBtn = NotchPopoverStyle.makeActionButton(
                title: "Copy Image",
                style: .compact,
                target: self,
                action: #selector(copyImage)
            )
            primaryBtn.toolTip = "Copy image (PNG) to clipboard"
        } else {
            primaryBtn = NotchPopoverStyle.makeActionButton(
                title: "Open",
                style: .compact,
                target: self,
                action: #selector(openFile)
            )
            primaryBtn.toolTip = "Open file"
        }
        primaryBtn.setContentHuggingPriority(.required, for: .horizontal)
        primaryBtn.setContentCompressionResistancePriority(.required, for: .horizontal)

        let overflowBtn = NotchPopoverStyle.makeOverflowMenuButton(
            accessibilityLabel: "More actions for \(file.name)",
            menuBuilder: { [weak self] in
                self?.buildActionMenu() ?? NSMenu()
            }
        )

        // On glass the pin stands next to the menu, as a pinned file keeps it at rest.
        let actionsStack = NSStackView(views: NotchGlass.isOn ? [primaryBtn, pinBtn, overflowBtn] : [pinBtn, primaryBtn, overflowBtn])
        actionsStack.orientation = .horizontal
        actionsStack.alignment = .centerY
        actionsStack.spacing = 4
        actionsStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(thumbView)
        addSubview(nameLabel)
        addSubview(metaLabel)
        addSubview(actionsStack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: NotchPopoverStyle.tallLine(48)),

            thumbView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: NotchPopoverStyle.rowPad(4)),
            thumbView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            thumbView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            thumbView.widthAnchor.constraint(equalToConstant: NotchPopoverStyle.tallLine(48) - 8),

            nameLabel.leadingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: 9),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: NotchGlass.isOn ? 7 : 8),

            metaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            metaLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: NotchGlass.isOn ? -7 : -8),

            actionsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: NotchGlass.isOn ? -4 : -6),
            actionsStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        // The words end before all the controls, or on glass at rest before the one or two there.
        let labels = [nameLabel, metaLabel]
        func end(before view: NSView) -> [NSLayoutConstraint] {
            labels.map { $0.trailingAnchor.constraint(lessThanOrEqualTo: view.leadingAnchor, constant: -8) }
        }
        guard NotchGlass.isOn else { return NSLayoutConstraint.activate(end(before: actionsStack)) }
        keepQuiet(isPinned ? [primaryBtn] : [primaryBtn, pinBtn], shown: end(before: actionsStack),
                  resting: end(before: isPinned ? pinBtn : overflowBtn))
    }

    private func buildActionMenu() -> NSMenu {
        let menu = NSMenu(title: file.name)

        // What the row only shows under the pointer is in its menu too.
        if NotchGlass.isOn {
            let first = NSMenuItem(title: file.isImage ? "Copy Image" : "Open", action: file.isImage ? #selector(copyImage) : #selector(openFile), keyEquivalent: "")
            let pin = NSMenuItem(title: isPinned ? "Unpin File" : "Pin File", action: #selector(togglePin), keyEquivalent: "")
            for item in [first, pin] {
                item.target = self
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        if file.isImage {
            let ocrItem = NSMenuItem(title: "Copy Text from Image", action: #selector(ocrFile), keyEquivalent: "")
            ocrItem.target = self
            menu.addItem(ocrItem)

            let copyFileItem = NSMenuItem(title: "Copy File", action: #selector(copyFile), keyEquivalent: "")
            copyFileItem.target = self
            menu.addItem(copyFileItem)
        } else {
            let copyFileItem = NSMenuItem(title: "Copy File", action: #selector(copyFile), keyEquivalent: "")
            copyFileItem.target = self
            menu.addItem(copyFileItem)
        }

        let airDropItem = NSMenuItem(title: "AirDrop…", action: #selector(airDropFile), keyEquivalent: "")
        airDropItem.target = self
        menu.addItem(airDropItem)

        if onStageToShelf != nil {
            let stageItem = NSMenuItem(title: "Add to File Shelf", action: #selector(stageFile), keyEquivalent: "")
            stageItem.target = self
            menu.addItem(stageItem)
        }

        let revealItem = NSMenuItem(title: "Reveal in Finder", action: #selector(revealInFinder), keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)

        menu.addItem(.separator())

        let trashItem = NSMenuItem(title: "Move to Trash", action: #selector(trashFile), keyEquivalent: "")
        trashItem.target = self
        trashItem.attributedTitle = NSAttributedString(
            string: "Move to Trash",
            attributes: [.foregroundColor: NotchPopoverStyle.destructiveTint]
        )
        menu.addItem(trashItem)
        return menu
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        buildActionMenu()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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

    @objc private func togglePin() {
        let nowPinned = NotchRecentPinStore.togglePin(file.url)
        onActionFeedback(nowPinned ? "Pinned ✓" : "Unpinned")
        onTogglePin(file.url)
    }

    @objc private func stageFile() {
        onStageToShelf?(file.url)
        onActionFeedback("Added ✓")
    }

    @objc private func openFile() {
        NSWorkspace.shared.open(file.url)
        onActionFeedback("Opened")
    }

    @objc private func copyImage() {
        guard let image = NSImage(contentsOf: file.url) else {
            NSSound.beep()
            onActionFeedback("Read failed")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        var wrote = pb.writeObjects([image])
        if let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            pb.setData(png, forType: .png)
            wrote = true
        }
        onActionFeedback(wrote ? "Image copied ✓" : "Copy failed")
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

    @objc private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    @objc private func ocrFile() {
        onActionFeedback("Reading text…")
        NotchFileUtilities.recognizeText(fromFile: file.url) { [weak self] rawText in
            let text = rawText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else {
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
            if NotchRecentPinStore.isPinned(file.url) {
                NotchRecentPinStore.togglePin(file.url)
            }
            NotchRecentTrayBarItem.thumbnailCache.removeObject(forKey: file.url.standardizedFileURL.path as NSString)
            onRemoved(file.url)
            onActionFeedback("Moved to Trash")
        } catch {
            NSSound.beep()
        }
    }
}

final class NotchRecentTrayPopoverViewController: NSViewController {
    private static let popoverWidth: CGFloat = NotchPopoverStyle.listWidth
    private static var rowHeight: CGFloat { NotchPopoverStyle.tallLine(48) }
    private static var rowSpacing: CGFloat { NotchPopoverStyle.rowGap(6) }
    private static let filterBarHeight: CGFloat = 24
    private static let emptyStateHeight: CGFloat = 112

    weak var hostPopover: NSPopover?
    private var files: [NotchRecentFile]
    private var activeFilter: NotchRecentFilter = .all
    private let onStageToShelf: ((URL) -> Void)?
    private let onDismiss: () -> Void
    private let scrollView = NotchFadingScrollView()
    private let docView = PowerFlippedDocumentView()
    private let stack = NSStackView()
    private var scrollHeightConstraint: NSLayoutConstraint?
    private let statusLabel = NSTextField(labelWithString: "Drag files into any app")
    private var filterButtons: [NotchRecentFilter: FirstMouseButton] = [:]

    private static func listHeight(forDisplayedCount count: Int) -> CGFloat {
        guard count > 0 else { return emptyStateHeight }
        let natural = CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * rowSpacing
        let chrome = NotchPopoverStyle.headerHeight + NotchPopoverStyle.sectionSpacing * 2 + filterBarHeight + NotchPopoverStyle.contentInset
        return min(natural, NotchPopoverStyle.listHeightLimit(NotchPopoverStyle.maxScrollableListHeight, chrome: chrome))
    }

    private static func preferredHeight(forDisplayedCount count: Int) -> CGFloat {
        let inset = NotchPopoverStyle.contentInset
        // header + sectionSpacing + filter + sectionSpacing + list + bottomInset
        return NotchPopoverStyle.headerHeight
            + NotchPopoverStyle.sectionSpacing
            + filterBarHeight
            + NotchPopoverStyle.sectionSpacing
            + listHeight(forDisplayedCount: count)
            + bottomGap
    }

    /// In glass the last row's picture, not its highlight, stands as far from the edge as from the side.
    private static var bottomGap: CGFloat { NotchGlass.isOn ? 12 : NotchPopoverStyle.contentInset }

    init(files: [NotchRecentFile], onStageToShelf: ((URL) -> Void)? = nil, onDismiss: @escaping () -> Void) {
        self.files = files
        self.onStageToShelf = onStageToShelf
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width = Self.popoverWidth
        let inset = NotchPopoverStyle.contentInset
        let initialCount = filteredAndSortedFiles().count
        let initialListHeight = Self.listHeight(forDisplayedCount: initialCount)
        let height = Self.preferredHeight(forDisplayedCount: initialCount)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        statusLabel.font = NotchPopoverStyle.secondaryFont
        statusLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.accent
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let header = NotchPopoverStyle.makeHeader(
            title: "Recent Files",
            trailingViews: [statusLabel],
            showsDivider: true
        )
        root.addSubview(header)

        let filterRow = NSStackView()
        filterRow.orientation = .horizontal
        filterRow.alignment = .centerY
        filterRow.spacing = 6
        filterRow.translatesAutoresizingMaskIntoConstraints = false
        for filter in NotchRecentFilter.allCases {
            let btn = NotchPopoverStyle.makeActionButton(
                title: filter.title,
                style: .compact,
                target: self,
                action: #selector(handleFilterTap(_:))
            )
            NotchPopoverStyle.styleActionButton(btn, style: .compact, active: filter == activeFilter)
            btn.tag = filter.rawValue
            btn.heightAnchor.constraint(equalToConstant: Self.filterBarHeight).isActive = true
            filterButtons[filter] = btn
        }
        NotchPopoverStyle.choices(NotchRecentFilter.allCases.compactMap { filterButtons[$0] }).forEach(filterRow.addArrangedSubview)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        filterRow.addArrangedSubview(spacer)
        root.addSubview(filterRow)

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        docView.frame = NSRect(x: 0, y: 0, width: width - inset * 2, height: initialListHeight)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.rowSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stack)
        scrollView.documentView = docView
        root.addSubview(scrollView)

        let heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: initialListHeight)
        scrollHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            filterRow.topAnchor.constraint(equalTo: header.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing),
            filterRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: NotchPopoverStyle.textInset),
            filterRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.textInset),
            filterRow.heightAnchor.constraint(equalToConstant: Self.filterBarHeight),

            scrollView.topAnchor.constraint(equalTo: filterRow.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.bottomGap),
            heightConstraint,

            stack.topAnchor.constraint(equalTo: docView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
        ])

        view = root
        rebuildRows()
    }

    @objc private func handleFilterTap(_ sender: NSButton) {
        guard let next = NotchRecentFilter(rawValue: sender.tag) else { return }
        activeFilter = next
        for (filter, btn) in filterButtons {
            NotchPopoverStyle.styleActionButton(btn, style: .compact, active: filter == activeFilter)
        }
        rebuildRows()
    }

    private func filteredAndSortedFiles() -> [NotchRecentFile] {
        let pinnedSet = NotchRecentPinStore.pinnedSet()
        let filtered: [NotchRecentFile]
        switch activeFilter {
        case .all:
            filtered = files
        case .screenshots:
            filtered = files.filter { $0.isScreenshot }
        case .downloads:
            filtered = files.filter { !$0.isScreenshot }
        }
        let sorted = filtered.sorted { lhs, rhs in
            let lPin = pinnedSet.contains(lhs.url.standardizedFileURL.path)
            let rPin = pinnedSet.contains(rhs.url.standardizedFileURL.path)
            if lPin != rPin { return lPin }
            return lhs.date > rhs.date
        }
        return Array(sorted.prefix(12))
    }

    private func rebuildRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let pinnedSet = NotchRecentPinStore.pinnedSet()
        let displayed = filteredAndSortedFiles()
        let visibleListHeight = Self.listHeight(forDisplayedCount: displayed.count)
        let naturalHeight = displayed.isEmpty
            ? Self.emptyStateHeight
            : CGFloat(displayed.count) * Self.rowHeight + CGFloat(max(0, displayed.count - 1)) * Self.rowSpacing
        let innerWidth = Self.popoverWidth - NotchPopoverStyle.contentInset * 2
        docView.frame = NSRect(x: 0, y: 0, width: innerWidth, height: max(naturalHeight, visibleListHeight))
        scrollHeightConstraint?.constant = visibleListHeight

        let targetSize = NSSize(width: Self.popoverWidth, height: Self.preferredHeight(forDisplayedCount: displayed.count))
        NotchPopoverStyle.resize(self, popover: hostPopover, to: targetSize)
        if displayed.isEmpty {
            let emptyText: String
            let subtitle: String
            switch activeFilter {
            case .all:
                emptyText = "No recent files"
                subtitle = "Screenshots and downloads will appear here."
            case .screenshots:
                emptyText = "No recent screenshots"
                subtitle = "Switch to All to view downloads."
            case .downloads:
                emptyText = "No recent downloads"
                subtitle = "Switch to All to view screenshots."
            }
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: "photo.stack",
                title: emptyText,
                subtitle: subtitle
            )
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            wrapper.heightAnchor.constraint(equalToConstant: Self.emptyStateHeight).isActive = true
            wrapper.addSubview(empty)
            NSLayoutConstraint.activate([
                empty.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                empty.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
                empty.leadingAnchor.constraint(greaterThanOrEqualTo: wrapper.leadingAnchor, constant: 8),
                empty.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor, constant: -8),
            ])
            stack.addArrangedSubview(wrapper)
            wrapper.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            return
        }
        for file in displayed {
            let isPinned = pinnedSet.contains(file.url.standardizedFileURL.path)
            let row = DraggableRecentRowView(
                file: file,
                isPinned: isPinned,
                onActionFeedback: { [weak self] msg in
                    self?.statusLabel.stringValue = msg
                },
                onRemoved: { [weak self] removedURL in
                    self?.files.removeAll { $0.url == removedURL }
                    self?.rebuildRows()
                },
                onTogglePin: { [weak self] _ in
                    self?.rebuildRows()
                },
                onStageToShelf: onStageToShelf
            )
            row.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }
}

// MARK: - 2. Per-App Volume Mixer (Master + Scriptable Apps + macOS 14.2+ CoreAudio Process Gain Taps)

struct AudioAppEntry {
    let pid: pid_t
    let name: String
    let bundleID: String
    let icon: NSImage?
    let supportsVolumeSlider: Bool
    var volume: Float
    var isMuted: Bool
    let audioProcessObjectIDs: [AudioObjectID]
}

@available(macOS 14.2, *)
private final class ProcessGainTap {
    let pid: pid_t
    let processObjectIDs: [AudioObjectID]
    let appName: String
    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var isIOProcRunning = false
    private let targetGainPtr: UnsafeMutablePointer<Float>
    private let currentGainPtr: UnsafeMutablePointer<Float>
    private(set) var volume: Float
    private(set) var isMuted: Bool

    init?(pid: pid_t, processObjectIDs: [AudioObjectID], appName: String, initialVolume: Float, muted: Bool, outputDeviceUID: String) {
        let uniqueIDs = Array(Set(processObjectIDs)).sorted()
        guard !uniqueIDs.isEmpty else { return nil }
        self.pid = pid
        self.processObjectIDs = uniqueIDs
        self.appName = appName
        self.volume = initialVolume
        self.isMuted = muted
        self.targetGainPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        self.currentGainPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        let linear = muted ? 0.0 : Self.perceptualGain(initialVolume)
        self.targetGainPtr.initialize(to: linear)
        self.currentGainPtr.initialize(to: linear)

        let tapDesc = CATapDescription(stereoMixdownOfProcesses: uniqueIDs)
        tapDesc.name = "Brim Volume \(appName)"
        tapDesc.muteBehavior = .mutedWhenTapped
        tapDesc.isPrivate = true

        var createdTap: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &createdTap)
        guard tapStatus == noErr, createdTap != kAudioObjectUnknown else {
            cleanupPointers()
            return nil
        }
        self.tapID = createdTap

        // CoreAudio's .mutedWhenTapped only silences the tapped process while an aggregate device
        // hosting the tap is actively started, so always start it even when muted (IOProc writes zeros).
        if !attachAggregateAndStart(outputDeviceUID: outputDeviceUID) {
            destroy()
            return nil
        }
    }

    deinit {
        destroy()
    }

    private static func perceptualGain(_ volume: Float) -> Float {
        let clamped = min(1, max(0, volume))
        return clamped <= 0.005 ? 0 : powf(clamped, 1.6)
    }

    func update(volume newVolume: Float, muted newMuted: Bool, outputDeviceUID: String) -> Bool {
        self.volume = newVolume
        self.isMuted = newMuted
        let linear = newMuted ? 0.0 : Self.perceptualGain(newVolume)
        targetGainPtr.pointee = linear

        // Never write currentGainPtr while the RT audio IOProc is running (data race).
        // When stopped, initialize it cleanly before starting the aggregate device.
        if !isIOProcRunning {
            currentGainPtr.pointee = linear
            return attachAggregateAndStart(outputDeviceUID: outputDeviceUID)
        }
        return true
    }

    func rebuildForOutputDevice(_ outputDeviceUID: String) {
        stopAggregate()
        _ = attachAggregateAndStart(outputDeviceUID: outputDeviceUID)
    }

    private func attachAggregateAndStart(outputDeviceUID: String) -> Bool {
        guard tapID != kAudioObjectUnknown else { return false }
        guard let tapUID = Self.readTapUID(tapID) else { return false }

        var tapFormat = AudioStreamBasicDescription()
        var fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var fmtAddr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(tapID, &fmtAddr, 0, nil, &fmtSize, &tapFormat)
        let tapIsNonInterleaved = (tapFormat.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let tapBufferCount = tapIsNonInterleaved ? max(1, Int(tapFormat.mChannelsPerFrame)) : 1

        let aggUID = "nz.caylum.brim.mixer.\(UUID().uuidString)"
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "Brim Mixer \(appName)",
            kAudioAggregateDeviceUIDKey as String: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey as String: outputDeviceUID,
            kAudioAggregateDeviceClockDeviceKey as String: outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceSubDeviceListKey as String: [
                [kAudioSubDeviceUIDKey as String: outputDeviceUID],
            ],
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapUIDKey as String: tapUID,
                    kAudioSubTapDriftCompensationKey as String: true,
                ],
            ],
        ]

        var aggID: AudioObjectID = kAudioObjectUnknown
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggID)
        guard aggStatus == noErr, aggID != kAudioObjectUnknown else { return false }
        self.aggregateDeviceID = aggID

        let gainPtr = self.targetGainPtr
        let smoothPtr = self.currentGainPtr
        let tapBufCount = tapBufferCount

        var procID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, nil) { _, inInputData, _, outOutputData, _ in
            let outList = UnsafeMutableAudioBufferListPointer(outOutputData)
            guard !outList.isEmpty else { return }

            let targetGain = gainPtr.pointee
            var g = smoothPtr.pointee

            let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            if inList.isEmpty || (targetGain <= 0.0001 && g <= 0.0005) {
                for buf in outList {
                    if let dst = buf.mData { memset(dst, 0, Int(buf.mDataByteSize)) }
                }
                smoothPtr.pointee = 0
                return
            }

            // Read the tail buffers corresponding to the tap stream (avoids picking up USB mic inputs on combo devices).
            let tapStart = max(0, inList.count - tapBufCount)
            let inCount = inList.count - tapStart
            let outCount = outList.count
            // Fast-ramp to zero when muting on the RT thread itself (avoids cross-thread write race on currentGainPtr).
            let smoothCoeff: Float = targetGain <= 0.0001 ? 0.08 : 0.006

            if inCount == 1 && outCount == 1 {
                let inBuf = inList[tapStart]
                let outBuf = outList[0]
                guard let dstRaw = outBuf.mData else { return }
                guard let srcRaw = inBuf.mData else {
                    memset(dstRaw, 0, Int(outBuf.mDataByteSize))
                    return
                }
                let inCh = max(1, Int(inBuf.mNumberChannels))
                let outCh = max(1, Int(outBuf.mNumberChannels))
                let inFrames = Int(inBuf.mDataByteSize) / (MemoryLayout<Float>.size * inCh)
                let outFrames = Int(outBuf.mDataByteSize) / (MemoryLayout<Float>.size * outCh)
                let frames = min(inFrames, outFrames)
                let src = srcRaw.assumingMemoryBound(to: Float.self)
                let dst = dstRaw.assumingMemoryBound(to: Float.self)
                if inCh == outCh {
                    for f in 0..<frames {
                        g += (targetGain - g) * smoothCoeff
                        let base = f * outCh
                        for c in 0..<outCh { dst[base + c] = src[base + c] * g }
                    }
                } else {
                    let copyCh = min(inCh, outCh)
                    for f in 0..<frames {
                        g += (targetGain - g) * smoothCoeff
                        let sBase = f * inCh
                        let dBase = f * outCh
                        for c in 0..<copyCh { dst[dBase + c] = src[sBase + c] * g }
                        if outCh > copyCh {
                            for c in copyCh..<outCh { dst[dBase + c] = 0 }
                        }
                    }
                }
                if outFrames > frames {
                    memset(dst.advanced(by: frames * outCh), 0, (outFrames - frames) * outCh * MemoryLayout<Float>.size)
                }
            } else if inCount == 1 && outCount >= 2 {
                // Interleaved tap -> non-interleaved output buffers
                let inBuf = inList[tapStart]
                guard let srcRaw = inBuf.mData else {
                    for buf in outList {
                        if let dst = buf.mData { memset(dst, 0, Int(buf.mDataByteSize)) }
                    }
                    return
                }
                let inCh = max(1, Int(inBuf.mNumberChannels))
                let inFrames = Int(inBuf.mDataByteSize) / (MemoryLayout<Float>.size * inCh)
                let src = srcRaw.assumingMemoryBound(to: Float.self)
                var minOutFrames = Int.max
                for ch in 0..<outCount {
                    minOutFrames = min(minOutFrames, Int(outList[ch].mDataByteSize) / MemoryLayout<Float>.size)
                }
                let frames = min(inFrames, minOutFrames == Int.max ? 0 : minOutFrames)
                for f in 0..<frames {
                    g += (targetGain - g) * smoothCoeff
                    for ch in 0..<outCount {
                        guard let dstRaw = outList[ch].mData else { continue }
                        let dst = dstRaw.assumingMemoryBound(to: Float.self)
                        dst[f] = ch < inCh ? src[f * inCh + ch] * g : 0
                    }
                }
                for ch in 0..<outCount {
                    let outFrames = Int(outList[ch].mDataByteSize) / MemoryLayout<Float>.size
                    if outFrames > frames, let dstRaw = outList[ch].mData {
                        let dst = dstRaw.assumingMemoryBound(to: Float.self)
                        memset(dst.advanced(by: frames), 0, (outFrames - frames) * MemoryLayout<Float>.size)
                    }
                }
            } else if inCount >= 2 && outCount == 1 {
                // Non-interleaved tap -> interleaved output buffer
                let outBuf = outList[0]
                guard let dstRaw = outBuf.mData else { return }
                let outCh = max(1, Int(outBuf.mNumberChannels))
                let outFrames = Int(outBuf.mDataByteSize) / (MemoryLayout<Float>.size * outCh)
                let inFrames = Int(inList[tapStart].mDataByteSize) / MemoryLayout<Float>.size
                let frames = min(inFrames, outFrames)
                let dst = dstRaw.assumingMemoryBound(to: Float.self)
                for f in 0..<frames {
                    g += (targetGain - g) * smoothCoeff
                    let dBase = f * outCh
                    for ch in 0..<outCh {
                        if ch < inCount, let srcRaw = inList[tapStart + ch].mData {
                            let src = srcRaw.assumingMemoryBound(to: Float.self)
                            dst[dBase + ch] = src[f] * g
                        } else {
                            dst[dBase + ch] = 0
                        }
                    }
                }
                if outFrames > frames {
                    memset(dst.advanced(by: frames * outCh), 0, (outFrames - frames) * outCh * MemoryLayout<Float>.size)
                }
            } else {
                // Non-interleaved tap -> non-interleaved output buffers
                var minOutFrames = Int.max
                for ch in 0..<outCount {
                    minOutFrames = min(minOutFrames, Int(outList[ch].mDataByteSize) / MemoryLayout<Float>.size)
                }
                let inFrames = Int(inList[tapStart].mDataByteSize) / MemoryLayout<Float>.size
                let frames = min(inFrames, minOutFrames == Int.max ? 0 : minOutFrames)
                for f in 0..<frames {
                    g += (targetGain - g) * smoothCoeff
                    for ch in 0..<outCount {
                        guard let dstRaw = outList[ch].mData else { continue }
                        let dst = dstRaw.assumingMemoryBound(to: Float.self)
                        if ch < inCount, let srcRaw = inList[tapStart + ch].mData {
                            let src = srcRaw.assumingMemoryBound(to: Float.self)
                            dst[f] = src[f] * g
                        } else {
                            dst[f] = 0
                        }
                    }
                }
                for ch in 0..<outCount {
                    let outFrames = Int(outList[ch].mDataByteSize) / MemoryLayout<Float>.size
                    if outFrames > frames, let dstRaw = outList[ch].mData {
                        let dst = dstRaw.assumingMemoryBound(to: Float.self)
                        memset(dst.advanced(by: frames), 0, (outFrames - frames) * MemoryLayout<Float>.size)
                    }
                }
            }

            smoothPtr.pointee = (targetGain <= 0.0001 && g <= 0.0005) ? 0 : g
        }

        guard ioStatus == noErr, let procID else {
            AudioHardwareDestroyAggregateDevice(aggID)
            self.aggregateDeviceID = kAudioObjectUnknown
            return false
        }
        self.ioProcID = procID

        let startStatus = AudioDeviceStart(aggID, procID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(aggID, procID)
            AudioHardwareDestroyAggregateDevice(aggID)
            self.ioProcID = nil
            self.aggregateDeviceID = kAudioObjectUnknown
            return false
        }
        self.isIOProcRunning = true
        return true
    }

    private func stopAggregate() {
        if let procID = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            if isIOProcRunning {
                AudioDeviceStop(aggregateDeviceID, procID)
                isIOProcRunning = false
            }
            AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
            ioProcID = nil
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
    }

    private var pointersCleaned = false
    private func cleanupPointers() {
        guard !pointersCleaned else { return }
        pointersCleaned = true
        targetGainPtr.deinitialize(count: 1)
        targetGainPtr.deallocate()
        currentGainPtr.deinitialize(count: 1)
        currentGainPtr.deallocate()
    }

    func destroy() {
        stopAggregate()
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
        cleanupPointers()
    }

    private static func readTapUID(_ tapID: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &ref) == noErr,
              let cf = ref?.takeRetainedValue() else { return nil }
        return cf as String
    }
}

final class AppAudioMixerEngine {
    static let shared = AppAudioMixerEngine()

    /// Ensures every NotchApprovalHold.begin()/end() pair is balanced at most once,
    /// keeps popover protection switched on the main thread, and never leaks on early return or deinit.
    private final class ApprovalHoldTicket {
        private let lock = NSLock()
        private var active = false
        private weak var popover: NSPopover?

        init(popover: NSPopover?) {
            self.popover = popover
        }

        func acquire() {
            lock.lock()
            guard !active else {
                lock.unlock()
                return
            }
            active = true
            let pop = popover
            lock.unlock()

            let work = {
                NotchApprovalHold.begin()
                NotchApprovalHold.protectPopover(pop, during: true)
            }
            if Thread.isMainThread {
                work()
            } else {
                DispatchQueue.main.async(execute: work)
            }
        }

        func release() {
            lock.lock()
            guard active else {
                lock.unlock()
                return
            }
            active = false
            let pop = popover
            lock.unlock()

            let work = {
                NotchApprovalHold.protectPopover(pop, during: false)
                NotchApprovalHold.end()
            }
            if Thread.isMainThread {
                work()
            } else {
                DispatchQueue.main.async(execute: work)
            }
        }

        deinit {
            release()
        }
    }

    private struct PendingVolumeWrite {
        let target: Int
        let persist: Bool
        let generation: UInt64
    }

    private let queue = DispatchQueue(label: "nz.caylum.brim.audioMixer", qos: .userInteractive)
    private let volumeLock = NSLock()
    private var pendingVolumes: [String: PendingVolumeWrite] = [:]
    private var inFlightWriteKeys: Set<String> = []
    private var writeGeneration: [String: UInt64] = [:]
    private var lastSentVolumes: [String: Int] = [:]
    private var drainingBundles: Set<String> = []
    private var verifiedScriptableBundles: Set<String> = []
    private var verifiedTapPIDs: Set<pid_t> = []
    private var cachedSetterScripts: [String: NSAppleScript] = [:]
    private var cachedGetterScripts: [String: NSAppleScript] = [:]
    private var activeProcessTaps: [pid_t: AnyObject] = [:]
    private var savedPreMuteVolumes: [pid_t: Float] = [:]
    private var appliedRememberedBundles: Set<String> = []
    private var savedMasterPreMuteVolume: Float = 0.5
    private let duckLock = NSLock()
    private var _isDucked = false
    private var _preDuckVolumes: [String: Float] = [:]
    private var defaultOutputListenerInstalled = false
    private var defaultOutputListenerBlock: AudioObjectPropertyListenerBlock?
    private var terminateObserver: NSObjectProtocol?
    private var appQuitObserver: NSObjectProtocol?

    /// Optional override for scriptable volume writes (used by deterministic concurrency tests).
    var scriptableVolumeWriter: ((_ bundleID: String, _ scaled: Int) -> Bool)?

    private static let rememberVolumesKey = "nz.caylum.brim.mixerRememberVolumes"
    private static let savedVolumesKey = "nz.caylum.brim.mixerSavedVolumes"

    private static let scriptableApps: [String: (appName: String, prop: String, maxVal: Float)] = [
        "com.spotify.client": ("Spotify", "sound volume", 100),
        "com.apple.Music": ("Music", "sound volume", 100),
        "org.videolan.vlc": ("VLC", "audio volume", 256),
    ]

    var rememberVolumes: Bool {
        get { UserDefaults.standard.bool(forKey: Self.rememberVolumesKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.rememberVolumesKey) }
    }

    static func appKey(for entry: AudioAppEntry) -> String {
        entry.bundleID.isEmpty ? "pid:\(entry.pid)" : entry.bundleID
    }

    var isDucked: Bool {
        duckLock.lock()
        defer { duckLock.unlock() }
        return _isDucked
    }

    var preDuckVolumes: [String: Float] {
        duckLock.lock()
        defer { duckLock.unlock() }
        return _preDuckVolumes
    }

    func setDuckState(active: Bool, preDuckVolumes: [String: Float]) {
        duckLock.lock()
        _isDucked = active
        _preDuckVolumes = preDuckVolumes
        duckLock.unlock()
    }

    func clearDuckState() {
        duckLock.lock()
        _isDucked = false
        _preDuckVolumes.removeAll()
        duckLock.unlock()
    }

    static let callsMediaTokens = ["spotify", "music", "chrome", "safari", "firefox", "arc"]
    static let callsKeepTokens = ["zoom", "teams", "slack", "discord", "facetime"]
    static let focusQuietTokens = ["slack", "discord", "messages", "mail"]
    static let focusMediaTokens = ["spotify", "music", "vlc"]

    struct SceneAdjustment {
        let index: Int
        let volume: Float
        let persist: Bool
    }

    static func appMatches(_ app: AudioAppEntry, tokens: [String]) -> Bool {
        let lowerName = app.name.lowercased()
        let lowerBundle = app.bundleID.lowercased()
        return tokens.contains { lowerName.contains($0) || lowerBundle.contains($0) }
    }

    /// Computes per-app target volumes for a scene, ensuring any previously ducked
    /// unmatched app is restored to its exact pre-duck volume with `persist: false`.
    static func resolveSceneAdjustments(
        scene: String,
        apps: [AudioAppEntry],
        isDucked: Bool,
        preDuckVolumes: [String: Float]
    ) -> [SceneAdjustment] {
        var adjustments: [SceneAdjustment] = []
        let savedPreDuck = isDucked ? preDuckVolumes : [:]

        switch scene {
        case "Calls":
            for (idx, app) in apps.enumerated() {
                if appMatches(app, tokens: callsKeepTokens) {
                    adjustments.append(SceneAdjustment(index: idx, volume: 1.0, persist: true))
                } else if appMatches(app, tokens: callsMediaTokens) {
                    adjustments.append(SceneAdjustment(index: idx, volume: 0.20, persist: true))
                } else if let previous = savedPreDuck[appKey(for: app)] {
                    adjustments.append(SceneAdjustment(index: idx, volume: previous, persist: false))
                }
            }
        case "Focus":
            for (idx, app) in apps.enumerated() {
                if appMatches(app, tokens: focusQuietTokens) {
                    adjustments.append(SceneAdjustment(index: idx, volume: 0.25, persist: true))
                } else if appMatches(app, tokens: focusMediaTokens) {
                    adjustments.append(SceneAdjustment(index: idx, volume: 0.70, persist: true))
                } else if let previous = savedPreDuck[appKey(for: app)] {
                    adjustments.append(SceneAdjustment(index: idx, volume: previous, persist: false))
                }
            }
        case "Reset":
            for idx in apps.indices {
                adjustments.append(SceneAdjustment(index: idx, volume: 1.0, persist: true))
            }
        default:
            break
        }
        return adjustments
    }

    /// Applies a mixer scene and clears duck state only after all matched updates
    /// and unmatched pre-duck restorations have been delivered.
    @discardableResult
    func applyScene(
        _ scene: String,
        apps: [AudioAppEntry],
        apply: (_ index: Int, _ volume: Float, _ persist: Bool) -> Void
    ) -> Bool {
        guard scene == "Calls" || scene == "Focus" || scene == "Reset" else {
            return false
        }
        let wasDucked = isDucked
        let savedPreDuck = wasDucked ? preDuckVolumes : [:]
        let adjustments = Self.resolveSceneAdjustments(
            scene: scene,
            apps: apps,
            isDucked: wasDucked,
            preDuckVolumes: savedPreDuck
        )
        for adjustment in adjustments {
            apply(adjustment.index, adjustment.volume, adjustment.persist)
        }
        if wasDucked {
            clearDuckState()
        }
        return true
    }

    private func savedVolumesDictLocked() -> [String: Float] {
        guard let raw = UserDefaults.standard.dictionary(forKey: Self.savedVolumesKey) else { return [:] }
        var out: [String: Float] = [:]
        for (key, value) in raw {
            if let num = value as? NSNumber {
                out[key] = min(1, max(0, num.floatValue))
            }
        }
        return out
    }

    private func savedVolumesDict() -> [String: Float] {
        volumeLock.lock()
        defer { volumeLock.unlock() }
        return savedVolumesDictLocked()
    }

    func savedVolume(for bundleID: String) -> Float? {
        guard !bundleID.isEmpty else { return nil }
        volumeLock.lock()
        defer { volumeLock.unlock() }
        return savedVolumesDictLocked()[bundleID]
    }

    func saveVolume(_ volume: Float, for bundleID: String) {
        guard rememberVolumes, !bundleID.isEmpty else { return }
        volumeLock.lock()
        var dict = savedVolumesDictLocked()
        dict[bundleID] = min(1, max(0, volume))
        UserDefaults.standard.set(dict, forKey: Self.savedVolumesKey)
        volumeLock.unlock()
    }

    private func performScriptableVolumeWrite(bundleID: String, scaled: Int) -> Bool {
        volumeLock.lock()
        let writer = scriptableVolumeWriter
        volumeLock.unlock()
        if let writer {
            return writer(bundleID, scaled)
        }
        return applyScriptableVolume(bundleID: bundleID, scaled: scaled)
    }

    #if STUDIO_SELF_TEST
    // Pause at the retry boundary without depending on wall-clock timing.
    var testRetryBoundary: (() -> Void)?
    var testRetryFinished: (() -> Void)?
    func hasInFlightWrite(for bundleID: String) -> Bool {
        volumeLock.lock()
        defer { volumeLock.unlock() }
        return inFlightWriteKeys.contains(bundleID)
    }

    func hasPendingWrite(for bundleID: String) -> Bool {
        volumeLock.lock()
        defer { volumeLock.unlock() }
        return pendingVolumes[bundleID] != nil
    }

    func cachedScaledVolume(for bundleID: String) -> Int? {
        volumeLock.lock()
        defer { volumeLock.unlock() }
        return lastSentVolumes[bundleID]
    }

    func waitForWriteDrain(for bundleID: String, timeout: TimeInterval = 5.0) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            volumeLock.lock()
            let idle = !inFlightWriteKeys.contains(bundleID) &&
                pendingVolumes[bundleID] == nil &&
                !drainingBundles.contains(bundleID)
            volumeLock.unlock()
            if idle { return true }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return false
    }

    func resetWriteQueueForTesting(bundleID: String, cachedVolume: Float?) {
        volumeLock.lock()
        pendingVolumes.removeValue(forKey: bundleID)
        inFlightWriteKeys.remove(bundleID)
        drainingBundles.remove(bundleID)
        writeGeneration.removeValue(forKey: bundleID)
        if let cachedVolume, let spec = Self.scriptableApps[bundleID] {
            let clamped = min(1, max(0, cachedVolume))
            lastSentVolumes[bundleID] = Int((clamped * spec.maxVal).rounded())
        } else {
            lastSentVolumes.removeValue(forKey: bundleID)
        }
        volumeLock.unlock()
    }
    #endif

    private init() {
        queue.setSpecific(key: Self.queueKey, value: ())
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.releaseAllTaps()
        }
        appQuitObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            let bundleID = app.bundleIdentifier
            self?.queue.async { [weak self] in
                self?.removeProcessTap(forPID: pid)
                if let bundleID {
                    self?.appliedRememberedBundles.remove(bundleID)
                }
            }
        }
    }

    deinit {
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
        if let appQuitObserver { NSWorkspace.shared.notificationCenter.removeObserver(appQuitObserver) }
        releaseAllTaps()
    }

    func releaseAllTaps() {
        let work = { [weak self] in
            guard let self else { return }
            if #available(macOS 14.2, *) {
                for (_, obj) in self.activeProcessTaps {
                    (obj as? ProcessGainTap)?.destroy()
                }
            }
            self.activeProcessTaps.removeAll()
            self.savedPreMuteVolumes.removeAll()
            self.volumeLock.lock()
            self.verifiedTapPIDs.removeAll()
            self.volumeLock.unlock()
            self.updateDefaultOutputListenerLocked()
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            work()
        } else {
            queue.sync(execute: work)
        }
    }

    private static let queueKey = DispatchSpecificKey<Void>()

    private func removeProcessTap(forPID pid: pid_t) {
        if #available(macOS 14.2, *), let existing = activeProcessTaps.removeValue(forKey: pid) as? ProcessGainTap {
            existing.destroy()
        }
        savedPreMuteVolumes.removeValue(forKey: pid)
        volumeLock.lock()
        verifiedTapPIDs.remove(pid)
        volumeLock.unlock()
        updateDefaultOutputListenerLocked()
    }

    private func needsApprovalHold(for entry: AudioAppEntry, targetVolume: Float? = nil) -> Bool {
        volumeLock.lock()
        defer { volumeLock.unlock() }
        if Self.scriptableApps[entry.bundleID] != nil,
           !verifiedScriptableBundles.contains(entry.bundleID) {
            return true
        }
        if #available(macOS 14.2, *), !entry.audioProcessObjectIDs.isEmpty {
            if let vol = targetVolume, vol >= 0.99 {
                return false
            }
            if !verifiedTapPIDs.contains(entry.pid) {
                return true
            }
        }
        return false
    }

    private func updateDefaultOutputListenerLocked() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if activeProcessTaps.isEmpty {
            if defaultOutputListenerInstalled, let block = defaultOutputListenerBlock {
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block)
                defaultOutputListenerInstalled = false
                defaultOutputListenerBlock = nil
            }
        } else if !defaultOutputListenerInstalled {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self else { return }
                if #available(macOS 14.2, *), let outUID = self.defaultOutputDeviceUID() {
                    for (_, obj) in self.activeProcessTaps {
                        (obj as? ProcessGainTap)?.rebuildForOutputDevice(outUID)
                    }
                }
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block) == noErr {
                defaultOutputListenerBlock = block
                defaultOutputListenerInstalled = true
            }
        }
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
        var didSetMute = false
        for elem: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: elem
            )
            var settable: DarwinBoolean = false
            if AudioObjectHasProperty(dev, &addr),
               AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr,
               settable.boolValue {
                if AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &muteVal) == noErr {
                    didSetMute = true
                    if elem == kAudioObjectPropertyElementMain { break }
                }
            }
        }
        if !didSetMute {
            if muted {
                let current = masterVolume().volume
                if current > 0.02 { savedMasterPreMuteVolume = current }
                setMasterVolume(0)
            } else {
                setMasterVolume(max(0.15, savedMasterPreMuteVolume))
            }
        }
    }

    func discoverAudioApps(onError: ((String?) -> Void)? = nil, completion: @escaping ([AudioAppEntry]) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let running = NSWorkspace.shared.runningApplications
            let myPID = ProcessInfo.processInfo.processIdentifier
            var runningByPID: [pid_t: NSRunningApplication] = [:]
            var runningByBundleID: [String: NSRunningApplication] = [:]
            var regularAppsByBundleID: [(bundleID: String, app: NSRunningApplication)] = []
            for app in running {
                runningByPID[app.processIdentifier] = app
                if let bid = app.bundleIdentifier, !bid.isEmpty {
                    if app.activationPolicy == .regular || runningByBundleID[bid] == nil {
                        runningByBundleID[bid] = app
                    }
                    if app.activationPolicy == .regular {
                        regularAppsByBundleID.append((bundleID: bid, app: app))
                    }
                }
            }
            regularAppsByBundleID.sort { $0.bundleID.count > $1.bundleID.count }

            var byGroupKey: [String: AudioAppEntry] = [:]
            var groupObjectIDs: [String: Set<AudioObjectID>] = [:]
            var groupIsRunning: [String: Bool] = [:]
            var groupApps: [String: NSRunningApplication] = [:]

            // 1. Discover real active CoreAudio output processes on macOS 14.2+, grouping helper processes by parent GUI app.
            if #available(macOS 14.2, *) {
                for proc in self.coreAudioProcessObjects() {
                    guard let ownerApp = Self.resolveOwnerApp(
                        pid: proc.pid,
                        audioBundleID: proc.bundleID,
                        runningByPID: runningByPID,
                        runningByBundleID: runningByBundleID,
                        regularAppsByBundleID: regularAppsByBundleID
                    ) else { continue }
                    let ownerPID = ownerApp.processIdentifier
                    guard ownerPID != myPID else { continue }
                    guard let name = ownerApp.localizedName, !name.isEmpty else { continue }

                    let bundleID = ownerApp.bundleIdentifier ?? ""
                    let groupKey = bundleID.isEmpty ? "pid:\(ownerPID)" : bundleID
                    groupApps[groupKey] = ownerApp
                    groupObjectIDs[groupKey, default: []].insert(proc.objectID)
                    if proc.isRunningOutput {
                        groupIsRunning[groupKey] = true
                    }
                }

                var liveTapPIDs = Set<pid_t>()
                for (groupKey, ownerApp) in groupApps {
                    let ownerPID = ownerApp.processIdentifier
                    let activeTap = self.activeProcessTaps[ownerPID] as? ProcessGainTap
                    let isRunning = groupIsRunning[groupKey] ?? false
                    guard isRunning || activeTap != nil else { continue }
                    guard let name = ownerApp.localizedName, !name.isEmpty else { continue }
                    liveTapPIDs.insert(ownerPID)
                    let bundleID = ownerApp.bundleIdentifier ?? ""
                    let isScriptable = Self.scriptableApps[bundleID] != nil
                    let objIDs = Array(groupObjectIDs[groupKey] ?? []).sorted()
                    let vol: Float
                    let muted: Bool
                    if let tap = activeTap {
                        vol = tap.isMuted ? 0.0 : tap.volume
                        muted = tap.isMuted || tap.volume <= 0.005
                    } else if isScriptable, let scriptVol = self.readScriptableVolume(bundleID: bundleID) {
                        vol = scriptVol
                        muted = scriptVol <= 0.01
                    } else {
                        vol = 1.0
                        muted = false
                    }
                    byGroupKey[groupKey] = AudioAppEntry(
                        pid: ownerPID,
                        name: name,
                        bundleID: bundleID,
                        icon: ownerApp.icon,
                        supportsVolumeSlider: true,
                        volume: vol,
                        isMuted: muted,
                        audioProcessObjectIDs: objIDs
                    )
                }

                // Prune orphaned taps whose parent app no longer has any live CoreAudio process objects.
                for tapPID in Array(self.activeProcessTaps.keys) where !liveTapPIDs.contains(tapPID) {
                    self.removeProcessTap(forPID: tapPID)
                }
            }

            // 2. Always include running scriptable media players (Spotify, Music, VLC)
            for app in running {
                guard let bundleID = app.bundleIdentifier,
                      Self.scriptableApps[bundleID] != nil,
                      byGroupKey[bundleID] == nil,
                      let name = app.localizedName else { continue }
                let vol = self.readScriptableVolume(bundleID: bundleID) ?? 0.8
                byGroupKey[bundleID] = AudioAppEntry(
                    pid: app.processIdentifier,
                    name: name,
                    bundleID: bundleID,
                    icon: app.icon,
                    supportsVolumeSlider: true,
                    volume: vol,
                    isMuted: vol <= 0.01,
                    audioProcessObjectIDs: []
                )
            }

            // 3. Auto-apply saved levels (< 0.99) when "Remember levels" is enabled and no active tap exists yet.
            let shouldRemember = self.rememberVolumes
            let savedMap = shouldRemember ? self.savedVolumesDict() : [:]
            var entries = Array(byGroupKey.values)
            var autoApplyError: String?
            if shouldRemember {
                for idx in entries.indices {
                    let entry = entries[idx]
                    guard !entry.bundleID.isEmpty,
                          let saved = savedMap[entry.bundleID],
                          saved < 0.99,
                          self.activeProcessTaps[entry.pid] == nil else { continue }
                    let clamped = min(1, max(0, saved))
                    var applied = false
                    if let spec = Self.scriptableApps[entry.bundleID] {
                        // Only auto-apply saved level once per scriptable app session so we don't clobber
                        // volume changes the user made directly inside Spotify/Music/VLC.
                        guard !self.appliedRememberedBundles.contains(entry.bundleID) else { continue }
                        let target = Int((clamped * spec.maxVal).rounded())
                        if self.applyScriptableVolume(bundleID: entry.bundleID, scaled: target) {
                            self.volumeLock.lock()
                            if !self.inFlightWriteKeys.contains(entry.bundleID) &&
                                self.pendingVolumes[entry.bundleID] == nil {
                                self.lastSentVolumes[entry.bundleID] = target
                            }
                            self.volumeLock.unlock()
                            self.appliedRememberedBundles.insert(entry.bundleID)
                            applied = true
                        }
                    }
                    if !applied, #available(macOS 14.2, *), !entry.audioProcessObjectIDs.isEmpty {
                        if let err = self.applyProcessTapVolumeSync(entry: entry, clamped: clamped).error, autoApplyError == nil {
                            autoApplyError = err
                        }
                        if self.activeProcessTaps[entry.pid] != nil {
                            applied = true
                        }
                    }
                    if applied {
                        entries[idx].volume = clamped
                        entries[idx].isMuted = clamped <= 0.005
                    }
                }
            }

            let sorted = entries.sorted {
                if $0.supportsVolumeSlider != $1.supportsVolumeSlider { return $0.supportsVolumeSlider }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            DispatchQueue.main.async {
                if let autoApplyError { onError?(autoApplyError) }
                completion(sorted)
            }
        }
    }

    func setAppVolume(_ entry: AudioAppEntry, volume: Float, persist: Bool = true, hostPopover: NSPopover? = nil, onError: ((String?) -> Void)? = nil) {
        let clamped = min(1, max(0, volume))
        if let spec = Self.scriptableApps[entry.bundleID] {
            let scaled = Int((clamped * spec.maxVal).rounded())
            let bundleID = entry.bundleID

            // Coalesce rapid slider ticks to latest-value-only so there is NEVER a queue backlog.
            // Never deduplicate against cached volume while a write for this key is in-flight or pending,
            // so a restoration back to the previous cached value always supersedes the in-flight write.
            var shouldStartDrain = false
            let useTestWriter: Bool
            let requestedGen: UInt64
            volumeLock.lock()
            // Even a cache hit supersedes a delayed retry of an older intent.
            requestedGen = (writeGeneration[bundleID] ?? 0) &+ 1
            writeGeneration[bundleID] = requestedGen
            let hasActiveOrPending = inFlightWriteKeys.contains(bundleID) || pendingVolumes[bundleID] != nil
            if !hasActiveOrPending && lastSentVolumes[bundleID] == scaled {
                volumeLock.unlock()
                if persist && rememberVolumes && !bundleID.isEmpty {
                    saveVolume(clamped, for: bundleID)
                }
                return
            }
            pendingVolumes[bundleID] = PendingVolumeWrite(target: scaled, persist: persist, generation: requestedGen)
            if !drainingBundles.contains(bundleID) {
                drainingBundles.insert(bundleID)
                shouldStartDrain = true
            }
            useTestWriter = scriptableVolumeWriter != nil
            volumeLock.unlock()

            guard shouldStartDrain else { return }
            let ticket: ApprovalHoldTicket? = (!useTestWriter && needsApprovalHold(for: entry, targetVolume: clamped))
                ? ApprovalHoldTicket(popover: hostPopover)
                : nil
            ticket?.acquire()
            queue.async { [weak self] in
                guard let self else {
                    ticket?.release()
                    return
                }
                if #available(macOS 14.2, *),
                   self.activeProcessTaps[entry.pid] != nil,
                   !entry.audioProcessObjectIDs.isEmpty {
                    var latestTarget = scaled
                    var latestPersist = persist
                    var latestGen = requestedGen
                    self.volumeLock.lock()
                    if let pending = self.pendingVolumes.removeValue(forKey: bundleID) {
                        latestTarget = pending.target
                        latestPersist = pending.persist
                        latestGen = pending.generation
                    }
                    self.drainingBundles.remove(bundleID)
                    self.lastSentVolumes.removeValue(forKey: bundleID)
                    self.volumeLock.unlock()
                    let latestClamped = min(1, max(0, Float(latestTarget) / spec.maxVal))
                    self.applyProcessTapVolumeWithRetry(
                        entry: entry,
                        clamped: latestClamped,
                        persist: latestPersist,
                        ticket: ticket,
                        generation: latestGen,
                        isRetry: false,
                        onSuccess: { [weak self] in
                            guard let self else { return }
                            self.volumeLock.lock()
                            if (self.writeGeneration[bundleID] ?? 0) == latestGen {
                                self.lastSentVolumes[bundleID] = latestTarget
                            }
                            self.volumeLock.unlock()
                        },
                        onError: onError
                    )
                    return
                }
                let result = self.drainVolumeUpdates(for: bundleID)
                if result.ok {
                    ticket?.release()
                    return
                }
                let attemptTarget = result.lastAttemptedTarget ?? scaled
                let attemptClamped = min(1, max(0, Float(attemptTarget) / spec.maxVal))
                let attemptPersist = result.lastPersist
                let attemptGeneration = result.lastAttemptedGeneration ?? requestedGen
                var needsRetry = result.elapsed > 0.35
                #if STUDIO_SELF_TEST
                if self.testRetryBoundary != nil { needsRetry = true }
                #endif
                if needsRetry {
                    self.queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        guard let self else {
                            ticket?.release()
                            return
                        }
                        #if STUDIO_SELF_TEST
                        defer { self.testRetryFinished?() }
                        self.testRetryBoundary?()
                        #endif
                        self.volumeLock.lock()
                        let currentGen = self.writeGeneration[bundleID] ?? 0
                        if currentGen != attemptGeneration {
                            self.volumeLock.unlock()
                            ticket?.release()
                            return
                        }
                        self.lastSentVolumes.removeValue(forKey: bundleID)
                        self.inFlightWriteKeys.insert(bundleID)
                        self.volumeLock.unlock()

                        let retryClamped = min(1, max(0, Float(attemptTarget) / spec.maxVal))
                        let retryOK = self.performScriptableVolumeWrite(bundleID: bundleID, scaled: attemptTarget)

                        self.volumeLock.lock()
                        let superseded = self.writeGeneration[bundleID] != attemptGeneration
                        // A newer request already scheduled its own drain on this serial queue.
                        // Transfer the in-flight marker so a stale read cannot suppress it.
                        if self.pendingVolumes[bundleID] == nil {
                            self.inFlightWriteKeys.remove(bundleID)
                        }
                        if !superseded && retryOK {
                            self.lastSentVolumes[bundleID] = attemptTarget
                        }
                        self.volumeLock.unlock()
                        if superseded {
                            ticket?.release()
                            return
                        }
                        if retryOK {
                            if attemptPersist && self.rememberVolumes && !bundleID.isEmpty {
                                self.saveVolume(retryClamped, for: bundleID)
                            }
                            ticket?.release()
                            DispatchQueue.main.async { onError?(nil) }
                            return
                        }
                        if #available(macOS 14.2, *), !entry.audioProcessObjectIDs.isEmpty {
                            self.applyProcessTapVolumeWithRetry(
                                entry: entry,
                                clamped: retryClamped,
                                persist: attemptPersist,
                                ticket: ticket,
                                generation: attemptGeneration,
                                isRetry: false,
                                onSuccess: { [weak self] in
                                    guard let self else { return }
                                    self.volumeLock.lock()
                                    if (self.writeGeneration[bundleID] ?? 0) == attemptGeneration {
                                        self.lastSentVolumes[bundleID] = attemptTarget
                                    }
                                    self.volumeLock.unlock()
                                },
                                onError: onError
                            )
                        } else {
                            ticket?.release()
                            DispatchQueue.main.async { onError?("Grant Automation access") }
                        }
                    }
                    return
                }
                if #available(macOS 14.2, *), !entry.audioProcessObjectIDs.isEmpty {
                    self.applyProcessTapVolumeWithRetry(
                        entry: entry,
                        clamped: attemptClamped,
                        persist: attemptPersist,
                        ticket: ticket,
                        generation: attemptGeneration,
                        isRetry: false,
                        onSuccess: { [weak self] in
                            guard let self else { return }
                            self.volumeLock.lock()
                            if (self.writeGeneration[bundleID] ?? 0) == attemptGeneration {
                                self.lastSentVolumes[bundleID] = attemptTarget
                            }
                            self.volumeLock.unlock()
                        },
                        onError: onError
                    )
                } else {
                    ticket?.release()
                }
            }
            return
        }

        if #available(macOS 14.2, *), !entry.audioProcessObjectIDs.isEmpty {
            let key = Self.appKey(for: entry)
            volumeLock.lock()
            let generation = (writeGeneration[key] ?? 0) &+ 1
            writeGeneration[key] = generation
            volumeLock.unlock()
            let ticket: ApprovalHoldTicket? = needsApprovalHold(for: entry, targetVolume: clamped)
                ? ApprovalHoldTicket(popover: hostPopover)
                : nil
            ticket?.acquire()
            queue.async { [weak self] in
                guard let self else {
                    ticket?.release()
                    return
                }
                self.applyProcessTapVolumeWithRetry(
                    entry: entry,
                    clamped: clamped,
                    persist: persist,
                    ticket: ticket,
                    generation: generation,
                    isRetry: false,
                    onSuccess: nil,
                    onError: onError
                )
            }
        }
    }

    @available(macOS 14.2, *)
    private func applyProcessTapVolumeWithRetry(
        entry: AudioAppEntry,
        clamped: Float,
        persist: Bool,
        ticket: ApprovalHoldTicket?,
        generation: UInt64,
        isRetry: Bool,
        onSuccess: (() -> Void)?,
        onError: ((String?) -> Void)?
    ) {
        let key = Self.appKey(for: entry)
        func current() -> Bool { isLatestVolumeIntent(key, generation) }
        guard current() else { ticket?.release(); return }
        let outcome = applyProcessTapVolumeSync(entry: entry, clamped: clamped)
        guard current() else { ticket?.release(); return }
        if let err = outcome.error, outcome.attemptedTapCreate, !isRetry, outcome.elapsed > 0.35 {
            queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self else {
                    ticket?.release()
                    DispatchQueue.main.async { onError?(err) }
                    return
                }
                self.applyProcessTapVolumeWithRetry(
                    entry: entry,
                    clamped: clamped,
                    persist: persist,
                    ticket: ticket,
                    generation: generation,
                    isRetry: true,
                    onSuccess: onSuccess,
                    onError: onError
                )
            }
            return
        }
        if outcome.error == nil {
            onSuccess?()
            if persist && rememberVolumes && !entry.bundleID.isEmpty {
                saveVolume(clamped, for: entry.bundleID)
            }
        }
        ticket?.release()
        DispatchQueue.main.async { onError?(outcome.error) }
    }

    @available(macOS 14.2, *)
    private func applyProcessTapVolumeSync(entry: AudioAppEntry, clamped: Float) -> (error: String?, elapsed: TimeInterval, attemptedTapCreate: Bool) {
        let objectIDs = Array(Set(entry.audioProcessObjectIDs)).sorted()
        guard !objectIDs.isEmpty else { return (nil, 0, false) }
        if clamped >= 0.99 {
            self.removeProcessTap(forPID: entry.pid)
            return (nil, 0, false)
        }
        if clamped > 0.02 {
            self.savedPreMuteVolumes[entry.pid] = clamped
        }
        guard let outUID = self.defaultOutputDeviceUID() else {
            return ("No audio output device", 0, false)
        }
        if let existing = self.activeProcessTaps[entry.pid] as? ProcessGainTap {
            if Set(existing.processObjectIDs) == Set(objectIDs) {
                let ok = existing.update(volume: clamped, muted: clamped <= 0.005, outputDeviceUID: outUID)
                return (ok ? nil : "Could not adjust \(entry.name)", 0, false)
            }
            // Process object list changed (tabs/helpers opened or closed) — rebuild using ONLY live objectIDs.
            existing.destroy()
            self.activeProcessTaps.removeValue(forKey: entry.pid)
            let started = CFAbsoluteTimeGetCurrent()
            let created = ProcessGainTap(
                pid: entry.pid,
                processObjectIDs: objectIDs,
                appName: entry.name,
                initialVolume: clamped,
                muted: clamped <= 0.005,
                outputDeviceUID: outUID
            )
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            if let tap = created {
                self.activeProcessTaps[entry.pid] = tap
                self.volumeLock.lock()
                self.verifiedTapPIDs.insert(entry.pid)
                self.volumeLock.unlock()
                self.updateDefaultOutputListenerLocked()
                return (nil, elapsed, true)
            } else {
                self.updateDefaultOutputListenerLocked()
                return ("Allow System Audio Recording in Settings", elapsed, true)
            }
        }
        let started = CFAbsoluteTimeGetCurrent()
        let created = ProcessGainTap(
            pid: entry.pid,
            processObjectIDs: objectIDs,
            appName: entry.name,
            initialVolume: clamped,
            muted: clamped <= 0.005,
            outputDeviceUID: outUID
        )
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        if let tap = created {
            self.activeProcessTaps[entry.pid] = tap
            self.volumeLock.lock()
            self.verifiedTapPIDs.insert(entry.pid)
            self.volumeLock.unlock()
            self.updateDefaultOutputListenerLocked()
            return (nil, elapsed, true)
        } else {
            return ("Allow System Audio Recording in Settings", elapsed, true)
        }
    }

    @discardableResult
    private func drainVolumeUpdates(for bundleID: String) -> (ok: Bool, lastAttemptedTarget: Int?, lastPersist: Bool, lastAttemptedGeneration: UInt64?, elapsed: TimeInterval) {
        var lastAttemptedTarget: Int?
        var lastPersist = true
        var lastAttemptedGeneration: UInt64?
        while true {
            volumeLock.lock()
            guard let pending = pendingVolumes.removeValue(forKey: bundleID) else {
                inFlightWriteKeys.remove(bundleID)
                drainingBundles.remove(bundleID)
                volumeLock.unlock()
                return (true, lastAttemptedTarget, lastPersist, lastAttemptedGeneration, 0)
            }
            let currentGen = writeGeneration[bundleID] ?? 0
            if pending.generation < currentGen {
                volumeLock.unlock()
                continue
            }
            let alreadySent = !inFlightWriteKeys.contains(bundleID) && lastSentVolumes[bundleID] == pending.target
            if alreadySent {
                volumeLock.unlock()
                if pending.persist && rememberVolumes, let spec = Self.scriptableApps[bundleID] {
                    saveVolume(min(1, max(0, Float(pending.target) / spec.maxVal)), for: bundleID)
                }
                continue
            }
            // A timed-out Apple event can still change the application's level.
            // Only a successful, current write can make the cache authoritative.
            lastSentVolumes.removeValue(forKey: bundleID)
            inFlightWriteKeys.insert(bundleID)
            volumeLock.unlock()

            lastPersist = pending.persist
            lastAttemptedTarget = pending.target
            lastAttemptedGeneration = pending.generation
            let started = CFAbsoluteTimeGetCurrent()
            let ok = performScriptableVolumeWrite(bundleID: bundleID, scaled: pending.target)
            let elapsed = CFAbsoluteTimeGetCurrent() - started

            volumeLock.lock()
            let postGen = writeGeneration[bundleID] ?? 0
            let hasNewerPending = pendingVolumes[bundleID] != nil
            let isSuperseded = hasNewerPending || (postGen != pending.generation)
            if isSuperseded {
                if hasNewerPending {
                    // Keep bundleID in inFlightWriteKeys so the superseding target executes even
                    // if its value matches the pre-flight lastSentVolumes cache.
                    volumeLock.unlock()
                    continue
                }
                inFlightWriteKeys.remove(bundleID)
                drainingBundles.remove(bundleID)
                volumeLock.unlock()
                return (true, lastAttemptedTarget, lastPersist, lastAttemptedGeneration, 0)
            }

            inFlightWriteKeys.remove(bundleID)
            if ok {
                lastSentVolumes[bundleID] = pending.target
                volumeLock.unlock()
                if pending.persist && rememberVolumes, let spec = Self.scriptableApps[bundleID] {
                    saveVolume(min(1, max(0, Float(pending.target) / spec.maxVal)), for: bundleID)
                }
            } else {
                drainingBundles.remove(bundleID)
                volumeLock.unlock()
                return (false, lastAttemptedTarget, lastPersist, lastAttemptedGeneration, elapsed)
            }
        }
    }

    @discardableResult
    private func applyScriptableVolume(bundleID: String, scaled: Int) -> Bool {
        guard let spec = Self.scriptableApps[bundleID] else { return false }
        let script: NSAppleScript?
        if let existing = cachedSetterScripts[bundleID] {
            script = existing
        } else {
            let source = """
            on set_vol(v)
                \(Self.stopUnlessRunning(bundleID))
                tell application id "\(bundleID)" to set \(spec.prop) to v
            end set_vol
            """
            let compiled = NSAppleScript(source: source)
            var compileErr: NSDictionary?
            if compiled?.compileAndReturnError(&compileErr) == true {
                cachedSetterScripts[bundleID] = compiled
                script = compiled
            } else {
                script = nil
            }
        }

        if let script {
            let targetSelf = NSAppleEventDescriptor(processIdentifier: ProcessInfo.processInfo.processIdentifier)
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kASAppleScriptSuite),
                eventID: AEEventID(kASSubroutineEvent),
                targetDescriptor: targetSelf,
                returnID: AEReturnID(kAutoGenerateReturnID),
                transactionID: AETransactionID(kAnyTransactionID)
            )
            event.setParam(NSAppleEventDescriptor(string: "set_vol"), forKeyword: AEKeyword(keyASSubroutineName))
            let params = NSAppleEventDescriptor.list()
            params.insert(NSAppleEventDescriptor(int32: Int32(scaled)), at: 1)
            event.setParam(params, forKeyword: AEKeyword(keyDirectObject))
            var execErr: NSDictionary?
            _ = script.executeAppleEvent(event, error: &execErr)
            if execErr == nil {
                volumeLock.lock()
                verifiedScriptableBundles.insert(bundleID)
                volumeLock.unlock()
                return true
            }
        }

        let ok = Self.runScript("\(Self.stopUnlessRunning(bundleID))\ntell application \"\(spec.appName)\" to set \(spec.prop) to \(scaled)")
        if ok {
            volumeLock.lock()
            verifiedScriptableBundles.insert(bundleID)
            volumeLock.unlock()
        }
        return ok
    }

    func toggleAppMute(_ entry: AudioAppEntry, hostPopover: NSPopover? = nil, completion: @escaping (Bool, Float, String?) -> Void) {
        // Order user intents at submission, before any permission wait or retry.
        let key = Self.appKey(for: entry)
        volumeLock.lock()
        let muteGen = (writeGeneration[key] ?? 0) &+ 1
        writeGeneration[key] = muteGen
        pendingVolumes.removeValue(forKey: key)
        lastSentVolumes.removeValue(forKey: key)
        let useTestWriter = scriptableVolumeWriter != nil
        volumeLock.unlock()
        let ticket: ApprovalHoldTicket? = !useTestWriter && needsApprovalHold(for: entry)
            ? ApprovalHoldTicket(popover: hostPopover)
            : nil
        ticket?.acquire()
        queue.async { [weak self] in
            guard let self else {
                ticket?.release()
                return
            }
            self.toggleAppMuteInternal(entry: entry, ticket: ticket, muteGen: muteGen, isRetry: false) { [weak self] muted, volume, error in
                guard let self, self.isLatestVolumeIntent(key, muteGen) else { return }
                completion(muted, volume, error)
            }
        }
    }

    private func isLatestVolumeIntent(_ key: String, _ generation: UInt64) -> Bool {
        volumeLock.lock()
        defer { volumeLock.unlock() }
        return writeGeneration[key] == generation
    }

    private func toggleAppMuteInternal(
        entry: AudioAppEntry,
        ticket: ApprovalHoldTicket?,
        muteGen: UInt64,
        isRetry: Bool,
        completion: @escaping (Bool, Float, String?) -> Void
    ) {
        guard isLatestVolumeIntent(Self.appKey(for: entry), muteGen) else {
            ticket?.release()
            return
        }
        let hasActiveTap = activeProcessTaps[entry.pid] != nil
        if !hasActiveTap, let spec = Self.scriptableApps[entry.bundleID] {
            let restoreVol = savedPreMuteVolumes[entry.pid] ?? 0.75
            if !entry.isMuted && entry.volume > 0.02 {
                savedPreMuteVolumes[entry.pid] = entry.volume
            }
            let nextVol: Float = entry.isMuted ? restoreVol : 0
            let target = Int((nextVol * spec.maxVal).rounded())
            volumeLock.lock()
            guard writeGeneration[entry.bundleID] == muteGen else {
                volumeLock.unlock()
                ticket?.release()
                return
            }
            lastSentVolumes.removeValue(forKey: entry.bundleID)
            inFlightWriteKeys.insert(entry.bundleID)
            volumeLock.unlock()
            let started = CFAbsoluteTimeGetCurrent()
            let ok = performScriptableVolumeWrite(bundleID: entry.bundleID, scaled: target)
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            var stillCurrent = false
            volumeLock.lock()
            if (writeGeneration[entry.bundleID] ?? 0) == muteGen && pendingVolumes[entry.bundleID] == nil {
                stillCurrent = true
                if ok {
                    lastSentVolumes[entry.bundleID] = target
                }
            }
            if !drainingBundles.contains(entry.bundleID) {
                inFlightWriteKeys.remove(entry.bundleID)
            }
            volumeLock.unlock()
            if ok {
                if stillCurrent && rememberVolumes && !entry.bundleID.isEmpty {
                    saveVolume(nextVol, for: entry.bundleID)
                }
                ticket?.release()
                DispatchQueue.main.async { completion(!entry.isMuted, nextVol, nil) }
                return
            }
            if !stillCurrent {
                ticket?.release()
                DispatchQueue.main.async { completion(!entry.isMuted, nextVol, nil) }
                return
            }
            var retryMute = elapsed > 0.35
            #if STUDIO_SELF_TEST
            if testRetryBoundary != nil { retryMute = true }
            #endif
            if !isRetry && retryMute {
                queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self else {
                        ticket?.release()
                        DispatchQueue.main.async { completion(entry.isMuted, entry.volume, "Grant Automation access") }
                        return
                    }
                    #if STUDIO_SELF_TEST
                    defer { self.testRetryFinished?() }
                    self.testRetryBoundary?()
                    #endif
                    self.toggleAppMuteInternal(entry: entry, ticket: ticket, muteGen: muteGen, isRetry: true, completion: completion)
                }
                return
            }
            guard isLatestVolumeIntent(Self.appKey(for: entry), muteGen) else {
                ticket?.release()
                return
            }
            // Fall through to CoreAudio ProcessGainTap if Automation permission isn't granted!
            if entry.audioProcessObjectIDs.isEmpty {
                ticket?.release()
                DispatchQueue.main.async { completion(entry.isMuted, entry.volume, "Grant Automation access") }
                return
            }
        }

        if #available(macOS 14.2, *), !entry.audioProcessObjectIDs.isEmpty {
            let objectIDs = Array(Set(entry.audioProcessObjectIDs)).sorted()
            guard let outUID = defaultOutputDeviceUID() else {
                ticket?.release()
                DispatchQueue.main.async { completion(entry.isMuted, entry.volume, "No audio output device") }
                return
            }
            if entry.isMuted {
                let restored = savedPreMuteVolumes[entry.pid] ?? 1.0
                if restored >= 0.99 {
                    removeProcessTap(forPID: entry.pid)
                    if rememberVolumes && !entry.bundleID.isEmpty {
                        saveVolume(1.0, for: entry.bundleID)
                    }
                    ticket?.release()
                    DispatchQueue.main.async { completion(false, 1.0, nil) }
                } else if let existing = activeProcessTaps[entry.pid] as? ProcessGainTap {
                    if Set(existing.processObjectIDs) == Set(objectIDs) {
                        let ok = existing.update(volume: restored, muted: false, outputDeviceUID: outUID)
                        if ok && rememberVolumes && !entry.bundleID.isEmpty {
                            saveVolume(restored, for: entry.bundleID)
                        }
                        ticket?.release()
                        DispatchQueue.main.async { completion(!ok, ok ? restored : 0, ok ? nil : "Could not unmute") }
                    } else {
                        existing.destroy()
                        activeProcessTaps.removeValue(forKey: entry.pid)
                        let started = CFAbsoluteTimeGetCurrent()
                        let created = ProcessGainTap(
                            pid: entry.pid,
                            processObjectIDs: objectIDs,
                            appName: entry.name,
                            initialVolume: restored,
                            muted: false,
                            outputDeviceUID: outUID
                        )
                        let elapsed = CFAbsoluteTimeGetCurrent() - started
                        if let tap = created {
                            activeProcessTaps[entry.pid] = tap
                            volumeLock.lock()
                            verifiedTapPIDs.insert(entry.pid)
                            volumeLock.unlock()
                            updateDefaultOutputListenerLocked()
                            if rememberVolumes && !entry.bundleID.isEmpty {
                                saveVolume(restored, for: entry.bundleID)
                            }
                            ticket?.release()
                            DispatchQueue.main.async { completion(false, restored, nil) }
                        } else if !isRetry && elapsed > 0.35 {
                            queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                                guard let self else {
                                    ticket?.release()
                                    DispatchQueue.main.async { completion(true, 0, "Allow System Audio Recording in Settings") }
                                    return
                                }
                                self.toggleAppMuteInternal(entry: entry, ticket: ticket, muteGen: muteGen, isRetry: true, completion: completion)
                            }
                        } else {
                            updateDefaultOutputListenerLocked()
                            ticket?.release()
                            DispatchQueue.main.async { completion(true, 0, "Allow System Audio Recording in Settings") }
                        }
                    }
                } else {
                    if rememberVolumes && !entry.bundleID.isEmpty {
                        saveVolume(1.0, for: entry.bundleID)
                    }
                    ticket?.release()
                    DispatchQueue.main.async { completion(false, 1.0, nil) }
                }
                return
            } else {
                if entry.volume > 0.02 { savedPreMuteVolumes[entry.pid] = entry.volume }
                if let existing = activeProcessTaps[entry.pid] as? ProcessGainTap {
                    if Set(existing.processObjectIDs) == Set(objectIDs) {
                        let ok = existing.update(volume: 0, muted: true, outputDeviceUID: outUID)
                        if ok && rememberVolumes && !entry.bundleID.isEmpty {
                            saveVolume(0.0, for: entry.bundleID)
                        }
                        ticket?.release()
                        DispatchQueue.main.async { completion(ok, ok ? 0 : entry.volume, ok ? nil : "Could not mute") }
                        return
                    }
                    existing.destroy()
                    activeProcessTaps.removeValue(forKey: entry.pid)
                    let started = CFAbsoluteTimeGetCurrent()
                    let created = ProcessGainTap(
                        pid: entry.pid,
                        processObjectIDs: objectIDs,
                        appName: entry.name,
                        initialVolume: 0,
                        muted: true,
                        outputDeviceUID: outUID
                    )
                    let elapsed = CFAbsoluteTimeGetCurrent() - started
                    if let tap = created {
                        activeProcessTaps[entry.pid] = tap
                        volumeLock.lock()
                        verifiedTapPIDs.insert(entry.pid)
                        volumeLock.unlock()
                        updateDefaultOutputListenerLocked()
                        if rememberVolumes && !entry.bundleID.isEmpty {
                            saveVolume(0.0, for: entry.bundleID)
                        }
                        ticket?.release()
                        DispatchQueue.main.async { completion(true, 0, nil) }
                    } else if !isRetry && elapsed > 0.35 {
                        queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                            guard let self else {
                                ticket?.release()
                                DispatchQueue.main.async { completion(false, entry.volume, "Allow System Audio Recording in Settings") }
                                return
                            }
                            self.toggleAppMuteInternal(entry: entry, ticket: ticket, muteGen: muteGen, isRetry: true, completion: completion)
                        }
                    } else {
                        updateDefaultOutputListenerLocked()
                        ticket?.release()
                        DispatchQueue.main.async { completion(false, entry.volume, "Allow System Audio Recording in Settings") }
                    }
                    return
                }
                let started = CFAbsoluteTimeGetCurrent()
                let created = ProcessGainTap(
                    pid: entry.pid,
                    processObjectIDs: objectIDs,
                    appName: entry.name,
                    initialVolume: 0,
                    muted: true,
                    outputDeviceUID: outUID
                )
                let elapsed = CFAbsoluteTimeGetCurrent() - started
                if let tap = created {
                    activeProcessTaps[entry.pid] = tap
                    volumeLock.lock()
                    verifiedTapPIDs.insert(entry.pid)
                    volumeLock.unlock()
                    updateDefaultOutputListenerLocked()
                    if rememberVolumes && !entry.bundleID.isEmpty {
                        saveVolume(0.0, for: entry.bundleID)
                    }
                    ticket?.release()
                    DispatchQueue.main.async { completion(true, 0, nil) }
                } else if !isRetry && elapsed > 0.35 {
                    queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        guard let self else {
                            ticket?.release()
                            DispatchQueue.main.async { completion(false, entry.volume, "Allow System Audio Recording in Settings") }
                            return
                        }
                        self.toggleAppMuteInternal(entry: entry, ticket: ticket, muteGen: muteGen, isRetry: true, completion: completion)
                    }
                } else {
                    ticket?.release()
                    DispatchQueue.main.async { completion(false, entry.volume, "Allow System Audio Recording in Settings") }
                }
                return
            }
        }

        ticket?.release()
        DispatchQueue.main.async { completion(false, entry.volume, "Requires macOS 14.2+") }
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard ret == size else { return nil }
        let ppid = pid_t(info.pbi_ppid)
        return ppid > 1 && ppid != pid ? ppid : nil
    }

    private static func resolveOwnerApp(
        pid: pid_t,
        audioBundleID: String?,
        runningByPID: [pid_t: NSRunningApplication],
        runningByBundleID: [String: NSRunningApplication],
        regularAppsByBundleID: [(bundleID: String, app: NSRunningApplication)]
    ) -> NSRunningApplication? {
        if let direct = runningByPID[pid], direct.activationPolicy == .regular {
            return direct
        }

        // Walk parent PID chain to resolve browser/Electron helpers (e.g. Chrome Helper, FirefoxCP, Discord Helper, Arc Helper).
        var visited = Set<pid_t>([pid])
        var current = pid
        var fallbackAccessory: NSRunningApplication?
        if let direct = runningByPID[pid], direct.activationPolicy != .prohibited {
            fallbackAccessory = direct
        }
        for _ in 0..<8 {
            guard let ppid = parentPID(of: current), !visited.contains(ppid) else { break }
            visited.insert(ppid)
            if let parentApp = runningByPID[ppid] {
                if parentApp.activationPolicy == .regular {
                    return parentApp
                }
                if fallbackAccessory == nil && parentApp.activationPolicy != .prohibited {
                    fallbackAccessory = parentApp
                }
            }
            current = ppid
        }

        // Match via CoreAudio process bundle ID (exact or helper-prefix match like "com.google.Chrome.helper").
        if let bid = audioBundleID, !bid.isEmpty {
            if let exact = runningByBundleID[bid], exact.activationPolicy == .regular {
                return exact
            }
            for candidate in regularAppsByBundleID where bid.hasPrefix(candidate.bundleID + ".") {
                return candidate.app
            }
            if let exact = runningByBundleID[bid], exact.activationPolicy != .prohibited {
                return exact
            }
        }

        return fallbackAccessory
    }

    @available(macOS 14.2, *)
    private func coreAudioProcessObjects() -> [(pid: pid_t, objectID: AudioObjectID, bundleID: String?, isRunningOutput: Bool)] {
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

        var result: [(pid_t, AudioObjectID, String?, Bool)] = []
        for objID in ids {
            var pid: pid_t = 0
            var pSize = UInt32(MemoryLayout<pid_t>.size)
            var pAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(objID, &pAddr, 0, nil, &pSize, &pid) == noErr, pid > 0 else { continue }

            var bundleID: String?
            var bAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectHasProperty(objID, &bAddr) {
                var cfRef: Unmanaged<CFString>?
                var bSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
                if AudioObjectGetPropertyData(objID, &bAddr, 0, nil, &bSize, &cfRef) == noErr,
                   let cf = cfRef?.takeRetainedValue() {
                    let str = cf as String
                    if !str.isEmpty { bundleID = str }
                }
            }

            var runningOut: UInt32 = 0
            var rSize = UInt32(MemoryLayout<UInt32>.size)
            var rAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(objID, &rAddr, 0, nil, &rSize, &runningOut)
            result.append((pid, objID, bundleID, runningOut != 0))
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

    private func defaultOutputDeviceUID() -> String? {
        guard let dev = defaultOutputDeviceID() else { return nil }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &ref) == noErr,
              let cf = ref?.takeRetainedValue() else { return nil }
        return cf as String
    }

    func defaultOutputDeviceName() -> String? {
        guard let dev = defaultOutputDeviceID() else { return nil }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &ref) == noErr,
              let cf = ref?.takeRetainedValue() else { return nil }
        return cf as String
    }

    private func readScriptableVolume(bundleID: String) -> Float? {
        guard let spec = Self.scriptableApps[bundleID] else { return nil }
        let script: NSAppleScript?
        if let existing = cachedGetterScripts[bundleID] {
            script = existing
        } else {
            let compiled = NSAppleScript(source: "\(Self.stopUnlessRunning(bundleID))\ntell application id \"\(bundleID)\" to return \(spec.prop)")
            var err: NSDictionary?
            if compiled?.compileAndReturnError(&err) == true {
                cachedGetterScripts[bundleID] = compiled
                script = compiled
            } else {
                script = nil
            }
        }
        if let script {
            var execErr: NSDictionary?
            let desc = script.executeAndReturnError(&execErr)
            if execErr == nil {
                let val = Float(desc.int32Value)
                volumeLock.lock()
                if !inFlightWriteKeys.contains(bundleID) && pendingVolumes[bundleID] == nil {
                    lastSentVolumes[bundleID] = Int(val.rounded())
                }
                volumeLock.unlock()
                return min(1, max(0, val / spec.maxVal))
            }
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", Self.stopUnlessRunning(bundleID), "-e", "tell application \"\(spec.appName)\" to return \(spec.prop)"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            try? pipe.fileHandleForWriting.close()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               let val = Float(str) {
                return min(1, max(0, val / spec.maxVal))
            }
        } catch {}
        return nil
    }

    /// "tell application" opens a player that has been quit, so each script asks first. -600 is macOS's "not running".
    private static func stopUnlessRunning(_ bundleID: String) -> String {
        "if application id \"\(bundleID)\" is not running then error number -600"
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
    private var output = (volume: Float(0.5), muted: false)
    private var volumeTimer: Timer?
    private var activeObserver: NSObjectProtocol?

    /// Follows the Mac's volume once a second, and only while the notch is open.
    private func followVolume() {
        readVolume()
        guard volumeTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, BrimActivityGate.shared.shouldPoll() else {
                timer.invalidate()
                self?.volumeTimer = nil
                return
            }
            self.readVolume()
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        volumeTimer = timer
    }

    private func readVolume() {
        let now = AppAudioMixerEngine.shared.masterVolume()
        guard now.volume != output.volume || now.muted != output.muted else { return }
        output = now
        noteReadoutChanged()
    }

    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.symbol = output.muted || output.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
        let percent = Int((output.volume * 100).rounded())
        readout.kind = .gauge(value: output.muted ? "0" : "\(percent)", progress: output.muted ? 0 : Double(output.volume))
        readout.detail = output.muted ? "Muted. Click for each app" : "\(percent)%. Click for each app"
        return readout
    }

    private var popover: NSPopover?
    private var discoverGeneration: UInt64 = 0

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = powerWidgetAttributedTitle("Mixer")
        image = powerWidgetSymbol("slider.horizontal.3", description: "App Mixer", size: 14)
        view.toolTip = "App Mixer. Set the volume of each app, or mute just one."
        view.setAccessibilityLabel("App Mixer")
        activeObserver = NotificationCenter.default.addObserver(
            forName: BrimActivityGate.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.followVolume() }
        readVolume()

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        volumeTimer?.invalidate()
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        discoverGeneration &+= 1
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
    }

    private func togglePopover() {
        discoverGeneration &+= 1
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil, (view.window as? StudioSimulator)?.isNotchOpen != false else { return }

        let generation = discoverGeneration
        let master = AppAudioMixerEngine.shared.masterVolume()
        var initialError: String?
        NotchPopoverRegistry.shared.beginPendingPopover()
        AppAudioMixerEngine.shared.discoverAudioApps(
            onError: { err in
                initialError = err
            },
            completion: { [weak self] apps in
                defer { NotchPopoverRegistry.shared.endPendingPopover() }
                guard let self,
                      generation == self.discoverGeneration,
                      self.view.window != nil,
                      (self.view.window as? StudioSimulator)?.isNotchOpen != false else { return }
                if let existing = self.popover {
                    NotchPopoverRegistry.shared.unregister(existing)
                    existing.delegate = nil
                    existing.close()
                    self.popover = nil
                }
                let vc = NotchAppVolumePopoverViewController(master: master, apps: apps, initialNote: initialError)
                let pop = NotchPopover()
                NotchPopoverStyle.dress(pop)
                pop.behavior = .transient
                pop.delegate = self
                pop.appearance = NSAppearance(named: .darkAqua)
                pop.contentViewController = vc
                vc.hostPopover = pop
                self.popover = pop
                pop.show(relativeTo: self.view.bounds, of: self.view, preferredEdge: .minY)
                NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
            }
        )
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popover = nil
            }
        }
    }
}

final class NotchAppVolumePopoverViewController: NSViewController {
    private static let popoverWidth: CGFloat = NotchPopoverStyle.standardWidth
    private static var appRowHeight: CGFloat { NotchPopoverStyle.sliderLine(34) }
    private static var appRowSpacing: CGFloat { NotchPopoverStyle.rowGap(4) }
    /// The route line above the master slider.
    /// On glass the Master row stands 12 points under the device line.
    private static var masterHeight: CGFloat { 58 }
    private static let maxAppsScrollHeight: CGFloat = min(NotchPopoverStyle.maxScrollableListHeight, 272)

    private var showMore: NotchShowMore!
    private var appsHeightConstraint: NSLayoutConstraint!
    private var appsNaturalHeight: CGFloat = 0
    weak var hostPopover: NSPopover?
    private let master: (volume: Float, muted: Bool)
    private var apps: [AudioAppEntry]
    private var masterMuted: Bool
    private let initialNote: String?
    private let masterSlider = FirstMouseSlider.make(value: 0.5)
    private let masterMuteBtn = FirstMouseButton(title: "", target: nil, action: nil)
    private let masterPercentLabel = NSTextField(labelWithString: "50%")
    private let noteButton = FirstMouseButton(title: "", target: nil, action: nil)
    private let routeLabel = NSTextField(labelWithString: "")
    private var duckButton: FirstMouseButton?
    private var sceneMenuButton: FirstMouseButton?
    private var activeSceneTag: String?
    private var outputRouteListener: AudioObjectPropertyListenerBlock?
    private var isPermissionsNote = false
    private let rememberCheckbox = NotchPopoverStyle.checkbox("Remember levels")
    private var appSliders: [Int: FirstMouseSlider] = [:]
    private var appMuteButtons: [Int: FirstMouseButton] = [:]

    init(master: (volume: Float, muted: Bool), apps: [AudioAppEntry], initialNote: String? = nil) {
        self.master = master
        self.masterMuted = master.muted
        self.apps = apps
        self.initialNote = initialNote
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeOutputRouteListener()
    }

    private func installOutputRouteListener() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                self?.refreshOutputRouteLabel()
            }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block) == noErr {
            outputRouteListener = block
        }
    }

    private func removeOutputRouteListener() {
        if let block = outputRouteListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
            outputRouteListener = nil
        }
    }

    private func refreshOutputRouteLabel() {
        let name = AppAudioMixerEngine.shared.defaultOutputDeviceName() ?? "Default Output"
        routeLabel.stringValue = name
        routeLabel.toolTip = "Active output device: \(name)"
    }

    private func updateMasterPercentLabel() {
        let pct = masterMuted ? 0 : Int((masterSlider.doubleValue * 100.0).rounded())
        masterPercentLabel.stringValue = "\(pct)%"
        masterPercentLabel.textColor = masterMuted ? NotchPopoverStyle.mutedHintText : NotchPopoverStyle.secondaryText
    }

    private func refreshSceneMenuButton() {
        guard let btn = sceneMenuButton else { return }
        let title = activeSceneTag.map { "Scene: \($0)" } ?? "Scene"
        btn.title = title
        NotchPopoverStyle.styleActionButton(btn, style: .compact, active: activeSceneTag != nil)
    }

    override func loadView() {
        let width: CGFloat = Self.popoverWidth
        let inset: CGFloat = NotchPopoverStyle.contentInset
        let sectionSpacing: CGFloat = NotchPopoverStyle.sectionSpacing
        let controlsRowHeight: CGFloat = 24
        appsNaturalHeight = apps.isEmpty
            ? 84
            : CGFloat(apps.count) * Self.appRowHeight + CGFloat(max(0, apps.count - 1)) * Self.appRowSpacing

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 320))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        noteButton.bezelStyle = .inline
        noteButton.isBordered = false
        noteButton.alignment = .right
        noteButton.target = self
        noteButton.action = #selector(handleNoteClick)
        noteButton.translatesAutoresizingMaskIntoConstraints = false
        setNote(initialNote)

        let header = NotchPopoverStyle.makeHeader(
            title: "App Mixer",
            trailingViews: [noteButton],
            showsDivider: true
        )
        root.addSubview(header)

        // Active output summary + Master volume card (controlRadius = 8)
        let masterCard = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.controlRadius)

        let routeIcon = NSImageView()
        if let sym = NSImage(systemSymbolName: "speaker.wave.2", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
            let styled = sym.withSymbolConfiguration(cfg) ?? sym
            styled.isTemplate = true
            routeIcon.image = styled
        }
        routeIcon.contentTintColor = NotchPopoverStyle.secondaryText
        routeIcon.translatesAutoresizingMaskIntoConstraints = false

        routeLabel.font = NotchPopoverStyle.secondaryFont
        routeLabel.textColor = NotchPopoverStyle.secondaryText
        routeLabel.lineBreakMode = .byTruncatingTail
        routeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        routeLabel.translatesAutoresizingMaskIntoConstraints = false
        refreshOutputRouteLabel()
        installOutputRouteListener()

        masterPercentLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: NotchPopoverStyle.weight(.medium))
        if NotchGlass.isOn { masterPercentLabel.textColor = NotchPopoverStyle.secondaryText }
        masterPercentLabel.alignment = .right
        masterPercentLabel.setContentHuggingPriority(.required, for: .horizontal)
        masterPercentLabel.translatesAutoresizingMaskIntoConstraints = false

        let masterLabel = NSTextField(labelWithString: "Master")
        masterLabel.font = NotchPopoverStyle.bodyMediumFont
        masterLabel.textColor = NotchPopoverStyle.primaryText
        masterLabel.translatesAutoresizingMaskIntoConstraints = false

        masterSlider.doubleValue = Double(master.volume)
        masterSlider.isContinuous = true
        masterSlider.target = self
        masterSlider.action = #selector(masterSliderChanged)
        masterSlider.translatesAutoresizingMaskIntoConstraints = false
        updateMasterPercentLabel()

        masterMuteBtn.bezelStyle = .inline
        masterMuteBtn.isBordered = false
        masterMuteBtn.target = self
        masterMuteBtn.action = #selector(toggleMasterMute)
        masterMuteBtn.translatesAutoresizingMaskIntoConstraints = false
        updateMasterMuteIcon()

        masterCard.addSubview(routeIcon)
        masterCard.addSubview(routeLabel)
        masterCard.addSubview(masterPercentLabel)
        masterCard.addSubview(masterLabel)
        masterCard.addSubview(masterSlider)
        masterCard.addSubview(masterMuteBtn)
        root.addSubview(masterCard)

        // Consolidated Scene menu + Lower others
        let controlsRow = NSStackView()
        controlsRow.orientation = .horizontal
        controlsRow.alignment = .centerY
        controlsRow.spacing = 6
        controlsRow.translatesAutoresizingMaskIntoConstraints = false

        let sceneBtn = NotchPopoverStyle.makeActionButton(
            title: "Scene",
            symbolName: "slider.horizontal.below.rectangle",
            style: .compact,
            target: self,
            action: #selector(showSceneMenu(_:))
        )
        sceneBtn.heightAnchor.constraint(equalToConstant: controlsRowHeight).isActive = true
        sceneBtn.toolTip = "Apply an audio scene or reset levels"
        sceneMenuButton = sceneBtn
        refreshSceneMenuButton()
        controlsRow.addArrangedSubview(sceneBtn)

        let duckActive = AppAudioMixerEngine.shared.isDucked
        let duckBtn = NotchPopoverStyle.makeActionButton(
            title: duckActive ? "Restore Levels" : "Lower All",
            symbolName: "speaker.wave.1",
            style: .compact,
            target: self,
            action: #selector(toggleDuck)
        )
        NotchPopoverStyle.styleActionButton(duckBtn, style: .compact, active: duckActive)
        duckBtn.heightAnchor.constraint(equalToConstant: controlsRowHeight).isActive = true
        duckBtn.toolTip = "Temporarily halve all non-muted app volumes without altering remembered levels"
        duckButton = duckBtn
        controlsRow.addArrangedSubview(duckBtn)

        let controlsSpacer = NSView()
        controlsSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        controlsRow.addArrangedSubview(controlsSpacer)

        let appCountLabel = NSTextField(labelWithString: apps.isEmpty ? "No apps" : "\(apps.count) app\(apps.count == 1 ? "" : "s")")
        appCountLabel.font = NotchPopoverStyle.secondaryFont
        appCountLabel.textColor = NotchPopoverStyle.mutedHintText
        controlsRow.addArrangedSubview(appCountLabel)

        let listDivider = NotchPopoverStyle.makeDivider()
        root.addSubview(listDivider)

        // Scrollable, height-bounded per-app list
        let scrollView = NotchFadingScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let innerWidth = width - inset * 2
        let docView = PowerFlippedDocumentView(frame: NSRect(x: 0, y: 0, width: innerWidth, height: appsNaturalHeight))
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.appRowSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stack)
        scrollView.documentView = docView
        root.addSubview(scrollView)

        rememberCheckbox.state = AppAudioMixerEngine.shared.rememberVolumes ? .on : .off
        rememberCheckbox.target = self
        rememberCheckbox.action = #selector(toggleRememberVolumes(_:))
        rememberCheckbox.controlSize = .small
        rememberCheckbox.attributedTitle = NotchPopoverStyle.checkboxWords("Remember levels")
        rememberCheckbox.toolTip = "Save per-app volume sliders and auto-apply them when opening the mixer"
        rememberCheckbox.translatesAutoresizingMaskIntoConstraints = false

        // Scenes, lowering everything and remembering are the rare jobs.
        let more = NSStackView(views: [controlsRow, rememberCheckbox])
        more.orientation = .vertical
        more.alignment = .leading
        more.spacing = sectionSpacing
        // On glass the switch, 24 high, sits in the middle of a row of its own.
        if NotchGlass.isOn { (more.spacing, more.edgeInsets.bottom) = (3, 3) }
        // On glass both start and end where the words above them do.
        more.edgeInsets.left = NotchPopoverStyle.bareInset
        more.edgeInsets.right = NotchPopoverStyle.bareInset
        controlsRow.widthAnchor.constraint(equalTo: more.widthAnchor, constant: -2 * NotchPopoverStyle.bareInset).isActive = true
        if NotchGlass.isOn { rememberCheckbox.widthAnchor.constraint(equalTo: controlsRow.widthAnchor).isActive = true }
        controlsRow.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.line(controlsRowHeight)).isActive = true
        // Anything lowered or a scene in use has to be seen, with its way back.
        showMore = NotchShowMore(key: "appMixer", content: more, needsAttention: duckActive || activeSceneTag != nil) { [weak self] in
            self?.moreSummary() ?? ""
        }
        showMore.onToggle = { [weak self] in self?.fit() }
        root.addSubview(showMore)

        appsHeightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            masterCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: sectionSpacing),
            masterCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            masterCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            masterCard.heightAnchor.constraint(equalToConstant: Self.masterHeight),

            routeIcon.topAnchor.constraint(equalTo: masterCard.topAnchor, constant: NotchGlass.isOn ? 4 : 8),
            routeIcon.leadingAnchor.constraint(equalTo: masterCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            routeIcon.widthAnchor.constraint(equalToConstant: 12),
            routeIcon.heightAnchor.constraint(equalToConstant: 12),

            routeLabel.leadingAnchor.constraint(equalTo: routeIcon.trailingAnchor, constant: 5),
            routeLabel.centerYAnchor.constraint(equalTo: routeIcon.centerYAnchor),
            routeLabel.trailingAnchor.constraint(lessThanOrEqualTo: masterPercentLabel.leadingAnchor, constant: -8),

            masterPercentLabel.trailingAnchor.constraint(equalTo: masterCard.trailingAnchor, constant: -NotchPopoverStyle.rowPad(10)),
            masterPercentLabel.centerYAnchor.constraint(equalTo: routeIcon.centerYAnchor),

            masterLabel.leadingAnchor.constraint(equalTo: masterCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            masterLabel.bottomAnchor.constraint(equalTo: masterCard.bottomAnchor, constant: -9),
            masterLabel.widthAnchor.constraint(equalToConstant: 48),

            masterSlider.leadingAnchor.constraint(equalTo: masterLabel.trailingAnchor, constant: 6),
            masterSlider.trailingAnchor.constraint(equalTo: masterMuteBtn.leadingAnchor, constant: -8),
            masterSlider.centerYAnchor.constraint(equalTo: masterLabel.centerYAnchor),

            masterMuteBtn.trailingAnchor.constraint(equalTo: masterCard.trailingAnchor, constant: NotchGlass.isOn ? -4 : -8),
            masterMuteBtn.centerYAnchor.constraint(equalTo: masterLabel.centerYAnchor),
            masterMuteBtn.widthAnchor.constraint(equalToConstant: 24),
            masterMuteBtn.heightAnchor.constraint(equalToConstant: 24),

            // Glass shows no line here, so the space alone parts the two.
            listDivider.topAnchor.constraint(equalTo: masterCard.bottomAnchor, constant: sectionSpacing),
            listDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            listDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            scrollView.topAnchor.constraint(equalTo: listDivider.bottomAnchor, constant: sectionSpacing),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            appsHeightConstraint,

            stack.topAnchor.constraint(equalTo: docView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),

            showMore.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: sectionSpacing),
            showMore.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            showMore.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
        ])

        if apps.isEmpty {
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: "speaker.slash",
                title: "No active audio apps",
                subtitle: "Apps playing sound will appear here."
            )
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            wrapper.heightAnchor.constraint(equalToConstant: 84).isActive = true
            wrapper.addSubview(empty)
            NSLayoutConstraint.activate([
                empty.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                empty.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
            ])
            stack.addArrangedSubview(wrapper)
            wrapper.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        } else {
            for (idx, app) in apps.enumerated() {
                let row = makeAppRow(app: app, index: idx)
                stack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        view = root
        fit()
    }

    private func moreSummary() -> String {
        var parts: [String] = []
        if AppAudioMixerEngine.shared.isDucked { parts.append("Lowered") }
        if let activeSceneTag { parts.append("Scene: \(activeSceneTag)") }
        if rememberCheckbox.state == .on { parts.append("Remembering levels") }
        return parts.joined(separator: " · ")
    }

    private func fit() {
        let section = NotchPopoverStyle.sectionSpacing
        // Header, master card, divider, list, Show More, each with a gap.
        let chrome = NotchPopoverStyle.headerHeight + section + Self.masterHeight + section + 0.5 + section
            + section + showMore.height + (NotchGlass.isOn ? NotchPopoverStyle.contentInset : section)
        let listHeight = NotchPopoverStyle.listHeightLimit(min(appsNaturalHeight, Self.maxAppsScrollHeight), chrome: chrome)
        appsHeightConstraint.constant = min(appsNaturalHeight, listHeight)
        NotchPopoverStyle.resize(self, popover: hostPopover,
                                 to: NSSize(width: Self.popoverWidth, height: ceil(chrome + appsHeightConstraint.constant)))
    }

    /// The word, or on glass a speaker that says the same.
    private func styleMute(_ button: NSButton, muted: Bool, app: String) {
        let word = muted ? "Muted" : "Mute"
        appSliders[button.tag]?.quiet = muted
        button.title = word
        NotchPopoverStyle.styleActionButton(button, style: .compact, active: false)
        if NotchGlass.isOn {
            button.title = ""
            button.image = NSImage(systemSymbolName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", accessibilityDescription: word)?
                .withSymbolConfiguration(.init(pointSize: 11.5, weight: .medium))
            button.imagePosition = .imageOnly
            (button as? FirstMouseButton)?.horizontalPadding = 0
            button.toolTip = muted ? "Unmute \(app)" : "Mute \(app)"
            button.setAccessibilityLabel(word)
        } else if muted {
            button.contentTintColor = NotchPopoverStyle.destructiveTint
            button.attributedTitle = NSAttributedString(
                string: word,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: NotchPopoverStyle.destructiveTint,
                ]
            )
        }
    }

    private func applyVolumeToRow(index idx: Int, volume val: Float, persist: Bool = true) {
        guard apps.indices.contains(idx) else { return }
        let clamped = min(1, max(0, val))
        apps[idx].volume = clamped
        let nowMuted = clamped <= 0.005
        apps[idx].isMuted = nowMuted
        appSliders[idx]?.doubleValue = Double(clamped)
        if let btn = appMuteButtons[idx] {
            styleMute(btn, muted: nowMuted, app: apps[idx].name)
        }
        AppAudioMixerEngine.shared.setAppVolume(apps[idx], volume: clamped, persist: persist, hostPopover: hostPopover) { [weak self] errMsg in
            self?.setNote(errMsg)
        }
    }

    @objc private func showSceneMenu(_ sender: NSButton) {
        let menu = NSMenu(title: "Audio Scene")
        for scene in ["Calls", "Focus"] {
            let item = NSMenuItem(title: scene, action: #selector(handleSceneMenuItem(_:)), keyEquivalent: "")
            item.representedObject = scene
            item.target = self
            item.state = (activeSceneTag == scene) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let resetItem = NSMenuItem(title: "Reset Levels", action: #selector(handleSceneMenuItem(_:)), keyEquivalent: "")
        resetItem.representedObject = "Reset"
        resetItem.target = self
        menu.addItem(resetItem)
        let origin = NSPoint(x: 0, y: sender.bounds.maxY + 4)
        menu.popUp(positioning: nil, at: origin, in: sender)
    }

    @objc private func handleSceneMenuItem(_ sender: NSMenuItem) {
        guard let scene = sender.representedObject as? String else { return }
        applyScene(scene)
    }

    private func refreshDuckButton() {
        guard let duckButton else { return }
        let active = AppAudioMixerEngine.shared.isDucked
        duckButton.title = active ? "Restore Levels" : "Lower All"
        NotchPopoverStyle.styleActionButton(duckButton, style: .compact, active: active)
        showMore.refresh()
    }

    private func applyScene(_ scene: String) {
        activeSceneTag = scene == "Reset" ? nil : scene
        refreshSceneMenuButton()
        showMore.refresh()
        let wasDucked = AppAudioMixerEngine.shared.isDucked
        let handled = AppAudioMixerEngine.shared.applyScene(scene, apps: apps) { [weak self] idx, volume, persist in
            self?.applyVolumeToRow(index: idx, volume: volume, persist: persist)
        }
        guard handled else { return }
        if wasDucked {
            refreshDuckButton()
        }
        switch scene {
        case "Calls":
            setNote("Scene: Calls")
        case "Focus":
            setNote("Scene: Focus")
        case "Reset":
            setNote("Levels reset")
        default:
            break
        }
    }

    @objc private func toggleDuck() {
        let engine = AppAudioMixerEngine.shared
        if !engine.isDucked {
            var saved: [String: Float] = [:]
            for idx in apps.indices {
                let app = apps[idx]
                if !app.isMuted && app.volume > 0.02 {
                    saved[AppAudioMixerEngine.appKey(for: app)] = app.volume
                }
            }
            engine.setDuckState(active: true, preDuckVolumes: saved)
            refreshDuckButton()
            for idx in apps.indices {
                let app = apps[idx]
                if saved[AppAudioMixerEngine.appKey(for: app)] != nil {
                    applyVolumeToRow(index: idx, volume: min(app.volume, max(0.01, app.volume * 0.5)), persist: false)
                }
            }
            setNote("Levels lowered")
        } else {
            let saved = engine.preDuckVolumes
            engine.clearDuckState()
            refreshDuckButton()
            for idx in apps.indices {
                if let previous = saved[AppAudioMixerEngine.appKey(for: apps[idx])] {
                    applyVolumeToRow(index: idx, volume: previous, persist: false)
                }
            }
            setNote(nil)
        }
    }

    private func makeAppRow(app: AudioAppEntry, index: Int) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true
        row.layer?.cornerRadius = NotchPopoverStyle.controlRadius
        row.layer?.cornerCurve = .continuous
        row.layer?.backgroundColor = NotchPopoverStyle.surfaceFill.cgColor
        row.heightAnchor.constraint(equalToConstant: Self.appRowHeight).isActive = true

        let iconView = NSImageView()
        iconView.image = app.icon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: app.name)
        label.font = NotchPopoverStyle.bodyMediumFont
        label.textColor = NotchPopoverStyle.primaryText
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        let muteBtn = NotchPopoverStyle.makeActionButton(
            title: "Mute",
            style: .compact,
            target: self,
            action: #selector(handleAppMute(_:))
        )
        muteBtn.tag = index
        styleMute(muteBtn, muted: app.isMuted, app: app.name)
        muteBtn.horizontalPadding = NotchGlass.isOn ? 0 : 6
        muteBtn.buttonHeight = NotchPopoverStyle.compactButtonHeight
        appMuteButtons[index] = muteBtn

        row.addSubview(iconView)
        row.addSubview(label)
        row.addSubview(muteBtn)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.widthAnchor.constraint(equalToConstant: 88),

            muteBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -NotchPopoverStyle.rowPad(6)),
            muteBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            muteBtn.widthAnchor.constraint(equalToConstant: NotchGlass.isOn ? 28 : 50),
        ])

        if app.supportsVolumeSlider {
            let slider = FirstMouseSlider.make(value: Double(app.volume), target: self, action: #selector(handleAppSlider(_:)))
            slider.isContinuous = true
            slider.tag = index
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.quiet = app.isMuted
            appSliders[index] = slider
            row.addSubview(slider)
            NSLayoutConstraint.activate([
                slider.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
                slider.trailingAnchor.constraint(equalTo: muteBtn.leadingAnchor, constant: -8),
                slider.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])
        } else {
            let pill = PowerCapsuleView()
            pill.wantsLayer = true
            let tint = app.isMuted ? NotchPopoverStyle.destructiveTint : NotchPopoverStyle.accent
            pill.layer?.backgroundColor = tint.withAlphaComponent(NotchGlass.isOn ? 0 : 0.16).cgColor
            pill.translatesAutoresizingMaskIntoConstraints = false

            let playing = NSTextField(labelWithString: app.isMuted ? "Silenced" : "Playing")
            playing.font = NSFont.systemFont(ofSize: 10.5, weight: NotchPopoverStyle.weight(.medium))
            playing.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : tint
            playing.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(playing)
            row.addSubview(pill)
            NSLayoutConstraint.activate([
                pill.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
                pill.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                playing.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 7),
                playing.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -7),
                playing.topAnchor.constraint(equalTo: pill.topAnchor, constant: 2),
                playing.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -2),
            ])
        }

        return row
    }

    private func updateMasterMuteIcon() {
        masterMuteBtn.image = powerWidgetSymbol(
            masterMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            description: masterMuted ? "Unmute" : "Mute",
            size: 13,
            color: masterMuted ? NotchPopoverStyle.destructiveTint : NotchPopoverStyle.accent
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
        updateMasterPercentLabel()
    }

    @objc private func toggleMasterMute() {
        masterMuted.toggle()
        AppAudioMixerEngine.shared.setMasterMuted(masterMuted)
        updateMasterMuteIcon()
        updateMasterPercentLabel()
    }

    private func setNote(_ message: String?) {
        let text = message ?? ""
        guard !text.isEmpty else {
            isPermissionsNote = false
            noteButton.attributedTitle = NSAttributedString(string: "")
            noteButton.isEnabled = false
            noteButton.toolTip = nil
            return
        }
        let isPerm = text.localizedCaseInsensitiveContains("System Audio Recording")
            || text.localizedCaseInsensitiveContains("Allow System Audio")
        isPermissionsNote = isPerm
        if isPerm {
            let display = "Allow System Audio ↗"
            noteButton.attributedTitle = NSAttributedString(
                string: display,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: NotchPopoverStyle.weight(.semibold, glass: .medium)),
                    .foregroundColor: NotchGlass.isOn ? NotchPopoverStyle.primaryText : NotchPopoverStyle.accent,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ]
            )
            noteButton.isEnabled = true
            noteButton.toolTip = "Open System Settings → Privacy & Security → System Audio Recording"
        } else {
            noteButton.attributedTitle = NSAttributedString(
                string: text,
                attributes: [
                    .font: NotchPopoverStyle.secondaryFont,
                    .foregroundColor: NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.accent,
                ]
            )
            noteButton.isEnabled = false
            noteButton.toolTip = nil
        }
    }

    @objc private func handleNoteClick() {
        guard isPermissionsNote else { return }
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    @objc private func toggleRememberVolumes(_ sender: NSButton) {
        let enabled = sender.state == .on
        AppAudioMixerEngine.shared.rememberVolumes = enabled
        showMore.refresh()
        if enabled {
            let savedPreDuck = AppAudioMixerEngine.shared.isDucked ? AppAudioMixerEngine.shared.preDuckVolumes : [:]
            for app in apps where !app.bundleID.isEmpty {
                let volumeToSave = savedPreDuck[AppAudioMixerEngine.appKey(for: app)] ?? app.volume
                if volumeToSave < 0.99 {
                    AppAudioMixerEngine.shared.saveVolume(volumeToSave, for: app.bundleID)
                }
            }
        }
    }

    @objc private func handleAppSlider(_ sender: NSSlider) {
        guard apps.indices.contains(sender.tag) else { return }
        let idx = sender.tag
        let val = Float(sender.doubleValue)
        apps[idx].volume = val
        let nowMuted = val <= 0.005
        apps[idx].isMuted = nowMuted
        if let btn = appMuteButtons[idx] {
            styleMute(btn, muted: nowMuted, app: apps[idx].name)
        }
        AppAudioMixerEngine.shared.setAppVolume(apps[idx], volume: val, hostPopover: hostPopover) { [weak self] errMsg in
            guard let self else { return }
            self.setNote(errMsg)
        }
    }

    @objc private func handleAppMute(_ sender: NSButton) {
        guard apps.indices.contains(sender.tag) else { return }
        let idx = sender.tag
        AppAudioMixerEngine.shared.toggleAppMute(apps[idx], hostPopover: hostPopover) { [weak self] nowMuted, newVol, errMsg in
            guard let self, self.apps.indices.contains(idx) else { return }
            self.apps[idx].isMuted = nowMuted
            self.apps[idx].volume = newVol
            styleMute(sender, muted: nowMuted, app: apps[idx].name)
            self.appSliders[idx]?.doubleValue = Double(newVol)
            self.setNote(errMsg)
        }
    }
}

// MARK: - 3. Keep Awake / Caffeine

/// Starts, finds and stops the Keep Awake session, which runs in its own process
/// so it outlives both the widget that started it and Brim itself.
final class KeepAwakeSession {
    static let shared = KeepAwakeSession()
    static let didChangeNotification = Notification.Name("BrimKeepAwakeSessionDidChange")
    static let stopAtLowBatteryKey = "brim.keepAwake.stopAtLowBattery"
    static let watchAppBundleIDKey = "brim.keepAwake.watchAppBundleID"

    private var process: KeepAwakeProcess?
    private var processExit: DispatchSourceProcess?
    var isAwakeActive: Bool { process != nil }
    var activeDurationMinutes: Int? { process?.rules.minutes }
    var expiresAt: Date? { process?.rules.end }
    private(set) var lowBatteryStatusMessage: String?
    private var isInUse = false
    private var countdownTimer: Timer?
    private var batteryRunLoopSource: CFRunLoopSource?

    var stopAtLowBattery: Bool {
        get { UserDefaults.standard.bool(forKey: Self.stopAtLowBatteryKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.stopAtLowBatteryKey)
            if newValue && isAwakeActive {
                startBatteryMonitoring()
                checkBatteryForLowShutoff()
            } else {
                stopBatteryMonitoring()
            }
            updateRules()
            notifyChange()
        }
    }

    var watchedAppBundleID: String? {
        get {
            let val = UserDefaults.standard.string(forKey: Self.watchAppBundleIDKey) ?? ""
            return val.isEmpty ? nil : val
        }
        set {
            let previous = watchedAppBundleID
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            UserDefaults.standard.set(trimmed.isEmpty ? nil : trimmed, forKey: Self.watchAppBundleIDKey)
            syncWatchedAppRule(previousBundleID: previous)
            updateRules()
            notifyChange()
        }
    }

    private init() {
        reconnect()

        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, self.isInUse,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let target = self.watchedAppBundleID,
                  app.bundleIdentifier == target else { return }
            if !self.isAwakeActive {
                _ = self.activate(durationMinutes: nil, fromWatchedApp: true)
            }
        }

        wnc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, self.isInUse,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let target = self.watchedAppBundleID,
                  app.bundleIdentifier == target else { return }
            let stillRunning = NSWorkspace.shared.runningApplications.contains {
                $0.bundleIdentifier == target && !$0.isTerminated
            }
            if !stillRunning && self.isAwakeActive {
                self.deactivate()
            }
        }
    }

    /// Called when a layout in use has the widget. Never for one being edited, tried
    /// or carried in Studio, which must not start anything.
    func widgetDidAppear() {
        // Only the first appearance applies the app rule, so a rebuild never
        // restarts a session the user has just turned off.
        guard !isInUse else { return }
        isInUse = true
        syncWatchedAppRule()
    }

    /// Called once no layout contains the widget, so the Mac is never kept
    /// awake without a visible way to stop it.
    func widgetWasRemoved() {
        guard isInUse || isAwakeActive else { return }
        isInUse = false
        deactivate()
    }

    func clearStatusMessage() {
        lowBatteryStatusMessage = nil
        notifyChange()
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    /// Picks up a session an earlier Brim left running, or the reason it ended.
    private func reconnect() {
        let running = KeepAwakeProcess.running()
        running.dropFirst().forEach { $0.stop() }
        if let session = running.first {
            follow(session)
            updateRules()
        } else {
            readLowBatteryNote()
        }
    }

    private func follow(_ session: KeepAwakeProcess) {
        processExit?.cancel()
        countdownTimer?.invalidate()
        countdownTimer = nil
        process = session
        let exit = DispatchSource.makeProcessSource(identifier: session.pid, eventMask: .exit, queue: .main)
        exit.setEventHandler { [weak self] in
            session.stop()
            guard let self, self.process == session else { return }
            self.deactivate(notify: false)
            self.readLowBatteryNote()
            self.notifyChange()
        }
        exit.resume()
        processExit = exit
        if session.rules.end != nil {
            let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                self?.checkCountdown()
            }
            timer.tolerance = 5
            countdownTimer = timer
        }
        if stopAtLowBattery { startBatteryMonitoring() }
    }

    /// The session carries its own copy of the rules, so a changed rule needs a new process.
    private func updateRules() {
        guard let old = process else { return }
        var rules = old.rules
        rules.stopsAtLowBattery = stopAtLowBattery
        rules.watchedApp = watchedAppBundleID
        guard rules != old.rules, let new = KeepAwakeProcess.start(rules) else { return }
        follow(new)
        old.stop()
    }

    private func readLowBatteryNote() {
        guard let percent = KeepAwakeProcess.takeLowBatteryNote() else { return }
        lowBatteryStatusMessage = "Auto-stopped at \(percent)% battery"
    }

    private func syncWatchedAppRule(previousBundleID: String? = nil) {
        let current = watchedAppBundleID
        if previousBundleID != current, process?.rules.startedByWatchedApp == true {
            let newAppRunning = current.map { target in
                NSWorkspace.shared.runningApplications.contains {
                    $0.bundleIdentifier == target && !$0.isTerminated
                }
            } ?? false
            if !newAppRunning {
                deactivate()
                return
            }
        }
        guard let target = current else { return }
        let isRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == target && !$0.isTerminated
        }
        if isRunning && !isAwakeActive {
            _ = activate(durationMinutes: nil, fromWatchedApp: true)
        }
    }

    private func startBatteryMonitoring() {
        guard batteryRunLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let session = Unmanaged<KeepAwakeSession>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { [weak session] in
                session?.checkBatteryForLowShutoff()
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            batteryRunLoopSource = source
        }
    }

    private func stopBatteryMonitoring() {
        if let source = batteryRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            batteryRunLoopSource = nil
        }
    }

    private func checkBatteryForLowShutoff() {
        guard isAwakeActive, stopAtLowBattery else { return }
        guard let info = Self.currentBatteryState(),
              info.isOnBattery,
              info.percent <= KeepAwakeProcess.lowBatteryPercent else { return }
        lowBatteryStatusMessage = "Auto-stopped at \(info.percent)% battery"
        deactivate()
    }

    private static func currentBatteryState() -> (percent: Int, isOnBattery: Bool)? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard let type = desc[kIOPSTypeKey as String] as? String,
                  type == kIOPSInternalBatteryType as String else { continue }
            let cur = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            let pct = min(100, max(0, Int((Double(cur) / Double(maxCap) * 100.0).rounded())))
            let sourceState = desc[kIOPSPowerSourceStateKey as String] as? String
            let onBattery = sourceState == kIOPSBatteryPowerValue as String
            return (pct, onBattery)
        }
        return nil
    }

    @discardableResult
    func activate(durationMinutes: Int?, fromWatchedApp: Bool = false) -> Bool {
        deactivate(notify: false)
        lowBatteryStatusMessage = nil
        if stopAtLowBattery,
           let info = Self.currentBatteryState(),
           info.isOnBattery,
           info.percent <= KeepAwakeProcess.lowBatteryPercent {
            lowBatteryStatusMessage = "Auto-stopped at \(info.percent)% battery"
            notifyChange()
            return false
        }
        _ = KeepAwakeProcess.takeLowBatteryNote()
        let minutes = max(0, durationMinutes ?? 0)
        let rules = KeepAwakeProcess.Rules(
            end: minutes > 0 ? Date().addingTimeInterval(TimeInterval(minutes * 60)) : nil,
            minutes: minutes,
            stopsAtLowBattery: stopAtLowBattery,
            watchedApp: watchedAppBundleID,
            startedByWatchedApp: fromWatchedApp
        )
        if let session = KeepAwakeProcess.start(rules) { follow(session) }
        notifyChange()
        return isAwakeActive
    }

    func deactivate(notify: Bool = true) {
        countdownTimer?.invalidate()
        countdownTimer = nil
        processExit?.cancel()
        processExit = nil
        stopBatteryMonitoring()
        process?.stop()
        process = nil
        if notify {
            notifyChange()
        }
    }

    private func checkCountdown() {
        guard let expiresAt else { return }
        if Date() >= expiresAt {
            deactivate()
        } else {
            notifyChange()
        }
    }
}

final class NotchKeepAwakeBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.symbol = isAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer"
        guard isAwakeActive else {
            readout.kind = .toggle(isOn: false)
            readout.detail = lowBatteryStatusMessage ?? "Let this Mac sleep as usual"
            return readout
        }
        guard let expiresAt else {
            readout.kind = .toggle(isOn: true)
            readout.detail = "Until you turn it off"
            return readout
        }
        let minutes = max(1, Int(ceil(expiresAt.timeIntervalSinceNow / 60)))
        let total = Double(session.activeDurationMinutes ?? minutes)
        readout.kind = .gauge(value: minutes > 99 ? "\(minutes / 60)h" : "\(minutes)m", progress: Double(minutes) / max(1, total))
        readout.detail = "\(minutes) minute\(minutes == 1 ? "" : "s") left"
        return readout
    }

    private let session = KeepAwakeSession.shared
    private var sessionObserver: NSObjectProtocol?
    private var popover: NSPopover?

    var isAwakeActive: Bool { session.isAwakeActive }
    private var expiresAt: Date? { session.expiresAt }
    private var lowBatteryStatusMessage: String? { session.lowBatteryStatusMessage }
    private var stopAtLowBattery: Bool { session.stopAtLowBattery }
    private var watchedAppBundleID: String? { session.watchedAppBundleID }

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        view.setAccessibilityLabel("Keep Awake")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        sessionObserver = NotificationCenter.default.addObserver(
            forName: KeepAwakeSession.didChangeNotification,
            object: session,
            queue: nil
        ) { [weak self] _ in
            self?.updateAppearance()
        }
        updateAppearance()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let sessionObserver { NotificationCenter.default.removeObserver(sessionObserver) }
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
    }

    @discardableResult
    func activate(durationMinutes: Int?) -> Bool {
        session.activate(durationMinutes: durationMinutes)
    }

    func deactivate() {
        session.deactivate()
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
            var tip = "Keep Mac Awake: Active (\(label))"
            if stopAtLowBattery { tip += " · stops at 20% battery" }
            if let bid = watchedAppBundleID { tip += " · while \(NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)?.deletingPathExtension().lastPathComponent ?? bid) is open" }
            view.toolTip = tip
        } else if let msg = lowBatteryStatusMessage {
            attributedTitle = powerWidgetAttributedTitle("Low Bat", color: .systemOrange)
            image = powerWidgetSymbol("battery.25", description: msg, size: 14, color: .systemOrange)
            backgroundColor = NSColor.systemOrange.withAlphaComponent(0.18)
            view.toolTip = msg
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
        let vc = KeepAwakePopoverViewController(
            isActive: isAwakeActive,
            activeDurationMinutes: session.activeDurationMinutes,
            expiresAt: expiresAt,
            stopAtLowBattery: stopAtLowBattery,
            watchedAppBundleID: watchedAppBundleID,
            statusMessage: lowBatteryStatusMessage,
            onPick: { [weak self] choice in
                if let mins = choice {
                    _ = self?.activate(durationMinutes: mins == 0 ? nil : mins)
                } else {
                    self?.session.clearStatusMessage()
                    self?.deactivate()
                }
                self?.popover?.performClose(nil)
            },
            onToggleLowBattery: { [weak self] enabled in
                self?.session.stopAtLowBattery = enabled
            },
            onSelectWatchedApp: { [weak self] bundleID in
                self?.session.watchedAppBundleID = bundleID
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

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popover = nil
            }
        }
    }
}

final class KeepAwakePopoverViewController: NSViewController {
    private static let popoverWidth: CGFloat = NotchPopoverStyle.compactWidth
    private static let durationRowHeight: CGFloat = 30
    private static var durationRowSpacing: CGFloat { NotchPopoverStyle.rowGap(3) }
    private static let optionsCardHeight: CGFloat = 76
    private static let presets: [(title: String, minutes: Int)] = [
        ("Indefinitely", 0),
        ("15 minutes", 15),
        ("30 minutes", 30),
        ("1 hour", 60),
        ("2 hours", 120),
    ]

    weak var hostPopover: NSPopover?
    private let isActive: Bool
    private let activeDurationMinutes: Int?
    private let expiresAt: Date?
    private var stopAtLowBattery: Bool
    private var watchedAppBundleID: String?
    private let statusMessage: String?
    /// nil = turn off, 0 = indefinite, >0 = minutes
    private let onPick: (Int?) -> Void
    private let onToggleLowBattery: (Bool) -> Void
    private let onSelectWatchedApp: (String?) -> Void
    /// The apps that can be picked, in the order they are listed.
    static var runningApps: () -> [(name: String, bundleID: String)] = {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let bundleID = app.bundleIdentifier, let name = app.localizedName, !name.isEmpty else { return nil }
                return (name: name, bundleID: bundleID)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var showMore: NotchShowMore!
    private let optionsCard = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.controlRadius)

    init(
        isActive: Bool,
        activeDurationMinutes: Int?,
        expiresAt: Date?,
        stopAtLowBattery: Bool,
        watchedAppBundleID: String?,
        statusMessage: String?,
        onPick: @escaping (Int?) -> Void,
        onToggleLowBattery: @escaping (Bool) -> Void,
        onSelectWatchedApp: @escaping (String?) -> Void
    ) {
        self.isActive = isActive
        self.activeDurationMinutes = activeDurationMinutes
        self.expiresAt = expiresAt
        self.stopAtLowBattery = stopAtLowBattery
        self.watchedAppBundleID = watchedAppBundleID
        self.statusMessage = statusMessage
        self.onPick = onPick
        self.onToggleLowBattery = onToggleLowBattery
        self.onSelectWatchedApp = onSelectWatchedApp
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func computeHeight() -> CGFloat {
        let inset = NotchPopoverStyle.contentInset
        let section = NotchPopoverStyle.sectionSpacing
        let listHeight = CGFloat(Self.presets.count) * Self.durationRowHeight
            + CGFloat(max(0, Self.presets.count - 1)) * Self.durationRowSpacing
        var h = NotchPopoverStyle.headerHeight + section + listHeight
        if statusMessage != nil && !isActive {
            h += 22 + section
        }
        // On glass "Stop" and the hairline are part of the last group.
        if isActive && !NotchGlass.isOn {
            h += section + 28
        }
        h += (NotchGlass.isOn ? 0 : section + NotchPopoverStyle.separatorHeight) + section + showMore.height
        h += inset
        return h
    }

    private func optionsSummaryText() -> String {
        var parts: [String] = []
        if stopAtLowBattery { parts.append("Stops at 20%") }
        if watchedAppBundleID != nil { parts.append("With an app") }
        return parts.joined(separator: " · ")
    }

    override func loadView() {
        let width = Self.popoverWidth
        let inset = NotchPopoverStyle.contentInset
        let section = NotchPopoverStyle.sectionSpacing
        optionsCard.heightAnchor.constraint(equalToConstant: Self.optionsCardHeight).isActive = true
        // The summary shows what is switched on while this is closed.
        showMore = NotchShowMore(key: "keepAwake", content: optionsCard) { [weak self] in self?.optionsSummaryText() ?? "" }
        showMore.onToggle = { [weak self] in self?.fit() }
        let initialHeight = computeHeight()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: initialHeight))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        let subtitle: String?
        if isActive {
            if let expiresAt {
                let mins = max(1, Int(ceil(expiresAt.timeIntervalSinceNow / 60)))
                subtitle = "\(mins)m left"
            } else {
                subtitle = "Indefinite"
            }
        } else {
            subtitle = nil
        }

        var trailing: [NSView] = []
        if isActive, NotchGlass.isOn {
            // A status is not a button: plain words, with a small dot.
            let words = NSMutableAttributedString(string: "\u{25CF} ", attributes: [.foregroundColor: NotchPopoverStyle.primaryText, .font: NSFont.systemFont(ofSize: 7), .baselineOffset: 1])
            words.append(NSAttributedString(string: "Active", attributes: [.foregroundColor: NotchPopoverStyle.secondaryText, .font: NotchPopoverStyle.secondaryFont]))
            let status = NSTextField(labelWithString: "Active")
            status.attributedStringValue = words
            status.setAccessibilityValue("Active")
            trailing.append(status)
        } else if isActive {
            let pill = PowerCapsuleView()
            pill.wantsLayer = true
            pill.layer?.backgroundColor = NotchPopoverStyle.accent.withAlphaComponent(0.20).cgColor
            pill.translatesAutoresizingMaskIntoConstraints = false
            let lbl = NSTextField(labelWithString: "Active")
            lbl.font = NSFont.systemFont(ofSize: 10, weight: NotchPopoverStyle.weight(.semibold, glass: .medium))
            lbl.textColor = NotchPopoverStyle.accent
            lbl.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 7),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -7),
                lbl.topAnchor.constraint(equalTo: pill.topAnchor, constant: 2),
                lbl.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -2),
            ])
            trailing.append(pill)
        }

        let header = NotchPopoverStyle.makeHeader(
            title: "Keep Awake",
            subtitle: subtitle,
            trailingViews: trailing,
            showsDivider: true
        )
        root.addSubview(header)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = section
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        if let statusMessage, !isActive {
            let note = NSTextField(labelWithString: statusMessage)
            note.font = NotchPopoverStyle.secondaryFont
            note.lineBreakMode = .byTruncatingTail
            NotchPopoverStyle.warn(note, statusMessage, NotchPopoverStyle.state(.systemOrange, dot: true))
            stack.addArrangedSubview(note)
            note.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        // One clean checkmarked duration list
        let durationList = NSStackView()
        durationList.orientation = .vertical
        durationList.alignment = .leading
        durationList.spacing = Self.durationRowSpacing
        durationList.translatesAutoresizingMaskIntoConstraints = false

        for preset in Self.presets {
            let isSelected = isActive && activeDurationMinutes == preset.minutes
            let row = makeDurationRow(title: preset.title, minutes: preset.minutes, isSelected: isSelected)
            durationList.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: durationList.widthAnchor).isActive = true
        }
        stack.addArrangedSubview(durationList)
        durationList.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        var stop: FirstMouseButton?
        if isActive {
            let stopBtn = NotchPopoverStyle.makeActionButton(
                title: "Stop",
                symbolName: "stop.fill",
                style: .destructive,
                target: self,
                action: #selector(turnOff)
            )
            stopBtn.heightAnchor.constraint(equalToConstant: NotchGlass.isOn ? NotchPopoverStyle.line(28) : NotchPopoverStyle.actionButtonHeight).isActive = true
            if NotchGlass.isOn {
                NotchPopoverStyle.plainRow(stopBtn)
                stop = stopBtn
            } else {
                stack.addArrangedSubview(stopBtn)
                stopBtn.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
                NotchPopoverStyle.widen(stopBtn)
            }
        }

        if !NotchGlass.isOn {
            let divider = NotchPopoverStyle.makeDivider()
            stack.addArrangedSubview(divider)
            divider.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        // Options card (battery threshold + watched app rule), under Show More
        let lowBatToggle = NotchPopoverStyle.checkbox("Stop when battery hits 20%", target: self, action: #selector(toggleLowBat(_:)))
        lowBatToggle.state = stopAtLowBattery ? .on : .off
        lowBatToggle.controlSize = .small
        lowBatToggle.attributedTitle = NSAttributedString(
            string: "Stop when battery hits 20%",
            attributes: [
                .font: NotchGlass.isOn ? NotchPopoverStyle.bodyFont : NotchPopoverStyle.secondaryFont,
                .foregroundColor: NotchPopoverStyle.primaryText,
            ]
        )
        lowBatToggle.translatesAutoresizingMaskIntoConstraints = false

        let ruleLabel = NSTextField(labelWithString: "Keep awake while app is open:")
        ruleLabel.font = NotchPopoverStyle.secondaryFont
        ruleLabel.textColor = NotchPopoverStyle.secondaryText
        ruleLabel.translatesAutoresizingMaskIntoConstraints = false

        let appPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        appPopup.controlSize = .small
        appPopup.font = NSFont.systemFont(ofSize: 11)
        appPopup.target = self
        appPopup.action = #selector(pickWatchedApp(_:))
        appPopup.translatesAutoresizingMaskIntoConstraints = false

        var apps: [(name: String, bundleID: String)] = []
        var seenBID = Set<String>()
        for app in Self.runningApps() where seenBID.insert(app.bundleID).inserted { apps.append(app) }
        // One that isn't running is listed by what it was saved under.
        if let saved = watchedAppBundleID, !seenBID.contains(saved) { apps.append((saved, saved)) }

        // Items go straight into the menu, which keeps two of one name. Each carries its own app.
        let names = Dictionary((["Off"] + apps.map(\.name)).map { ($0, 1) }, uniquingKeysWith: +)
        appPopup.removeAllItems()
        appPopup.menu?.addItem(NSMenuItem(title: "Off", action: nil, keyEquivalent: ""))
        for app in apps {
            let title = names[app.name, default: 0] > 1 ? "\(app.name) (\(app.bundleID))" : app.name
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = app.bundleID
            appPopup.menu?.addItem(item)
        }
        let saved = appPopup.itemArray.firstIndex { $0.representedObject as? String == watchedAppBundleID }
        appPopup.selectItem(at: watchedAppBundleID == nil ? 0 : saved ?? 0)
        // A running app's long name is cut at its tail instead of widening the pop-up.
        appPopup.cell?.lineBreakMode = .byTruncatingTail
        appPopup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        appPopup.toolTip = appPopup.titleOfSelectedItem
        if NotchGlass.isOn, #available(macOS 26.0, *) { appPopup.borderShape = .capsule }

        optionsCard.addSubview(lowBatToggle)
        optionsCard.addSubview(ruleLabel)
        optionsCard.addSubview(appPopup)
        NSLayoutConstraint.activate([
            // On glass the checkbox is a row of the pop-up's rhythm.
            NotchGlass.isOn ? lowBatToggle.centerYAnchor.constraint(equalTo: optionsCard.topAnchor, constant: 15)
                : lowBatToggle.topAnchor.constraint(equalTo: optionsCard.topAnchor, constant: 9),
            lowBatToggle.leadingAnchor.constraint(equalTo: optionsCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            // A switch stands at the row's end; a checkbox keeps beside its words.
            NotchGlass.isOn ? lowBatToggle.trailingAnchor.constraint(equalTo: optionsCard.trailingAnchor, constant: -NotchPopoverStyle.rowPad(10))
                : lowBatToggle.trailingAnchor.constraint(lessThanOrEqualTo: optionsCard.trailingAnchor, constant: -10),

            ruleLabel.topAnchor.constraint(equalTo: lowBatToggle.bottomAnchor, constant: 8),
            ruleLabel.leadingAnchor.constraint(equalTo: optionsCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),

            appPopup.topAnchor.constraint(equalTo: ruleLabel.bottomAnchor, constant: 4),
            appPopup.leadingAnchor.constraint(equalTo: optionsCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            appPopup.trailingAnchor.constraint(equalTo: optionsCard.trailingAnchor, constant: -10),
        ])

        stack.addArrangedSubview(showMore)
        showMore.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        if let stop { showMore.lead(with: stop) }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: section),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -inset),
        ])

        preferredContentSize = NSSize(width: width, height: initialHeight)
        view = root
    }

    private func makeDurationRow(title: String, minutes: Int, isSelected: Bool) -> NSView {
        let btn = FirstMouseButton(title: "", target: self, action: #selector(pickPreset(_:)))
        btn.tag = minutes
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = NotchPopoverStyle.controlRadius
        btn.layer?.cornerCurve = .continuous
        btn.layer?.masksToBounds = true
        // On glass the check mark alone says which one is on; a highlight is for the pointer.
        let lit = isSelected && !NotchGlass.isOn
        btn.layer?.borderWidth = lit ? 1.0 : 0
        btn.restingBackgroundColor = lit ? NotchPopoverStyle.selectedFill : .clear
        btn.hoverBackgroundColor = lit ? NotchPopoverStyle.accent.withAlphaComponent(0.28) : NotchPopoverStyle.surfaceHoverFill
        btn.pressedBackgroundColor = lit ? NotchPopoverStyle.accent.withAlphaComponent(0.34) : NSColor(white: 1.0, alpha: 0.16)
        btn.restingBorderColor = lit ? NotchPopoverStyle.selectedStroke : .clear
        btn.hoverBorderColor = lit ? NotchPopoverStyle.outline(NotchPopoverStyle.accent) : .clear
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: Self.durationRowHeight).isActive = true
        btn.setAccessibilityLabel(isSelected ? "\(title), selected" : title)

        let overlay = PowerPassthroughView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        btn.addSubview(overlay)

        let checkView = NSImageView()
        if let checkImg = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            let styled = checkImg.withSymbolConfiguration(cfg) ?? checkImg
            styled.isTemplate = true
            checkView.image = styled
        }
        checkView.contentTintColor = NotchPopoverStyle.accent
        checkView.isHidden = !isSelected
        checkView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: title)
        label.font = isSelected ? NotchPopoverStyle.bodyMediumFont : NotchPopoverStyle.bodyFont
        label.textColor = NotchPopoverStyle.primaryText
        label.translatesAutoresizingMaskIntoConstraints = false

        overlay.addSubview(checkView)
        overlay.addSubview(label)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: btn.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: btn.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: btn.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: btn.bottomAnchor),

            checkView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 8),
            checkView.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            checkView.widthAnchor.constraint(equalToConstant: 14),
            checkView.heightAnchor.constraint(equalToConstant: 14),

            label.leadingAnchor.constraint(equalTo: checkView.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])

        return btn
    }

    private func fit() {
        NotchPopoverStyle.resize(self, popover: hostPopover, to: NSSize(width: Self.popoverWidth, height: computeHeight()))
    }

    @objc private func pickPreset(_ sender: NSButton) { onPick(sender.tag) }
    @objc private func turnOff() { onPick(nil) }
    @objc private func toggleLowBat(_ sender: NSButton) {
        stopAtLowBattery = sender.state == .on
        showMore.refresh()
        onToggleLowBattery(stopAtLowBattery)
    }
    @objc private func pickWatchedApp(_ sender: NSPopUpButton) {
        watchedAppBundleID = sender.selectedItem?.representedObject as? String
        sender.toolTip = sender.titleOfSelectedItem
        showMore.refresh()
        onSelectWatchedApp(watchedAppBundleID)
    }
}

// MARK: - 4. Smart Runaway-App Monitor (On-Demand Darwin proc_pidinfo, 0% Idle CPU)

enum EnergyImpactLevel: String {
    case low = "Low"
    case medium = "Med"
    case high = "High"

    var color: NSColor {
        switch self {
        case .low: return NSColor(white: 1.0, alpha: 0.55)
        case .medium: return .systemYellow
        case .high: return .systemOrange
        }
    }
}

struct RunawayAppReading {
    let pid: pid_t
    let name: String
    let bundleID: String
    let icon: NSImage?
    let cpuPercent: Double
    let energyImpact: EnergyImpactLevel
    let isSustainedSpike: Bool
    let runningApp: NSRunningApplication?
    let launchDate: Date?

    var ignoreKey: String {
        bundleID.isEmpty ? name : bundleID
    }
}

fileprivate func verifiedLiveApplication(for item: RunawayAppReading) -> NSRunningApplication? {
    let myPID = ProcessInfo.processInfo.processIdentifier
    let myBundleID = Bundle.main.bundleIdentifier
    guard item.pid != myPID,
          myBundleID == nil || item.bundleID.isEmpty || item.bundleID != myBundleID else {
        return nil
    }
    guard let app = item.runningApp ?? NSRunningApplication(processIdentifier: item.pid),
          !app.isTerminated,
          app.processIdentifier == item.pid else {
        return nil
    }
    if !item.bundleID.isEmpty, app.bundleIdentifier != item.bundleID {
        return nil
    }
    if let expectedLaunch = item.launchDate, let actualLaunch = app.launchDate,
       abs(actualLaunch.timeIntervalSince(expectedLaunch)) > 1.0 {
        return nil
    }
    return app
}

fileprivate func applicationMatchesReading(_ app: NSRunningApplication, reading: RunawayAppReading, expectedApp: NSRunningApplication?) -> Bool {
    if let expectedApp, app == expectedApp {
        return true
    }
    guard app.processIdentifier == reading.pid else { return false }
    if !reading.bundleID.isEmpty, app.bundleIdentifier != reading.bundleID {
        return false
    }
    if let expectedLaunch = reading.launchDate, let actualLaunch = app.launchDate,
       abs(actualLaunch.timeIntervalSince(expectedLaunch)) > 1.0 {
        return false
    }
    return true
}

struct SystemHealthSnapshot {
    let thermalLabel: String
    let thermalColor: NSColor
    let memoryLabel: String
    let memoryColor: NSColor

    static func capture() -> SystemHealthSnapshot {
        let thermalLabel: String
        let thermalColor: NSColor
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            thermalLabel = "Normal"
            thermalColor = .systemGreen
        case .fair:
            thermalLabel = "Warm"
            thermalColor = .systemYellow
        case .serious:
            thermalLabel = "Hot"
            thermalColor = .systemOrange
        case .critical:
            thermalLabel = "Very Hot"
            thermalColor = .systemRed
        @unknown default:
            thermalLabel = "Unknown"
            thermalColor = NSColor(white: 1.0, alpha: 0.6)
        }

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let hostResult = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let memoryLabel: String
        let memoryColor: NSColor
        if hostResult == KERN_SUCCESS {
            let freeish = Double(vmStats.free_count) + Double(vmStats.inactive_count) + Double(vmStats.speculative_count)
            let used = Double(vmStats.active_count) + Double(vmStats.wire_count) + Double(vmStats.compressor_page_count)
            let total = max(1.0, freeish + used)
            let usedRatio = used / total
            if usedRatio >= 0.88 {
                memoryLabel = "High"
                memoryColor = .systemRed
            } else if usedRatio >= 0.72 {
                memoryLabel = "Elevated"
                memoryColor = .systemYellow
            } else {
                memoryLabel = "Normal"
                memoryColor = .systemGreen
            }
        } else {
            memoryLabel = "Normal"
            memoryColor = .systemGreen
        }

        return SystemHealthSnapshot(
            thermalLabel: thermalLabel,
            thermalColor: thermalColor,
            memoryLabel: memoryLabel,
            memoryColor: memoryColor
        )
    }
}

struct RunawaySampleResult {
    let readings: [RunawayAppReading]
    /// Seconds covered by the readings; 0 for the first baseline sample.
    let interval: TimeInterval
    /// Load across all cores, 0–100.
    let systemPercent: Int?
}

/// What the CPU Guard button may claim, given the latest sample.
enum RunawayVerdict: Equatable {
    case checking
    case calm
    case busyApp(index: Int, sustained: Bool)
    case busySystem(percent: Int)

    static let systemThreshold = 70

    static func evaluate(cpuPercents: [(percent: Double, sustained: Bool)], interval: TimeInterval, systemPercent: Int?) -> RunawayVerdict {
        guard interval > 0 else { return .checking }
        if let hot = cpuPercents.firstIndex(where: { $0.percent >= RunawayAppSampler.alertThreshold }) {
            return .busyApp(index: hot, sustained: cpuPercents[hot].sustained)
        }
        if let systemPercent, systemPercent >= systemThreshold { return .busySystem(percent: systemPercent) }
        // A long average can hide something that started a moment ago.
        return interval > RunawayAppSampler.maxSampleGap ? .checking : .calm
    }
}

final class RunawayAppSampler {
    static let sustainedThresholdSeconds: TimeInterval = 12.0
    static let alertThreshold: Double = 85.0
    static let maxSampleGap: TimeInterval = 30.0

    static func updateSustainedStart(
        previousStart: TimeInterval?,
        lastSampleAt: TimeInterval?,
        now: TimeInterval,
        isOverThreshold: Bool,
        maxGap: TimeInterval = maxSampleGap
    ) -> TimeInterval? {
        guard isOverThreshold else { return nil }
        if let lastSampleAt, now - lastSampleAt > maxGap {
            return now
        }
        if let previousStart, now < previousStart {
            return now
        }
        return previousStart ?? now
    }

    static func isSustained(
        since: TimeInterval?,
        now: TimeInterval,
        threshold: TimeInterval = sustainedThresholdSeconds
    ) -> Bool {
        guard let since else { return false }
        return (now - since) >= threshold
    }

    private var previousSample: (time: CFAbsoluteTime, cpuNs: [pid_t: UInt64])?
    private var previousTicks: [UInt32]?
    private var lastResult: RunawaySampleResult?
    private var highCPUSince: [pid_t: CFAbsoluteTime] = [:]
    private var lastSampledAt: [pid_t: CFAbsoluteTime] = [:]
    private let timebaseInfo: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    func sampleTopApps(limit: Int = 6) -> [RunawayAppReading] { sample(limit: limit).readings }

    /// Samples running apps with proc_pidinfo, plus the whole processor, since a
    /// busy background process is not listed as an app.
    func sample(limit: Int = 6) -> RunawaySampleResult {
        let now = CFAbsoluteTimeGetCurrent()
        // Too soon to measure anything new: keep the last answer instead of zeros.
        if let lastResult, let prev = previousSample, now - prev.time < 0.5 { return lastResult }
        let ticks = SystemMetrics.readCPUTicks()
        let systemPercent = previousTicks.flatMap { old in ticks.flatMap { SystemMetrics.cpuPercent(previous: old, current: $0) } }.map { Int($0) }
        previousTicks = ticks
        let interval = previousSample.map { now - $0.time } ?? 0
        let result = RunawaySampleResult(readings: sampleApps(limit: limit, now: now), interval: interval, systemPercent: systemPercent)
        lastResult = result
        return result
    }

    private func sampleApps(limit: Int, now: CFAbsoluteTime) -> [RunawayAppReading] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let myBundleID = Bundle.main.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy != .prohibited
                && app.processIdentifier > 0
                && app.processIdentifier != myPID
                && (myBundleID == nil || app.bundleIdentifier != myBundleID)
                && !app.isTerminated
        }
        var currentNs: [pid_t: UInt64] = [:]
        var threadCounts: [pid_t: Int32] = [:]
        currentNs.reserveCapacity(apps.count)

        let livePIDs = Set(apps.map { $0.processIdentifier })
        if let prev = previousSample, now - prev.time > Self.maxSampleGap {
            highCPUSince.removeAll()
            lastSampledAt.removeAll()
        } else {
            highCPUSince = highCPUSince.filter { livePIDs.contains($0.key) }
            lastSampledAt = lastSampledAt.filter { livePIDs.contains($0.key) }
        }

        for app in apps {
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.size)
            let ret = proc_pidinfo(app.processIdentifier, PROC_PIDTASKINFO, 0, &info, size)
            guard ret == size else { continue }
            let rawTime = info.pti_total_user &+ info.pti_total_system
            let ns = timebaseInfo.denom > 0 ? (rawTime / UInt64(timebaseInfo.denom)) * UInt64(timebaseInfo.numer) : rawTime
            currentNs[app.processIdentifier] = ns
            threadCounts[app.processIdentifier] = info.pti_threadnum
        }

        defer { previousSample = (time: now, cpuNs: currentNs) }
        guard let prev = previousSample, now > prev.time + 0.1 else {
            return apps.prefix(limit).compactMap { app in
                guard let name = app.localizedName, !name.isEmpty else { return nil }
                return RunawayAppReading(
                    pid: app.processIdentifier,
                    name: name,
                    bundleID: app.bundleIdentifier ?? "",
                    icon: app.icon,
                    cpuPercent: 0,
                    energyImpact: .low,
                    isSustainedSpike: false,
                    runningApp: app,
                    launchDate: app.launchDate
                )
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
            var updatedStart = Self.updateSustainedStart(
                previousStart: highCPUSince[pid],
                lastSampleAt: lastSampledAt[pid],
                now: now,
                isOverThreshold: pct >= Self.alertThreshold
            )
            // The average since the last sample is itself proof of sustained use.
            if pct >= Self.alertThreshold, now - prev.time >= Self.sustainedThresholdSeconds {
                updatedStart = min(updatedStart ?? now, prev.time)
            }
            highCPUSince[pid] = updatedStart
            lastSampledAt[pid] = now
            let isSustained = Self.isSustained(since: updatedStart, now: now)

            let threads = Double(threadCounts[pid] ?? 0)
            let energyScore = pct + min(25.0, threads * 0.25)
            let energy: EnergyImpactLevel
            if energyScore >= 60 {
                energy = .high
            } else if energyScore >= 18 {
                energy = .medium
            } else {
                energy = .low
            }

            readings.append(RunawayAppReading(
                pid: pid,
                name: name,
                bundleID: app.bundleIdentifier ?? "",
                icon: app.icon,
                cpuPercent: pct,
                energyImpact: energy,
                isSustainedSpike: isSustained,
                runningApp: app,
                launchDate: app.launchDate
            ))
        }
        readings.sort { $0.cpuPercent > $1.cpuPercent }
        return Array(readings.prefix(limit))
    }
}

final class NotchRunawayAlertBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        readout.kind = .value(text)
        let isCalm = text == "Calm" || text == "Checking"
        readout.symbol = isCalm ? "checkmark.shield.fill" : "flame.fill"
        readout.tint = isCalm ? .accent : .coral
        readout.detail = view.toolTip
        return readout
    }

    static let ignoredAppsKey = "brim.cpuGuard.ignoredApps"
    private static let alertThreshold: Double = RunawayAppSampler.alertThreshold
    private let sampler = RunawayAppSampler()
    private let sampleQueue = DispatchQueue(label: "nz.caylum.brim.runaway", qos: .utility)
    private var openObserver: NSObjectProtocol?
    private var closeObserver: NSObjectProtocol?
    private var sampleTimer: Timer?
    private var popover: NSPopover?
    private var popoverGeneration: UInt = 0
    private var latestReadings: [RunawayAppReading] = []
    private var latestResult: RunawaySampleResult?
    private var latestSampleDate: Date?

    static func ignoredApps() -> [String] {
        UserDefaults.standard.stringArray(forKey: ignoredAppsKey) ?? []
    }

    static func ignoredAppsSet() -> Set<String> {
        Set(ignoredApps())
    }

    static func addIgnoredApp(_ key: String) {
        var list = ignoredApps()
        if !list.contains(key) {
            list.append(key)
            UserDefaults.standard.set(list, forKey: ignoredAppsKey)
        }
    }

    static func removeIgnoredApp(_ key: String) {
        let list = ignoredApps().filter { $0 != key }
        UserDefaults.standard.set(list, forKey: ignoredAppsKey)
    }

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        showChecking()
        view.setAccessibilityLabel("CPU Guard")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.togglePopover()
        })

        // A baseline now, then live samples only while the notch is open.
        sampleQueue.async { [weak self] in _ = self?.sampler.sample(limit: 8) }
        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard BrimActivityGate.shared.isScreenAwake else { return }
            self?.startSampling()
        }
        closeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidClose"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.sampleTimer?.invalidate()
            self?.sampleTimer = nil
        }
        // The widget is rebuilt with the layout, sometimes while the notch is open.
        if BrimActivityGate.shared.isNotchOpen { startSampling() }
    }

    private func startSampling() {
        refreshReadings(openPopoverAfter: false)
        sampleTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshReadings(openPopoverAfter: false)
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        sampleTimer = timer
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        popoverGeneration &+= 1
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        if let openObserver {
            NotificationCenter.default.removeObserver(openObserver)
            self.openObserver = nil
        }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        sampleTimer?.invalidate()
    }

    func refreshReadings(openPopoverAfter: Bool) {
        if openPopoverAfter {
            guard view.window != nil, (view.window as? StudioSimulator)?.isNotchOpen != false else {
                refreshReadings(openPopoverAfter: false, generation: nil)
                return
            }
            popoverGeneration &+= 1
            refreshReadings(openPopoverAfter: true, generation: popoverGeneration)
        } else {
            refreshReadings(openPopoverAfter: false, generation: nil)
        }
    }

    private func refreshReadings(openPopoverAfter: Bool, generation: UInt?) {
        if openPopoverAfter {
            NotchPopoverRegistry.shared.beginPendingPopover()
        }
        sampleQueue.async { [weak self] in
            guard let self else {
                if openPopoverAfter {
                    DispatchQueue.main.async {
                        NotchPopoverRegistry.shared.endPendingPopover()
                    }
                }
                return
            }
            let result = self.sampler.sample(limit: 8)
            let readings = result.readings
            DispatchQueue.main.async { [weak self] in
                defer {
                    if openPopoverAfter {
                        NotchPopoverRegistry.shared.endPendingPopover()
                    }
                }
                guard let self else { return }
                self.latestReadings = readings
                self.latestResult = result
                self.latestSampleDate = Date()
                self.updateButtonSummary()
                if openPopoverAfter, let generation, self.popoverGeneration == generation {
                    self.presentPopover(with: readings)
                }
            }
        }
    }

    private func updateButtonSummary() {
        guard let result = latestResult else { return showChecking() }
        let ignored = Self.ignoredAppsSet()
        let active = result.readings.filter { !ignored.contains($0.ignoreKey) && !ignored.contains($0.name) }
        // An ignored app's work still shows in the total, so only trust the
        // total when nothing the user ignored could explain it.
        let ignoredIsBusy = result.readings.contains { reading in
            reading.cpuPercent >= Self.alertThreshold && !active.contains { $0.pid == reading.pid }
        }
        switch RunawayVerdict.evaluate(
            cpuPercents: active.map { ($0.cpuPercent, $0.isSustainedSpike) },
            interval: result.interval,
            systemPercent: ignoredIsBusy ? nil : result.systemPercent
        ) {
        case .checking:
            showChecking()
        case let .busyApp(index, sustained):
            let hot = active[index]
            let short = hot.name.count > 10 ? String(hot.name.prefix(9)) + "…" : hot.name
            let color: NSColor? = sustained ? .systemOrange : nil
            attributedTitle = powerWidgetAttributedTitle("\(short) \(Int(hot.cpuPercent))%", color: color ?? NotchPopoverStyle.primaryText)
            image = powerWidgetSymbol(sustained ? "flame.fill" : "flame", description: "High processor use", size: 14, color: color)
            backgroundColor = color?.withAlphaComponent(0.22)
            view.toolTip = "\(hot.name) is using \(Int(hot.cpuPercent))% of a processor core"
        case let .busySystem(percent):
            attributedTitle = powerWidgetAttributedTitle("Busy \(percent)%", color: .systemOrange)
            image = powerWidgetSymbol("flame", description: "High processor use", size: 14, color: .systemOrange)
            backgroundColor = NSColor.systemOrange.withAlphaComponent(0.22)
            view.toolTip = "The processor is \(percent)% busy, mostly with background work"
        case .calm:
            attributedTitle = powerWidgetAttributedTitle("Calm")
            image = powerWidgetSymbol("checkmark.shield", description: "No app is working hard", size: 14, color: powerWidgetAccent)
            backgroundColor = nil
            view.toolTip = "No app is working hard"
        }
    }

    private func showChecking() {
        attributedTitle = powerWidgetAttributedTitle("Checking")
        image = powerWidgetSymbol("flame", description: "Checking processor use", size: 14)
        backgroundColor = nil
        view.toolTip = "Checking processor use"
    }

    private func togglePopover() {
        popoverGeneration &+= 1
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil, (view.window as? StudioSimulator)?.isNotchOpen != false else { return }
        refreshReadings(openPopoverAfter: true, generation: popoverGeneration)
    }

    private func presentPopover(with readings: [RunawayAppReading]) {
        guard view.window != nil, (view.window as? StudioSimulator)?.isNotchOpen != false else { return }
        if let existing = popover {
            NotchPopoverRegistry.shared.unregister(existing)
            existing.delegate = nil
            existing.close()
            popover = nil
        }
        let health = SystemHealthSnapshot.capture()
        let vc = RunawayAppsPopoverViewController(
            readings: readings,
            sampledAt: latestSampleDate,
            health: health,
            onQuit: { item in
                guard let app = verifiedLiveApplication(for: item) else { return false }
                return app.terminate()
            },
            onForceQuit: { item in
                guard let app = verifiedLiveApplication(for: item) else { return false }
                return app.forceTerminate()
            },
            onRefreshRequested: { [weak self] in
                self?.refreshReadings(openPopoverAfter: false)
            },
            onAllowlistChanged: { [weak self] in
                guard let self else { return }
                self.updateButtonSummary()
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

    func popoverDidClose(_ notification: Notification) {
        if let closed = (notification.object as? NSPopover) ?? popover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popover = nil
            }
        }
    }
}

final class RunawayAppsPopoverViewController: NSViewController {
    private struct PendingTermination {
        let item: RunawayAppReading
        let app: NSRunningApplication
        var stillRunning: Bool
        var timeoutWork: DispatchWorkItem?
    }

    private static let popoverWidth: CGFloat = NotchPopoverStyle.listWidth
    private static var maxListHeight: CGFloat {
        // Header, health pills and footer stay put.
        NotchPopoverStyle.listHeightLimit(268, chrome: NotchPopoverStyle.headerHeight + NotchPopoverStyle.sectionSpacing * 3 + 24
            + NotchPopoverStyle.footerHeight)
    }
    private static var rowSpacing: CGFloat { NotchPopoverStyle.rowGap(5) }
    private static func rowHeight(stillRunning: Bool) -> CGFloat { stillRunning ? NotchPopoverStyle.tallLine(48) : NotchPopoverStyle.line(36) }
    private static let healthRowHeight: CGFloat = 24
    private static let emptyStateHeight: CGFloat = 96

    weak var hostPopover: NSPopover?
    private var readings: [RunawayAppReading]
    private let sampledAt: Date?
    private var pendingTerminations: [pid_t: PendingTermination] = [:]
    private var terminationObserver: NSObjectProtocol?
    private let health: SystemHealthSnapshot
    private let onQuit: (RunawayAppReading) -> Bool
    private let onForceQuit: (RunawayAppReading) -> Bool
    private let onRefreshRequested: () -> Void
    private let onAllowlistChanged: () -> Void
    private let scrollView = NotchFadingScrollView()
    private let docView = PowerFlippedDocumentView()
    private let stack = NSStackView()
    private var scrollHeightConstraint: NSLayoutConstraint?
    private let allowlistButton = NotchPopoverStyle.makeActionButton(
        title: "",
        symbolName: "eye.slash",
        style: .compact,
        target: nil,
        action: nil
    )

    init(
        readings: [RunawayAppReading],
        sampledAt: Date?,
        health: SystemHealthSnapshot,
        onQuit: @escaping (RunawayAppReading) -> Bool,
        onForceQuit: @escaping (RunawayAppReading) -> Bool,
        onRefreshRequested: @escaping () -> Void,
        onAllowlistChanged: @escaping () -> Void
    ) {
        self.readings = readings
        self.sampledAt = sampledAt
        self.health = health
        self.onQuit = onQuit
        self.onForceQuit = onForceQuit
        self.onRefreshRequested = onRefreshRequested
        self.onAllowlistChanged = onAllowlistChanged
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        cleanupTerminationMonitoring()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        installTerminationObserverIfNeeded()
        pruneAlreadyTerminatedPendingApps()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        cleanupTerminationMonitoring()
    }

    private func installTerminationObserverIfNeeded() {
        guard terminationObserver == nil else { return }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let terminatedApp = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self.handleApplicationDidTerminate(terminatedApp)
        }
    }

    private func cleanupTerminationMonitoring() {
        if let observer = terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            terminationObserver = nil
        }
        for (_, pending) in pendingTerminations {
            pending.timeoutWork?.cancel()
        }
        pendingTerminations.removeAll()
    }

    private func pruneAlreadyTerminatedPendingApps() {
        var removedAny = false
        for (pid, pending) in pendingTerminations where pending.app.isTerminated || verifiedLiveApplication(for: pending.item) == nil {
            pending.timeoutWork?.cancel()
            pendingTerminations.removeValue(forKey: pid)
            readings.removeAll { $0.pid == pid && $0.bundleID == pending.item.bundleID }
            removedAny = true
        }
        if removedAny {
            rebuildRows()
            onRefreshRequested()
        }
    }

    private func handleApplicationDidTerminate(_ terminatedApp: NSRunningApplication) {
        let matchedPIDs = pendingTerminations.compactMap { pid, pending in
            applicationMatchesReading(terminatedApp, reading: pending.item, expectedApp: pending.app) ? pid : nil
        }
        guard !matchedPIDs.isEmpty else { return }
        for pid in matchedPIDs {
            if let pending = pendingTerminations.removeValue(forKey: pid) {
                pending.timeoutWork?.cancel()
                readings.removeAll { $0.pid == pid && $0.bundleID == pending.item.bundleID }
            }
        }
        rebuildRows()
        onRefreshRequested()
    }

    private func visibleReadings() -> [RunawayAppReading] {
        let ignored = NotchRunawayAlertBarItem.ignoredAppsSet()
        return Array(readings.filter { !ignored.contains($0.ignoreKey) && !ignored.contains($0.name) }.prefix(8))
    }

    private func naturalListHeight(for items: [RunawayAppReading]) -> CGFloat {
        guard !items.isEmpty else { return Self.emptyStateHeight }
        var total: CGFloat = 0
        for (idx, item) in items.enumerated() {
            total += Self.rowHeight(stillRunning: pendingTerminations[item.pid]?.stillRunning == true)
            if idx < items.count - 1 { total += Self.rowSpacing }
        }
        return total
    }

    private func totalHeight(for listHeight: CGFloat) -> CGFloat {
        let section = NotchPopoverStyle.sectionSpacing
        return NotchPopoverStyle.headerHeight
            + section
            + Self.healthRowHeight
            + section
            + listHeight
            + (NotchGlass.isOn ? 0 : section)
            + NotchPopoverStyle.footerHeight
    }

    override func loadView() {
        let width = Self.popoverWidth
        let inset = NotchPopoverStyle.contentInset
        let section = NotchPopoverStyle.sectionSpacing
        let initialVisible = visibleReadings()
        let initialNatural = naturalListHeight(for: initialVisible)
        let initialListHeight = min(initialNatural, Self.maxListHeight)
        let height = totalHeight(for: initialListHeight)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        let header = NotchPopoverStyle.makeHeader(
            title: "CPU Guard",
            subtitle: "Alerts after 12 seconds",
            showsDivider: true
        )
        root.addSubview(header)

        // System Health Summary Strip (Thermal + Memory Pressure) with intrinsic capsules
        let healthRow = NSStackView()
        healthRow.orientation = .horizontal
        healthRow.alignment = .centerY
        healthRow.spacing = 6
        healthRow.translatesAutoresizingMaskIntoConstraints = false
        healthRow.addArrangedSubview(makeStatusPill(prefix: "Temperature", value: health.thermalLabel, dotColor: health.thermalColor))
        healthRow.addArrangedSubview(makeStatusPill(prefix: "Memory", value: health.memoryLabel, dotColor: health.memoryColor))
        let hSpacer = NSView()
        hSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        healthRow.addArrangedSubview(hSpacer)
        root.addSubview(healthRow)

        // Bounded scrollable app list
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        docView.frame = NSRect(x: 0, y: 0, width: width - inset * 2, height: max(initialNatural, initialListHeight))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.rowSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stack)
        scrollView.documentView = docView
        root.addSubview(scrollView)

        allowlistButton.target = self
        allowlistButton.action = #selector(showAllowlistMenu(_:))
        allowlistButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight).isActive = true
        refreshAllowlistButton()

        var trailingFooterViews: [NSView] = []
        if let sampledAt, !readings.isEmpty {
            let fmt = DateFormatter()
            fmt.timeStyle = .medium
            let sampledHint = NSTextField(labelWithString: "Updated \(fmt.string(from: sampledAt))")
            sampledHint.font = NotchPopoverStyle.secondaryFont
            sampledHint.textColor = NotchPopoverStyle.mutedHintText
            trailingFooterViews.append(sampledHint)
        }
        let footer = NotchPopoverStyle.makeFooterBar(
            leadingViews: [allowlistButton],
            trailingViews: trailingFooterViews,
            showsDivider: true
        )
        root.addSubview(footer)

        let heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: initialListHeight)
        scrollHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            healthRow.topAnchor.constraint(equalTo: header.bottomAnchor, constant: section),
            healthRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            healthRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            healthRow.heightAnchor.constraint(equalToConstant: Self.healthRowHeight),

            scrollView.topAnchor.constraint(equalTo: healthRow.bottomAnchor, constant: section),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            heightConstraint,

            stack.topAnchor.constraint(equalTo: docView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),

            footer.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: NotchGlass.isOn ? 0 : section),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        view = root
        rebuildRows()
    }

    private func makeStatusPill(prefix: String, value: String, dotColor: NSColor) -> NSView {
        let pill = PowerCapsuleView()
        pill.wantsLayer = true
        pill.layer?.backgroundColor = NotchPopoverStyle.surfaceFill.cgColor
        pill.layer?.borderWidth = NotchPopoverStyle.separatorHeight
        pill.layer?.borderColor = NotchPopoverStyle.cardBorderColor.cgColor
        pill.translatesAutoresizingMaskIntoConstraints = false

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = dotColor.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: "\(prefix): \(value)")
        label.font = NSFont.systemFont(ofSize: 10.5, weight: NotchPopoverStyle.weight(.medium))
        label.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.primaryText.withAlphaComponent(0.86)
        label.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(dot)
        pill.addSubview(label)
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -3),
        ])
        return pill
    }

    private func refreshAllowlistButton() {
        let count = NotchRunawayAlertBarItem.ignoredApps().count
        allowlistButton.isHidden = count == 0
        if count > 0 {
            allowlistButton.title = "Ignored (\(count))"
            NotchPopoverStyle.styleActionButton(allowlistButton, style: .compact, active: false)
        }
    }

    private func rebuildRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let visible = visibleReadings()
        let naturalHeight = naturalListHeight(for: visible)
        let listHeight = min(naturalHeight, Self.maxListHeight)
        let innerWidth = Self.popoverWidth - NotchPopoverStyle.contentInset * 2
        docView.frame = NSRect(x: 0, y: 0, width: innerWidth, height: max(naturalHeight, listHeight))
        scrollHeightConstraint?.constant = listHeight

        let nextSize = NSSize(width: Self.popoverWidth, height: totalHeight(for: listHeight))
        NotchPopoverStyle.resize(self, popover: hostPopover, to: nextSize)

        if visible.isEmpty {
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: "checkmark.shield",
                title: "Nothing to show",
                subtitle: "Apps that keep the processor busy appear here."
            )
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            wrapper.heightAnchor.constraint(equalToConstant: Self.emptyStateHeight).isActive = true
            wrapper.addSubview(empty)
            NSLayoutConstraint.activate([
                empty.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                empty.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
            ])
            stack.addArrangedSubview(wrapper)
            wrapper.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            return
        }

        for item in visible {
            let pending = pendingTerminations[item.pid]
            let isQuitting = pending != nil && pending?.stillRunning == false
            let isStillRunning = pending?.stillRunning == true

            let row = NotchQuietRow()
            row.translatesAutoresizingMaskIntoConstraints = false
            row.wantsLayer = true
            row.layer?.cornerRadius = NotchPopoverStyle.controlRadius
            row.layer?.cornerCurve = .continuous
            row.layer?.backgroundColor = NotchPopoverStyle.surfaceFill.cgColor
            row.layer?.borderWidth = NotchPopoverStyle.separatorHeight
            row.layer?.borderColor = NotchPopoverStyle.outline(item.isSustainedSpike ? NSColor.systemOrange.withAlphaComponent(0.35) : NotchPopoverStyle.cardBorderColor).cgColor
            row.heightAnchor.constraint(equalToConstant: Self.rowHeight(stillRunning: isStillRunning)).isActive = true

            let iconView = NSImageView()
            iconView.image = item.icon
            iconView.imageScaling = .scaleProportionallyUpOrDown
            iconView.translatesAutoresizingMaskIntoConstraints = false

            let name = NSTextField(labelWithString: item.name)
            name.font = NotchPopoverStyle.bodyMediumFont
            name.textColor = NotchPopoverStyle.primaryText
            name.lineBreakMode = .byTruncatingTail
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            name.translatesAutoresizingMaskIntoConstraints = false

            let energyPill = NSView()
            energyPill.wantsLayer = true
            energyPill.layer?.cornerRadius = NotchPopoverStyle.microRadius
            energyPill.layer?.cornerCurve = .continuous
            energyPill.layer?.backgroundColor = item.energyImpact.color.withAlphaComponent(NotchGlass.isOn ? 0 : 0.16).cgColor
            energyPill.translatesAutoresizingMaskIntoConstraints = false
            let energyLabel = NSTextField(labelWithString: item.energyImpact.rawValue)
            // On glass the level has the row's own size and line.
            energyLabel.font = NotchGlass.isOn ? NotchPopoverStyle.bodyFont : NSFont.systemFont(ofSize: 9.5, weight: NotchPopoverStyle.weight(.semibold))
            energyLabel.textColor = item.energyImpact.color
            // In glass the words stay white, and a dot says the level in the system's own color.
            if NotchGlass.isOn {
                let level = item.isSustainedSpike ? .systemRed : item.energyImpact.color
                let words = NSMutableAttributedString(string: "\u{25CF} ", attributes: [.foregroundColor: level, .font: NSFont.systemFont(ofSize: 8), .baselineOffset: 1])
                words.append(NSAttributedString(string: item.energyImpact == .medium ? "Medium" : item.energyImpact.rawValue, attributes: [.foregroundColor: NotchPopoverStyle.secondaryText, .font: energyLabel.font!]))
                // Nothing to mark: the dot's place stays, so that the words keep one column.
                if item.energyImpact == .low && !item.isSustainedSpike { words.addAttribute(.foregroundColor, value: NSColor.clear, range: NSRange(location: 0, length: 1)) }
                energyLabel.attributedStringValue = words
            }
            energyLabel.alignment = NotchGlass.isOn ? .left : .center
            energyLabel.translatesAutoresizingMaskIntoConstraints = false
            energyPill.addSubview(energyLabel)
            if NotchGlass.isOn { energyLabel.widthAnchor.constraint(equalToConstant: 64).isActive = true }
            NSLayoutConstraint.activate([
                energyLabel.leadingAnchor.constraint(equalTo: energyPill.leadingAnchor, constant: 4),
                energyLabel.trailingAnchor.constraint(equalTo: energyPill.trailingAnchor, constant: -4),
                energyLabel.topAnchor.constraint(equalTo: energyPill.topAnchor, constant: 1.5),
                energyLabel.bottomAnchor.constraint(equalTo: energyPill.bottomAnchor, constant: -1.5),
            ])

            let pct = NSTextField(labelWithString: String(format: "%.0f%%", item.cpuPercent))
            pct.font = NotchPopoverStyle.monoMetricFont
            pct.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : item.isSustainedSpike ? .systemOrange : NotchPopoverStyle.accent
            pct.alignment = .right
            pct.translatesAutoresizingMaskIntoConstraints = false

            let quitBtn = NotchPopoverStyle.makeActionButton(
                title: isQuitting ? "Quitting…" : "Quit",
                style: .compact,
                target: self,
                action: #selector(quitApp(_:))
            )
            quitBtn.tag = Int(item.pid)
            quitBtn.isEnabled = !isQuitting
            quitBtn.alphaValue = isQuitting ? 0.65 : 1.0
            quitBtn.horizontalPadding = 7
            quitBtn.buttonHeight = NotchPopoverStyle.compactButtonHeight
            quitBtn.toolTip = isQuitting ? "Waiting for \(item.name) to quit" : "Ask \(item.name) to quit politely"
            quitBtn.setContentHuggingPriority(.required, for: .horizontal)
            quitBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
            // On glass "Quitting…" is a status, in plain words.
            if NotchGlass.isOn, isQuitting { NotchPopoverStyle.styleActionButton(quitBtn, style: .ghost) }

            let overflowBtn = NotchPopoverStyle.makeOverflowMenuButton(
                accessibilityLabel: "More actions for \(item.name)",
                menuBuilder: { [weak self] in
                    self?.buildRowMenu(for: item) ?? NSMenu()
                }
            )
            overflowBtn.isEnabled = true

            row.addSubview(iconView)
            row.addSubview(name)
            row.addSubview(energyPill)
            row.addSubview(pct)
            row.addSubview(quitBtn)
            row.addSubview(overflowBtn)

            // On glass "Quit" stands in the level's place, before the figure, and shows on demand.
            NSLayoutConstraint.activate(NotchGlass.isOn && !isQuitting ? [
                pct.trailingAnchor.constraint(equalTo: overflowBtn.leadingAnchor, constant: -8),
                quitBtn.trailingAnchor.constraint(equalTo: pct.leadingAnchor, constant: -6),
            ] : [
                pct.trailingAnchor.constraint(equalTo: quitBtn.leadingAnchor, constant: -8),
                quitBtn.trailingAnchor.constraint(equalTo: overflowBtn.leadingAnchor, constant: -4),
            ])

            if isStillRunning {
                let status = NSTextField(labelWithString: "Still running")
                status.font = NSFont.systemFont(ofSize: 10, weight: NotchPopoverStyle.weight(.medium))
                status.textColor = NotchPopoverStyle.secondaryText
                status.lineBreakMode = .byTruncatingTail
                status.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(status)

                NSLayoutConstraint.activate([
                    iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
                    iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    iconView.widthAnchor.constraint(equalToConstant: 18),
                    iconView.heightAnchor.constraint(equalToConstant: 18),

                    name.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
                    name.trailingAnchor.constraint(lessThanOrEqualTo: energyPill.leadingAnchor, constant: -6),
                    name.topAnchor.constraint(equalTo: row.topAnchor, constant: 8),

                    status.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                    status.trailingAnchor.constraint(lessThanOrEqualTo: quitBtn.leadingAnchor, constant: -6),
                    status.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -7),

                    energyPill.trailingAnchor.constraint(equalTo: pct.leadingAnchor, constant: -6),
                    NotchGlass.isOn ? energyLabel.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor) : energyPill.centerYAnchor.constraint(equalTo: name.centerYAnchor),
                    energyPill.widthAnchor.constraint(greaterThanOrEqualToConstant: 32),

                    pct.centerYAnchor.constraint(equalTo: name.centerYAnchor),
                    pct.widthAnchor.constraint(equalToConstant: 42),

                    quitBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),

                    overflowBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: NotchGlass.isOn ? -4 : -6),
                    overflowBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                ])
            } else {
                NSLayoutConstraint.activate([
                    iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
                    iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    iconView.widthAnchor.constraint(equalToConstant: 18),
                    iconView.heightAnchor.constraint(equalToConstant: 18),

                    name.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
                    name.trailingAnchor.constraint(lessThanOrEqualTo: energyPill.leadingAnchor, constant: -6),
                    name.centerYAnchor.constraint(equalTo: row.centerYAnchor),

                    energyPill.trailingAnchor.constraint(equalTo: pct.leadingAnchor, constant: -6),
                    NotchGlass.isOn ? energyLabel.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor) : energyPill.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    energyPill.widthAnchor.constraint(greaterThanOrEqualToConstant: 32),

                    pct.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    pct.widthAnchor.constraint(equalToConstant: 42),

                    quitBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),

                    overflowBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: NotchGlass.isOn ? -4 : -6),
                    overflowBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                ])
            }

            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            // At rest a glass row ends in its figure and menu. "Quit" shows where the level is.
            if NotchGlass.isOn, !isQuitting {
                row.keepQuiet([quitBtn], covering: [energyPill])
            }
        }
    }

    private func buildRowMenu(for item: RunawayAppReading) -> NSMenu {
        let menu = NSMenu(title: item.name)
        // What the row only shows under the pointer is in its menu too.
        if NotchGlass.isOn, pendingTerminations[item.pid]?.stillRunning != false {
            let quitItem = NSMenuItem(title: "Quit", action: #selector(quitFromMenu(_:)), keyEquivalent: "")
            quitItem.tag = Int(item.pid)
            quitItem.target = self
            menu.addItem(quitItem)
        }
        let ignoreItem = NSMenuItem(title: "Ignore in Alerts", action: #selector(ignoreAppFromMenu(_:)), keyEquivalent: "")
        ignoreItem.representedObject = item.ignoreKey
        ignoreItem.target = self
        menu.addItem(ignoreItem)

        menu.addItem(.separator())

        let forceItem = NSMenuItem(title: "Force Quit…", action: #selector(confirmForceQuitFromMenu(_:)), keyEquivalent: "")
        forceItem.representedObject = item
        forceItem.target = self
        forceItem.attributedTitle = NSAttributedString(
            string: "Force Quit…",
            attributes: [.foregroundColor: NotchPopoverStyle.destructiveTint]
        )
        menu.addItem(forceItem)
        return menu
    }

    @objc private func ignoreAppFromMenu(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, !key.isEmpty else { return }
        NotchRunawayAlertBarItem.addIgnoredApp(key)
        refreshAllowlistButton()
        rebuildRows()
        onAllowlistChanged()
    }

    @objc private func confirmForceQuitFromMenu(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RunawayAppReading else { return }
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(hostPopover, during: true)
        defer {
            NotchApprovalHold.protectPopover(hostPopover, during: false)
            NotchApprovalHold.end()
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Force quit \(item.name)?"
        alert.informativeText = "Unsaved changes may be lost."
        let cancelButton = alert.addButton(withTitle: "Cancel")
        cancelButton.keyEquivalent = "\r"
        let forceButton = alert.addButton(withTitle: "Force Quit")
        forceButton.keyEquivalent = ""
        if #available(macOS 11.0, *) {
            forceButton.hasDestructiveAction = true
        }

        guard alert.runModal() == .alertSecondButtonReturn else { return }

        guard let verifiedApp = verifiedLiveApplication(for: item) else {
            removeAndRefresh(item: item)
            return
        }

        beginObservingTermination(item: item, app: verifiedApp, force: true)
    }

    @objc private func showAllowlistMenu(_ sender: NSButton) {
        let ignored = NotchRunawayAlertBarItem.ignoredApps()
        guard !ignored.isEmpty else { return }
        let menu = NSMenu(title: "Ignored Apps")
        for key in ignored {
            let item = NSMenuItem(title: "Un-ignore \(key)", action: #selector(unignoreApp(_:)), keyEquivalent: "")
            item.representedObject = key
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func unignoreApp(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        NotchRunawayAlertBarItem.removeIgnoredApp(key)
        refreshAllowlistButton()
        rebuildRows()
        onAllowlistChanged()
    }

    @objc private func quitFromMenu(_ sender: NSMenuItem) { quit(pid_t(sender.tag)) }

    @objc private func quitApp(_ sender: NSButton) { quit(pid_t(sender.tag)) }

    private func quit(_ pid: pid_t) {
        if let pending = pendingTerminations[pid], !pending.stillRunning {
            return
        }
        guard let item = readings.first(where: { $0.pid == pid }) else {
            onRefreshRequested()
            return
        }
        guard let verifiedApp = verifiedLiveApplication(for: item) else {
            removeAndRefresh(item: item)
            return
        }
        // Always polite terminate(); Force Quit lives solely behind explicit confirmation in the overflow menu.
        beginObservingTermination(item: item, app: verifiedApp, force: false)
    }

    private func removeAndRefresh(item: RunawayAppReading) {
        if let existing = pendingTerminations.removeValue(forKey: item.pid) {
            existing.timeoutWork?.cancel()
        }
        readings.removeAll { $0.pid == item.pid && $0.bundleID == item.bundleID }
        rebuildRows()
        onRefreshRequested()
    }

    private func beginObservingTermination(item: RunawayAppReading, app: NSRunningApplication, force: Bool) {
        installTerminationObserverIfNeeded()
        if let existing = pendingTerminations.removeValue(forKey: item.pid) {
            existing.timeoutWork?.cancel()
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, var pending = self.pendingTerminations[item.pid] else { return }
            guard applicationMatchesReading(app, reading: pending.item, expectedApp: pending.app) else { return }
            if pending.app.isTerminated || verifiedLiveApplication(for: pending.item) == nil {
                pending.timeoutWork?.cancel()
                self.pendingTerminations.removeValue(forKey: item.pid)
                self.readings.removeAll { $0.pid == item.pid && $0.bundleID == pending.item.bundleID }
                self.rebuildRows()
                self.onRefreshRequested()
            } else {
                // Keep observing didTerminateApplicationNotification while calmly surfacing "Still running".
                pending.stillRunning = true
                pending.timeoutWork = nil
                self.pendingTerminations[item.pid] = pending
                self.rebuildRows()
            }
        }

        pendingTerminations[item.pid] = PendingTermination(
            item: item,
            app: app,
            stillRunning: false,
            timeoutWork: work
        )
        rebuildRows()

        let dispatched = force ? onForceQuit(item) : onQuit(item)
        if !dispatched && (app.isTerminated || verifiedLiveApplication(for: item) == nil) {
            removeAndRefresh(item: item)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }
}

#if STUDIO_SELF_TEST
extension KeepAwakeSession {
    /// What a newly opened Brim would find.
    static func reopened() -> KeepAwakeSession { KeepAwakeSession() }
}

extension NotchKeepAwakeBarItem {
    static func auditPopover() -> NSViewController {
        KeepAwakePopoverViewController(isActive: false, activeDurationMinutes: nil, expiresAt: nil,
            stopAtLowBattery: true, watchedAppBundleID: nil, statusMessage: nil, onPick: { _ in },
            onToggleLowBattery: { _ in }, onSelectWatchedApp: { _ in })
    }
}
#endif

#if STUDIO_SELF_TEST
extension NotchAppVolumeBarItem {
    static func auditPopover() -> NSViewController {
        NotchAppVolumePopoverViewController(master: (0.7, false), apps: [
            .init(pid: 101, name: "Music", bundleID: "com.apple.Music", icon: nil,
                  supportsVolumeSlider: true, volume: 0.55, isMuted: false, audioProcessObjectIDs: [])
        ])
    }
}
#endif

#if STUDIO_SELF_TEST
extension NotchRunawayAlertBarItem {
    static func auditPopover() -> NSViewController {
        RunawayAppsPopoverViewController(readings: [
            .init(pid: 0, name: "Example", bundleID: "example.app", icon: nil, cpuPercent: 84,
                  energyImpact: .high, isSustainedSpike: true, runningApp: nil, launchDate: nil)
        ], sampledAt: Date(), health: .init(thermalLabel: "Nominal", thermalColor: .systemGreen,
            memoryLabel: "Normal", memoryColor: .systemGreen), onQuit: { _ in false },
            onForceQuit: { _ in false }, onRefreshRequested: {}, onAllowlistChanged: {})
    }
}
#endif
