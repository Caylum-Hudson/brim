//
//  AppScrubberTouchBarItem.swift
//  MTMR
//
//  Created by Daniel Apatin on 18.04.2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.

import Cocoa

private let iconWidth: CGFloat = 32

private final class DockScrollView: NSScrollView {
    var didLayout: ((CGFloat) -> Void)?

    override func layout() {
        super.layout()
        didLayout?(bounds.width)
    }
}

class AppScrubberTouchBarItem: NSCustomTouchBarItem {
    private var scrollView = DockScrollView()
    private var autoResize: Bool = false
    private var widthConstraint: NSLayoutConstraint?
    private let filter: NSRegularExpression?
    private let explicitApps: [String]?
    private var stackView: NSStackView?
    private var usesPositionedWidth = false
    private var preferredContentWidth: CGFloat = 0
    private var preferredWidthDidChange: (() -> Void)?
    private var lastFitWidth: CGFloat?
    private var lastFitNaturalWidth: CGFloat?
    /// On Liquid Glass the Dock is one capsule: larger icons, further apart.
    private let isGlass = NotchGlass.isBuilding

    var supportsAutoResize: Bool { autoResize }
    var naturalContentWidth: CGFloat { preferredContentWidth }

    private var persistentAppIdentifiers: [String] = []

