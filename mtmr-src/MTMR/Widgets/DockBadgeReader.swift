//
//  DockBadgeReader.swift
//  MTMR
//

import ApplicationServices
import Cocoa

final class DockBadgeReader {
    static let shared = DockBadgeReader()
    static let didUpdate = Notification.Name("Brim.DockBadgesDidUpdate")

    private static let pollInterval: TimeInterval = 5
    private static let dockBundleIdentifier = "com.apple.dock"
    private static let maxBadgeLength = 4

    private let queue = DispatchQueue(label: "mtmr.dock-badges", qos: .utility)
    private let cacheLock = NSLock()
    private var cachedBadges: [String: String] = [:]
    private var timer: DispatchSourceTimer?
    private var monitorCount = 0
    private var lowPowerSkipTick = false
    private var observerTokens: [NSObjectProtocol] = []

    private init() {}

    func startMonitoring() {
        queue.async { [weak self] in
            guard let self else { return }
            self.monitorCount += 1
            guard self.observerTokens.isEmpty else { return }

            let nc = NotificationCenter.default
            let wnc = NSWorkspace.shared.notificationCenter
            self.observerTokens.append(nc.addObserver(forName: BrimActivityGate.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in
                self?.queue.async {
                    guard let self else { return }
                    // A new timer looks straight away.
                    if self.timer == nil { self.startTimer() } else { self.refreshBadges() }
                }
            })
            self.observerTokens.append(wnc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak self] _ in
                guard BrimActivityGate.shared.shouldPoll() else { return }
                self?.queue.async { self?.refreshBadges() }
            })

            self.startTimer()
        }
    }

    /// Runs only while someone can see the badges, then starts again when the notch opens.
    private func startTimer() {
        guard timer == nil, monitorCount > 0 else { return }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: Self.pollInterval, leeway: .milliseconds(500))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            guard BrimActivityGate.shared.shouldPoll() else {
                self.timer?.cancel()
                self.timer = nil
                return
            }
            if BrimActivityGate.shared.isLowPowerMode {
                self.lowPowerSkipTick.toggle()
                if self.lowPowerSkipTick { return }
            } else {
                self.lowPowerSkipTick = false
            }
            self.refreshBadges()
        }
        timer = source
        source.resume()
    }

    func stopMonitoring() {
        queue.async { [weak self] in
            guard let self else { return }
            self.monitorCount = max(0, self.monitorCount - 1)
            guard self.monitorCount == 0 else { return }
            self.timer?.cancel()
            self.timer = nil
            for token in self.observerTokens {
                NotificationCenter.default.removeObserver(token)
                NSWorkspace.shared.notificationCenter.removeObserver(token)
            }
            self.observerTokens.removeAll()
        }
    }

    func badge(forAppName name: String) -> String? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        cacheLock.lock()
        let raw = cachedBadges[key]
        cacheLock.unlock()
        return Self.normalizeBadge(raw)
    }

    private func refreshBadges() {
        let nextBadges = Self.readDockBadges()
        cacheLock.lock()
        let didChange = nextBadges != cachedBadges
        if didChange {
            cachedBadges = nextBadges
        }
        cacheLock.unlock()

        guard didChange else { return }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didUpdate, object: self)
        }
    }

    private static func readDockBadges() -> [String: String] {
        guard AXIsProcessTrusted(),
              let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: dockBundleIdentifier).first else {
            return [:]
        }

        let appElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 1.0)
        guard let appChildren = axChildren(of: appElement) else { return [:] }

        var badges: [String: String] = [:]
        for child in appChildren where axRole(of: child) == kAXListRole {
            guard let items = axChildren(of: child) else { continue }
            for item in items where axRole(of: item) == "AXDockItem" {
                guard let rawTitle = axStringAttribute(kAXTitleAttribute, of: item),
                      let rawBadge = axStringAttribute("AXStatusLabel", of: item),
                      let normalizedBadge = normalizeBadge(rawBadge) else {
                    continue
                }
                let key = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !key.isEmpty {
                    badges[key] = normalizedBadge
                }
            }
        }
        return badges
    }

    static func normalizeBadge(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= maxBadgeLength {
            return trimmed
        }
        if let count = Int(trimmed), count > 99 {
            return "99+"
        }
        return String(trimmed.prefix(maxBadgeLength))
    }

    private static func axChildren(of element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else {
            return nil
        }
        return children
    }

    private static func axRole(of element: AXUIElement) -> String? {
        axStringAttribute(kAXRoleAttribute, of: element)
    }

    private static func axStringAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let string = value as? String else {
            return nil
        }
        return string
    }
}

final class DockBadgeView: NSView {
    private static let badgeHeight: CGFloat = 13
    private static let horizontalPadding: CGFloat = 3.5

    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemRed.cgColor
        layer?.cornerRadius = Self.badgeHeight / 2
        layer?.masksToBounds = true
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false

        label.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.badgeHeight),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.badgeHeight),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalPadding),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalPadding),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    override var intrinsicContentSize: NSSize {
        let textWidth = label.intrinsicContentSize.width
        return NSSize(
            width: max(Self.badgeHeight, ceil(textWidth + Self.horizontalPadding * 2)),
            height: Self.badgeHeight
        )
    }

    func update(badge: String?) {
        let normalized = DockBadgeReader.normalizeBadge(badge)
        guard let normalized else {
            label.stringValue = ""
            isHidden = true
            invalidateIntrinsicContentSize()
            return
        }
        label.stringValue = normalized
        isHidden = false
        invalidateIntrinsicContentSize()
    }
}