    private var frontmostApplicationIdentifier: String? {
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private var applications: [DockItem] = []
    private var items: [DockBarItem] = []

    init(identifier: NSTouchBarItem.Identifier, autoResize: Bool = false, filter: NSRegularExpression? = nil, explicitApps: [String]? = nil) {
        self.filter = filter
        self.explicitApps = explicitApps
        super.init(identifier: identifier)
        self.autoResize = autoResize
        view = scrollView
        if autoResize {
            scrollView.setContentHuggingPriority(.defaultLow, for: .horizontal)
            scrollView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            scrollView.didLayout = { [weak self] width in self?.fitContent(to: width) }
        }

        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(hardReloadItems), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(hardReloadItems), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(softReloadItems), name: NSWorkspace.didActivateApplicationNotification, object: nil)

        persistentAppIdentifiers = explicitApps == nil ? AppSettings.dockPersistentAppIds : []
        hardReloadItems()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc func hardReloadItems() {
        let snapshot: DockAppsSnapshot
        if let explicitApps {
            snapshot = DockAppSnapshotSource.loadExplicit(bundleIdentifiers: explicitApps)
        } else {
            snapshot = DockAppSnapshotSource.load(filter: filter, persistentIdentifiers: persistentAppIdentifiers)
        }
        applications = snapshot.applications
        reloadData()
        softReloadItems()
        updateSize()
    }
    
    @objc func softReloadItems() {
        let frontMostAppId = self.frontmostApplicationIdentifier
        let runningAppsIds = NSWorkspace.shared.runningApplications.map { $0.bundleIdentifier }
        for barItem in items {
            let bundleId = barItem.dockItem.bundleIdentifier
            barItem.isRunning = runningAppsIds.contains(bundleId)
            barItem.isFrontmost = frontMostAppId == bundleId
        }
    }
    
    func updateSize() {
        if self.autoResize {
            preferredContentWidth = isGlass
                ? DockAppSnapshotSource.preferredWidth(appCount: items.count, iconSize: 44, spacing: 4) + 24
                : DockAppSnapshotSource.preferredWidth(appCount: items.count)
            if !usesPositionedWidth {
                if let widthConstraint {
                    widthConstraint.constant = preferredContentWidth
                } else {
                    let constraint = scrollView.widthAnchor.constraint(equalToConstant: preferredContentWidth)
                    constraint.priority = .defaultHigh
                    constraint.isActive = true
                    widthConstraint = constraint
                }
            }
            preferredWidthDidChange?()
        }
    }

    func usePositionedWidth(onChange: @escaping () -> Void) {
        usesPositionedWidth = true
        widthConstraint?.isActive = false
        preferredWidthDidChange = onChange
    }

    func fitContent(to width: CGFloat) {
        // Icons on glass keep their size, and the capsule scrolls.
        guard autoResize, !isGlass, let stackView else { return }
        let widthChanged = lastFitWidth.map { abs($0 - width) > 0.01 } ?? true
        let contentChanged = lastFitNaturalWidth.map { abs($0 - preferredContentWidth) > 0.01 } ?? true
        guard widthChanged || contentChanged else { return }
        lastFitWidth = width
        lastFitNaturalWidth = preferredContentWidth
        let naturalWidth = max(1, preferredContentWidth)
        let scale = min(1, max(0, width) / naturalWidth)
        stackView.spacing = scale
        for item in items {
            item.setDisplayIconSize(iconWidth * scale)
        }
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        stackView.layoutSubtreeIfNeeded()
    }
    
    func reloadData() {
        lastFitWidth = nil
        lastFitNaturalWidth = nil
        items = applications.map { self.createAppButton(for: $0) }
        let stackView = NSStackView(views: items.compactMap { $0.view })
        stackView.spacing = 1
        stackView.orientation = .horizontal
        self.stackView = stackView
        if isGlass {
            // An app icon has clear space of its own, so this reads as 12 between icons.
            stackView.spacing = 4
            stackView.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
            stackView.heightAnchor.constraint(equalToConstant: NotchGlass.unit).isActive = true
            items.forEach { $0.showOnGlass(iconSize: 44) }
            scrollView.drawsBackground = false
            // Icons scrolled to an end leave by the capsule's own curve.
            scrollView.contentView.wantsLayer = true
            scrollView.contentView.layer?.cornerCurve = .continuous
            scrollView.contentView.layer?.cornerRadius = NotchGlass.radius
            scrollView.contentView.layer?.masksToBounds = true
        }
        let visibleRect = self.scrollView.documentVisibleRect
        scrollView.documentView = stackView
        stackView.scroll(visibleRect.origin)
    }

    public func createAppButton(for app: DockItem) -> DockBarItem {
        let item = DockBarItem(app)
        item.isBordered = false
        item.actions.append(contentsOf: [
            ItemAction(trigger: .singleTap) { [weak self] in
                self?.switchToApp(app: app)
            },
            ItemAction(trigger: .longTap) { [weak self] in
                self?.handleHalfLongPress(item: app)
            }
        ])
        item.killAppClosure = {[weak self] in
            self?.handleLongPress(item: app)
        }
        
        return item
    }
    
    public func switchToApp(app: DockItem) {
        guard let bundleIdentifier = app.bundleIdentifier, !bundleIdentifier.isEmpty else { return }
        let advice = advice(for: bundleIdentifier)
        if bundleIdentifier.hasPrefix("file://") {
            Self.open(fileAt: bundleIdentifier, advice: advice)
        } else {
            AppLauncherTouchBarItem.launch(bundleIdentifier, name: app.name ?? bundleIdentifier, advice: advice)
        }
        softReloadItems()

        // NB: if you can't open app which on another space, try to check mark
        // "When switching to an application, switch to a Space with open windows for the application"
        // in Mission control settings
    }
    
    /// What can be done about an icon here. Unlike the App button, it can't be given another app.
    private func advice(for identifier: String) -> AppLauncherTouchBarItem.Advice {
        guard explicitApps == nil else {
            let remove = "You can remove it from this App Block in Brim’s settings."
            return .init(missing: remove, failed: remove)
        }
        // Press and hold pins and unpins, so only offer it for a pinned icon.
        let pinned = persistentAppIdentifiers.contains(identifier)
        return .init(missing: pinned ? "Press and hold its icon to remove it from the Dock widget." : "", offersStudio: false)
    }

    /// Tests stand in for this, so a check never opens anything.
    static var openFile: (URL) -> Bool = isSelfTestBuild ? { _ in false } : { NSWorkspace.shared.open($0) }

    private static func open(fileAt address: String, advice: AppLauncherTouchBarItem.Advice) {
        let url = URL(string: address)
        let name = LaunchSession.safeDisplayText(url?.lastPathComponent ?? address)
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            return AppLauncherTouchBarItem.showProblem("File Not Found", "“\(name)” isn’t there anymore.", advice.missing, studio: advice.offersStudio)
        }
        if !openFile(url) {
            AppLauncherTouchBarItem.showProblem("Couldn’t Open File", "“\(name)” didn’t open.", advice.failed, studio: advice.offersStudio)
        }
    }

    //todo
    private func handleLongPress(item: DockItem) {
        if let pid = item.pid, let app = NSRunningApplication(processIdentifier: pid) {
            if !app.terminate() {
                app.forceTerminate()
            }
            hardReloadItems()
        }
    }
    
    private func handleHalfLongPress(item: DockItem) {
        guard explicitApps == nil else { return }
        if let index = self.persistentAppIdentifiers.firstIndex(of: item.bundleIdentifier) {
            persistentAppIdentifiers.remove(at: index)
        } else {
            persistentAppIdentifiers.append(item.bundleIdentifier)
        }

        AppSettings.dockPersistentAppIds = persistentAppIdentifiers
        hardReloadItems()
    }
    
    public func getIcon(forBundleIdentifier bundleIdentifier: String? = nil, orPath path: String? = nil) -> NSImage {
        DockAppSnapshotSource.icon(forBundleIdentifier: bundleIdentifier, orPath: path)
    }
}

public class DockItem: NSObject {
    var bundleIdentifier: String!, name: String!, icon: NSImage!, pid: Int32!, running: Bool = false

    convenience init(bundleIdentifier: String, name: String? = nil, icon: NSImage, pid: Int32? = nil, running: Bool = false) {
        self.init()
        self.bundleIdentifier = bundleIdentifier
        self.name = name ?? bundleIdentifier
        self.icon = icon
        self.pid = pid
        self.running = running
    }
}

struct DockAppsSnapshot {
    let applications: [DockItem]
}

enum DockAppSnapshotSource {
    static func preferredWidth(appCount: Int, iconSize: CGFloat = iconWidth, spacing: CGFloat = 1) -> CGFloat {
        guard appCount > 0 else { return 0 }
        return CGFloat(appCount) * iconSize + CGFloat(appCount - 1) * spacing
    }

    static func load(filter: NSRegularExpression?, persistentIdentifiers: [String] = AppSettings.dockPersistentAppIds) -> DockAppsSnapshot {
        var runningIdentifiers: [String] = []
        var applications: [DockItem] = []
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular, let bundleIdentifier = app.bundleIdentifier else { continue }
            if let filter, let name = app.localizedName,
               filter.numberOfMatches(in: name, options: [], range: NSRange(location: 0, length: (name as NSString).length)) == 0 { continue }
            runningIdentifiers.append(bundleIdentifier)
            applications.append(DockItem(bundleIdentifier: bundleIdentifier, name: app.localizedName, icon: app.icon ?? icon(forBundleIdentifier: bundleIdentifier), pid: app.processIdentifier, running: true))
        }
        for bundleIdentifier in persistentIdentifiers where !runningIdentifiers.contains(bundleIdentifier) {
            let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            let name = appURL?.deletingPathExtension().lastPathComponent ?? bundleIdentifier
            applications.append(DockItem(bundleIdentifier: bundleIdentifier, name: name, icon: icon(forBundleIdentifier: bundleIdentifier), running: false))
        }
        return DockAppsSnapshot(applications: applications)
    }

    static func loadExplicit(bundleIdentifiers: [String]) -> DockAppsSnapshot {
        let runningById = Dictionary(
            NSWorkspace.shared.runningApplications.compactMap { app -> (String, NSRunningApplication)? in
                guard let id = app.bundleIdentifier else { return nil }
                return (id, app)
            },
            uniquingKeysWith: { first, _ in first }
        )
        var seen = Set<String>()
        var applications: [DockItem] = []
        for raw in bundleIdentifiers {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            if let running = runningById[id] {
                applications.append(DockItem(
                    bundleIdentifier: id,
                    name: running.localizedName ?? id,
                    icon: running.icon ?? icon(forBundleIdentifier: id),
                    pid: running.processIdentifier,
                    running: true
                ))
            } else {
                let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                let name = appURL?.deletingPathExtension().lastPathComponent ?? id
                applications.append(DockItem(
                    bundleIdentifier: id,
                    name: name,
                    icon: icon(forBundleIdentifier: id),
                    running: false
                ))
            }
        }
        return DockAppsSnapshot(applications: applications)
    }

    static func icon(forBundleIdentifier bundleIdentifier: String? = nil, orPath path: String? = nil) -> NSImage {
        if let bundleIdentifier, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        if let path { return NSWorkspace.shared.icon(forFile: path) }
        let genericIcon = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericDocumentIcon.icns")
        return genericIcon ?? NSImage(size: .zero)
    }
}

final class DockPreviewSnapshotCache {
    static let shared = DockPreviewSnapshotCache()
    private let lock = NSLock()
    private let snapshotProvider: (String?, [String]) -> DockAppsSnapshot
    private var cachedKey: String?
    private var cachedResponse: [String: Any]?
    private var revision = 0

    init(snapshotProvider: @escaping (String?, [String]) -> DockAppsSnapshot = { filterPattern, persistentIdentifiers in
        let filter = filterPattern.flatMap { StudioStore.safeRegex($0) }
        return DockAppSnapshotSource.load(filter: filter, persistentIdentifiers: persistentIdentifiers)
    }) {
        self.snapshotProvider = snapshotProvider
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(invalidate), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(invalidate), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func invalidate() {
        lock.lock()
        cachedKey = nil
        lock.unlock()
    }

    func response(filterPattern: String?, sinceRevision: String?, persistentIdentifiers: [String] = AppSettings.dockPersistentAppIds) -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        let key = "\(filterPattern ?? "")|\(persistentIdentifiers.joined(separator: ","))"
        if key != cachedKey {
            let snapshot = snapshotProvider(filterPattern, persistentIdentifiers)
            let apps: [[String: Any]] = snapshot.applications.map { item in
                ["bundleId": item.bundleIdentifier ?? "", "name": item.name ?? item.bundleIdentifier ?? "", "running": item.running,
                 "iconData": Self.iconDataURL(item.icon)]
            }
            revision += 1
            let naturalWidth = DockAppSnapshotSource.preferredWidth(appCount: snapshot.applications.count)
            cachedResponse = ["success": true, "revision": String(revision), "unchanged": false,
                              "preferredWidth": naturalWidth, "iconSize": iconWidth, "itemSpacing": 1, "apps": apps]
            cachedKey = key
        }
        if let currentRevision = cachedResponse?["revision"] as? String, sinceRevision == currentRevision {
            return ["success": true, "revision": sinceRevision ?? "", "unchanged": true]
        }
        return cachedResponse ?? ["success": true, "revision": String(revision), "unchanged": false, "preferredWidth": 0, "iconSize": iconWidth, "itemSpacing": 1, "apps": []]
    }

    private static func iconDataURL(_ image: NSImage) -> String {
        let size = NSSize(width: 32, height: 32)
        let thumb = NSImage(size: size)
        thumb.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        thumb.unlockFocus()
        let data: Data
        if let tiff = thumb.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
            data = bitmap.representation(using: .png, properties: [:]) ?? Data()
        } else {
            data = Data()
        }
        return "data:image/png;base64,\(data.base64EncodedString())"
    }
}

class DockBarItem: CustomButtonTouchBarItem {
    override var drawsAsTile: Bool { false }

    let dotView = NSView(frame: .zero)
    private let badgeView = DockBadgeView()
    private var badgeObserver: NSObjectProtocol?
    let dockItem: DockItem
    fileprivate var killGestureRecognizer: LongPressGestureRecognizer!
    var killAppClosure: () -> Void = { }
    
    var isRunning = false {
        didSet {
            killGestureRecognizer?.isEnabled = isRunning
            redrawDotView()
        }
    }
    
    var isFrontmost = false {
        didSet {
            redrawDotView()
        }
    }
    private var displayIconSize: CGFloat = iconWidth
    private var iconWidthConstraint: NSLayoutConstraint?
    private var dotTop: CGFloat?
    var isOnGlass: Bool { dotTop != nil }

    func showOnGlass(iconSize: CGFloat) {
        dotTop = 44
        setDisplayIconSize(iconSize)
        view.heightAnchor.constraint(equalToConstant: 48).isActive = true
        redrawDotView()
    }
    
    init(_ app: DockItem) {
        self.dockItem = app
        super.init(identifier: .init(app.bundleIdentifier), title: "")
        dotView.wantsLayer = true
        
        image = app.icon
        image?.size = NSSize(width: iconWidth, height: iconWidth)

        killGestureRecognizer = LongPressGestureRecognizer(target: self, action: #selector(firePanGestureRecognizer))
        killGestureRecognizer.allowedTouchTypes = .direct
        killGestureRecognizer.recognizeTimeout = 1.5
        killGestureRecognizer.minimumPressDuration = 1.5
        killGestureRecognizer.isEnabled = isRunning
        
        self.finishViewConfiguration = { [weak self] in
            guard let selfie = self else { return }
            selfie.dotView.layer?.cornerRadius = 1.5
            if selfie.dotView.superview !== selfie.view {
                selfie.view.addSubview(selfie.dotView)
            }
            if selfie.badgeView.superview !== selfie.view {
                selfie.badgeView.translatesAutoresizingMaskIntoConstraints = false
                selfie.view.addSubview(selfie.badgeView)
                NSLayoutConstraint.activate([
                    selfie.badgeView.topAnchor.constraint(equalTo: selfie.view.topAnchor, constant: 1),
                    selfie.badgeView.trailingAnchor.constraint(equalTo: selfie.view.trailingAnchor, constant: -1)
                ])
            }
            selfie.refreshBadge()
            selfie.redrawDotView()
            if !selfie.view.gestureRecognizers.contains(selfie.killGestureRecognizer) {
                selfie.view.addGestureRecognizer(selfie.killGestureRecognizer)
            }
        }

        DockBadgeReader.shared.startMonitoring()
        badgeObserver = NotificationCenter.default.addObserver(forName: DockBadgeReader.didUpdate, object: nil, queue: .main) { [weak self] _ in
            self?.refreshBadge()
        }
    }

    private func refreshBadge() {
        let name = dockItem.name ?? ""
        badgeView.update(badge: DockBadgeReader.shared.badge(forAppName: name))
    }
    
    func redrawDotView() {
        dotView.layer?.backgroundColor = isRunning ? NSColor.white.cgColor : NSColor.clear.cgColor
        dotView.frame.size = NSSize(width: isFrontmost ? isOnGlass ? 12 : max(3, displayIconSize - 14) : 3, height: 3)
        dotView.setFrameOrigin(NSPoint(x: displayIconSize / 2 - dotView.frame.size.width / 2, y: dotTop ?? displayIconSize - 5))
    }

    func setDisplayIconSize(_ size: CGFloat) {
        if let iconWidthConstraint, abs(iconWidthConstraint.constant - size) < 0.001 { return }
        displayIconSize = size
        image?.size = NSSize(width: size, height: size)
        if let iconWidthConstraint {
            iconWidthConstraint.constant = size
        } else {
            let constraint = view.widthAnchor.constraint(equalToConstant: size)
            constraint.isActive = true
            iconWidthConstraint = constraint
        }
        view.invalidateIntrinsicContentSize()
        redrawDotView()
    }
    
    @objc func firePanGestureRecognizer() {
        self.killAppClosure()
    }
    
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let badgeObserver { NotificationCenter.default.removeObserver(badgeObserver) }
        DockBadgeReader.shared.stopMonitoring()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}

final class AppLauncherTouchBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.image = image
        readout.name = title
        readout.detail = appDisplayName
        return readout
    }

    private static let maxVisibleLabelCharacters = 16
    private let bundleIdentifier: String
    private let appDisplayName: String
    private let showLabel: Bool
    private let dotView = NSView(frame: .zero)
    private var dotWidthConstraint: NSLayoutConstraint?
    private let badgeView = DockBadgeView()
    private var badgeObserver: NSObjectProtocol?
    private var isRunning = false
    private var isFrontmost = false

    private static func clippedLabel(_ text: String) -> String {
        guard text.count > maxVisibleLabelCharacters else { return text }
        return String(text.prefix(maxVisibleLabelCharacters - 1)) + "…"
    }

    init(identifier: NSTouchBarItem.Identifier, bundleIdentifier: String, showLabel: Bool, customTitle: String? = nil) {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bundleIdentifier = trimmed
        self.showLabel = showLabel
        let appURL = trimmed.isEmpty ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed)
        let localizedRunningName = trimmed.isEmpty ? nil : NSRunningApplication.runningApplications(withBundleIdentifier: trimmed).first?.localizedName
        let defaultName = localizedRunningName
            ?? appURL.map { FileManager.default.displayName(atPath: $0.path) }
            ?? appURL?.deletingPathExtension().lastPathComponent
            ?? (trimmed.isEmpty ? "App" : trimmed)
        self.appDisplayName = defaultName
        let labelText: String
        if showLabel {
            let cleaned = LaunchSession.safeDisplayText(customTitle ?? "")
            labelText = Self.clippedLabel(cleaned.isEmpty ? defaultName : cleaned)
        } else {
            labelText = ""
        }
        super.init(identifier: identifier, title: labelText)

        dotView.wantsLayer = true
        if trimmed.isEmpty {
            image = StudioControlStyle.image("appButton", fallback: NSImage(systemSymbolName: "app.badge", accessibilityDescription: "App"))
        } else {
            let icon = DockAppSnapshotSource.icon(forBundleIdentifier: trimmed)
            icon.size = NSSize(width: showLabel ? 22 : 26, height: showLabel ? 22 : 26)
            image = icon
        }
        view.setAccessibilityLabel(defaultName)
        view.toolTip = trimmed.isEmpty ? "Choose an app in Brim" : defaultName

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.openApp()
        })

        self.finishViewConfiguration = { [weak self] in
            guard let self else { return }
            self.dotView.layer?.cornerRadius = 1.5
            if self.dotView.superview !== self.view {
                self.dotView.translatesAutoresizingMaskIntoConstraints = false
                self.view.addSubview(self.dotView)
                let widthConstraint = self.dotView.widthAnchor.constraint(equalToConstant: 3)
                self.dotWidthConstraint = widthConstraint
                NSLayoutConstraint.activate([
                    self.dotView.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
                    self.dotView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor, constant: -2),
                    self.dotView.heightAnchor.constraint(equalToConstant: 3),
                    widthConstraint
                ])
            }
            if !self.bundleIdentifier.isEmpty, self.badgeView.superview !== self.view {
                self.badgeView.translatesAutoresizingMaskIntoConstraints = false
                self.view.addSubview(self.badgeView)
                NSLayoutConstraint.activate([
                    self.badgeView.topAnchor.constraint(equalTo: self.view.topAnchor, constant: 1),
                    self.badgeView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -1)
                ])
            }
            self.refreshBadge()
            self.updateRunningState()
        }

        if !trimmed.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            center.addObserver(self, selector: #selector(updateRunningState), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
            center.addObserver(self, selector: #selector(updateRunningState), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
            center.addObserver(self, selector: #selector(updateRunningState), name: NSWorkspace.didActivateApplicationNotification, object: nil)
            DockBadgeReader.shared.startMonitoring()
            badgeObserver = NotificationCenter.default.addObserver(forName: DockBadgeReader.didUpdate, object: nil, queue: .main) { [weak self] _ in
                self?.refreshBadge()
            }
            updateRunningState()
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let badgeObserver { NotificationCenter.default.removeObserver(badgeObserver) }
        if !bundleIdentifier.isEmpty { DockBadgeReader.shared.stopMonitoring() }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func refreshBadge() {
        guard !bundleIdentifier.isEmpty else { return }
        badgeView.update(badge: DockBadgeReader.shared.badge(forAppName: appDisplayName))
    }

    /// Tests stand in for this, so a check never launches anything.
    static var openApplication: (URL, @escaping (Error?) -> Void) -> Void = { url, completion in
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in completion(error) }
    }

    private func openApp() {
        guard !bundleIdentifier.isEmpty else {
            return Self.showProblem("No App Chosen", "Choose an app for this button in Brim’s settings.")
        }
        Self.launch(bundleIdentifier, name: appDisplayName,
                    advice: .init(missing: "Choose an app for this button in Brim’s settings.",
                                  failed: "You can choose an app for this button in Brim’s settings."))
    }

    /// How a message about an app that won't open ends, and whether Brim's settings can help.
    struct Advice {
        var missing: String
        var failed = ""
        var offersStudio = true
    }

    /// Opens an installed app for the App button and the Dock widget, or says why it can't.
    static func launch(_ bundleIdentifier: String, name: String, advice: Advice) {
        let name = LaunchSession.safeDisplayText(name)
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return showProblem("App Not Found", "“\(name)” isn’t installed on this Mac.", advice.missing, studio: advice.offersStudio)
        }
        openApplication(appURL) { error in
            guard let error else { return }
            DispatchQueue.main.async {
                showProblem("Couldn’t Open App", "“\(name)” didn’t open. \(error.localizedDescription)", advice.failed, studio: advice.offersStudio)
            }
        }
    }

    static func showProblem(_ title: String, _ message: String, _ advice: String = "", studio: Bool = true) {
        var buttons: [(title: String, action: (() -> Void)?)] = [("OK", nil)]
        if studio { buttons.insert(("Open Brim Studio", { DesignerWindowController.shared.showWindow() }), at: 0) }
        ProblemAlert(title: title, message: advice.isEmpty ? message : "\(message) \(advice)", buttons: buttons).show()
    }

    @objc private func updateRunningState() {
        guard !bundleIdentifier.isEmpty else { return }
        isRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleIdentifier }
        isFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleIdentifier
        dotView.layer?.backgroundColor = isRunning ? NSColor.white.cgColor : NSColor.clear.cgColor
        dotWidthConstraint?.constant = isFrontmost ? 14 : 3
    }
}
