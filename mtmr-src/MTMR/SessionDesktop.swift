import Cocoa
import ApplicationServices
import OSLog

// MARK: Moving windows between Desktops

/// Moves another app's windows to a Desktop without closing or quitting it. macOS has no public way to do
/// this, so everything private is looked up at run time and every move is checked afterwards.
@MainActor
enum DesktopWindows {
    /// The main display's Desktops. Full screen apps have a Desktop of their own that can't take other windows.
    struct Layout: Equatable {
        var current: UInt64
        var desktops: Set<UInt64>
        var fullScreen: Set<UInt64>
    }

    struct Window: Equatable {
        var id: UInt32
        var desktops: [UInt64]
        var isFullSize: Bool
    }

    enum Arrival: Equatable { case arrived, fullScreen, stayed }

    private typealias Connection = @convention(c) () -> Int32
    private typealias DisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias WindowSpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias ClassicMove = @convention(c) (Int32, CFArray, UInt64) -> Void
    private typealias InitMove = @convention(c) (Unmanaged<AnyObject>, Selector, CFArray, UInt64) -> Unmanaged<AnyObject>?
    private typealias PerformMove = @convention(c) (AnyObject, Selector) -> Void

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let bridgedMoveClass: AnyClass? = {
        _ = skyLight
        return NSClassFromString("SLSBridgedMoveWindowsToManagedSpaceOperation")
    }()

    /// False on older macOS, where closing and reopening a window is still the fallback.
    static var canMove: Bool { bridgedMoveClass != nil }

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let skyLight, let symbol = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    private static var connection: Int32? {
        function("SLSMainConnectionID", as: Connection.self)?()
    }

    private static func displays() -> [[String: Any]] {
        guard let connection,
              let copy = function("SLSCopyManagedDisplaySpaces", as: DisplaySpaces.self),
              let list = copy(connection)?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return list
    }

    private static func spaceID(_ space: Any?) -> UInt64? {
        ((space as? [String: Any])?["id64"] as? NSNumber)?.uint64Value
    }

    static func allDesktops() -> Set<UInt64> {
        Set(displays().flatMap { ($0["Spaces"] as? [[String: Any]] ?? []).compactMap { spaceID($0) } })
    }

    static func layout() -> Layout? {
        let list = displays()
        let mainID = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())
            .map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        let main = list.first { ($0["Display Identifier"] as? String).map { $0 == "Main" || $0 == mainID } ?? false }
        guard let display = main ?? list.first,
              let current = spaceID(display["Current Space"]) else { return nil }
        var layout = Layout(current: current, desktops: [], fullScreen: [])
        for space in display["Spaces"] as? [[String: Any]] ?? [] {
            guard let id = spaceID(space) else { continue }
            if (space["type"] as? NSNumber)?.intValue == 0 { layout.desktops.insert(id) }
            else { layout.fullScreen.insert(id) }
        }
        return layout
    }

    /// The Desktop that wasn't there before, or the one being shown if that can't be told.
    static func newDesktop(since before: Set<UInt64>) -> UInt64? {
        guard let layout = layout() else { return nil }
        let added = layout.desktops.subtracting(before)
        return added.count == 1 ? added.first : layout.current
    }

    static func windows(of pid: pid_t) -> [Window] {
        guard let connection,
              let spaces = function("SLSCopySpacesForWindows", as: WindowSpaces.self),
              let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
            let bounds = info[kCGWindowBounds as String] as? [String: Any]
            let desktops = spaces(connection, 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []
            return Window(
                id: id,
                desktops: desktops.map(\.uint64Value),
                isFullSize: (bounds?["Width"] as? Double ?? 0) >= 80 && (bounds?["Height"] as? Double ?? 0) >= 80
                    && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.01
            )
        }
    }

    /// Which windows to move. A window already on the target, on no Desktop (never shown) or on another
    /// display is left alone.
    nonisolated static func plan(_ windows: [Window], target: UInt64, layout: Layout) -> (move: [UInt32], fullScreen: Bool) {
        var move = [UInt32]()
        var fullScreen = false
        for window in windows where !window.desktops.contains(target) {
            if window.desktops.contains(where: layout.desktops.contains) {
                move.append(window.id)
            } else if window.isFullSize, window.desktops.contains(where: layout.fullScreen.contains) {
                fullScreen = true
            }
        }
        return (move, fullScreen)
    }

    private static func requestBridgedMove(_ windows: CFArray, to target: UInt64) -> Bool {
        let initialize = NSSelectorFromString("initWithWindows:spaceID:")
        let perform = NSSelectorFromString("performWithWMBridgeDelegate")
        guard let type = bridgedMoveClass,
              let initMethod = class_getInstanceMethod(type, initialize),
              let performMethod = class_getInstanceMethod(type, perform),
              let allocated = (type as AnyObject).perform(NSSelectorFromString("alloc")),
              let operation = unsafeBitCast(method_getImplementation(initMethod), to: InitMove.self)(
                  allocated, initialize, windows, target)?.takeRetainedValue() else { return false }
        unsafeBitCast(method_getImplementation(performMethod), to: PerformMove.self)(operation, perform)
        return true
    }

    private static func arrived(_ ids: [UInt32], on target: UInt64) async -> Bool {
        guard let connection, let spaces = function("SLSCopySpacesForWindows", as: WindowSpaces.self) else { return false }
        for _ in 0..<10 {
            let waiting = ids.contains { id in
                let found = spaces(connection, 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []
                // A window that has closed in the meantime has no Desktop at all.
                return !found.isEmpty && !found.contains { $0.uint64Value == target }
            }
            if !waiting { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    static func move(_ ids: [UInt32], to target: UInt64) async -> Bool {
        guard !ids.isEmpty else { return true }
        let list = ids.map { NSNumber(value: $0) } as CFArray
        if requestBridgedMove(list, to: target), await arrived(ids, on: target) { return true }
        // macOS before 14.5 has only this; newer versions ignore it for other apps.
        guard let connection, let classic = function("SLSMoveWindowsToManagedSpace", as: ClassicMove.self) else { return false }
        classic(connection, list, target)
        return await arrived(ids, on: target)
    }

    /// Brings every window the app has on the main display to the target Desktop.
    static func bring(pid: pid_t, to target: UInt64?) async -> Arrival {
        guard let target, let layout = layout() else {
            return SessionDesktop.hasAnyNormalWindow(pid: pid) ? .stayed : .arrived
        }
        let plan = plan(windows(of: pid), target: target, layout: layout)
        let moved = await move(plan.move, to: target)
        if plan.fullScreen { return .fullScreen }
        if moved { return .arrived }
        // Hidden helper windows may not move. What matters is whether a real one was left behind.
        let left = windows(of: pid).contains {
            $0.isFullSize && !$0.desktops.contains(target) && $0.desktops.contains(where: layout.desktops.contains)
        }
        return left ? .stayed : .arrived
    }
}

/// Mission Control exposes Spaces through WindowManager (macOS 26+) or Dock (macOS 13–15) accessibility hierarchies.
/// Use accessibility identifiers/structure and compare labels, never click at guessed screen coordinates.
@MainActor
enum SessionDesktop {
    private static var running = false
    private static var presentingAlert = false
    private nonisolated static let axQueue = DispatchQueue(
        label: "nz.caylum.brim.sessionDesktop.ax",
        qos: .userInitiated
    )
    private nonisolated static let logger = Logger(
        subsystem: "nz.caylum.brim",
        category: "SessionDesktop"
    )

    private struct MissionControlHost: Sendable {
        let bundleID: String
        let pid: pid_t
    }

    private struct SpacesContext {
        let host: MissionControlHost
        let spacesBar: AXUIElement
        let spacesList: AXUIElement
        let spaceButtons: [AXUIElement]
        let spaceNames: [String]
        let addButton: AXUIElement
    }

    private enum AddSpaceAttempt {
        case notReady(apiDisabled: Bool)
        case added(host: MissionControlHost, names: [String])
        case failed(String)
    }

    private enum SwitchResult {
        case switched
        case failed(String)
    }

    static func create(then start: @escaping @MainActor () async -> Void) {
        guard !running else { return }
        guard AXIsProcessTrusted() else {
            guard !presentingAlert else { return }
            presentingAlert = true
            defer { presentingAlert = false }
            let alert = NSAlert()
            alert.messageText = "Let Brim make new Desktops"
            alert.informativeText = "To open this on a new Desktop, Brim needs Accessibility access. Click Continue, open System Settings and turn on Brim. Then try again."
            alert.addButton(withTitle: "Continue")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { StudioPermissions.askForAccessibility() }
            return
        }
        running = true
        // Immediately collapse the Notch overlay so it never obstructs Mission Control's top Spaces bar.
        NotificationCenter.default.post(name: Notification.Name("StudioCollapseNotchImmediately"), object: nil)
        Task { @MainActor in
            defer { running = false }
            try? await Task.sleep(nanoseconds: 140_000_000)
            switch await switchToNewSpace() {
            case .switched:
                // Give macOS a brief moment to settle the Space transition so newly launched apps open on this Desktop.
                try? await Task.sleep(nanoseconds: 520_000_000)
                await start()
            case .failed(let reason):
                logger.error("SessionDesktop failed: \(reason, privacy: .public)")
                await presentFailureAlertWhenSafe(reason: reason)
            }
        }
    }

    nonisolated static func normalWindowCount(pid: pid_t, onScreenOnly: Bool) -> Int {
        let options: CGWindowListOption = onScreenOnly
            ? [.optionOnScreenOnly, .excludeDesktopElements]
            : [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return 0
        }
        return list.filter { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double else {
                return false
            }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                return false
            }
            return width >= 80 && height >= 80
        }.count
    }

    nonisolated static func captureSafeCloseButtons(for pids: [pid_t]) async -> [pid_t: [AXUIElement]] {
        guard !pids.isEmpty else { return [:] }
        return await runAX {
            var captured: [pid_t: [AXUIElement]] = [:]
            for pid in pids {
                let buttons = safeCloseButtons(for: pid)
                if !buttons.isEmpty {
                    captured[pid] = buttons
                }
            }
            return captured
        }
    }

    private nonisolated static func safeCloseButtons(for pid: pid_t) -> [AXUIElement] {
        let app = appElement(pid: pid)
        // Enable AXEnhancedUserInterface so Electron / CEF apps (e.g. Spotify, Discord, Slack)
        // expose their window hierarchy and frameless close buttons to Accessibility.
        _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        guard let windows = value(app, kAXWindowsAttribute as String) as? [AXUIElement] else {
            return []
        }
        var buttons: [AXUIElement] = []
        for win in windows {
            if (value(win, "AXEdited") as? Bool) == true { continue }
            if let doc = stringAttribute(win, kAXDocumentAttribute as String), !doc.isEmpty { continue }
            if let rawClose = value(win, kAXCloseButtonAttribute as String),
               CFGetTypeID(rawClose) == AXUIElementGetTypeID() {
                buttons.append(rawClose as! AXUIElement)
                continue
            }
            // Fallback for custom frameless Electron/CEF titlebars where kAXCloseButtonAttribute is nil
            // but an AXButton child has AXSubrole == "AXCloseButton".
            if let subClose = findAll(in: win, maxDepth: 2, matching: { el in
                stringAttribute(el, "AXSubrole") == (kAXCloseButtonSubrole as String)
            }).first {
                buttons.append(subClose)
            }
        }
        return buttons
    }

    /// Closes windows of a background-safe single-window app (like Spotify/Music/Discord)
    /// so reopening it on the new Desktop places its window on the new Desktop without Space swoosh.
    nonisolated static func closeWindowsForReopen(pid: pid_t, preCapturedCloseButtons: [AXUIElement]) async -> Bool {
        await runAX {
            let liveButtons = safeCloseButtons(for: pid)
            let targets = liveButtons.isEmpty ? preCapturedCloseButtons : liveButtons
            var closedAny = false
            for button in targets {
                if performPress(button) {
                    closedAny = true
                }
            }
            if closedAny { return true }

            // Fallback: try File/Window -> Close Window (Cmd+W) via AXMenuBar.
            let app = appElement(pid: pid)
            guard let rawMenuBar = value(app, kAXMenuBarAttribute as String),
                  CFGetTypeID(rawMenuBar) == AXUIElementGetTypeID() else {
                return false
            }
            let menuBar = rawMenuBar as! AXUIElement
            for barItem in children(menuBar) {
                for menu in children(barItem) {
                    for item in children(menu) {
                        let enabled = (value(item, kAXEnabledAttribute as String) as? Bool) ?? true
                        guard enabled, let title = stringAttribute(item, kAXTitleAttribute as String) else { continue }
                        let lower = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        guard lower == "close" || lower == "close window" else { continue }
                        let cmdChar = stringAttribute(item, "AXMenuItemCmdChar")?.uppercased()
                        let modifiers = (value(item, "AXMenuItemCmdModifiers") as? Int) ?? -1
                        if cmdChar == "W" && modifiers == 0 {
                            if performPress(item) { return true }
                        }
                    }
                }
            }
            return false
        }
    }

    nonisolated static func logSessionStep(_ message: String) {
        logger.notice("\(message, privacy: .public)")
    }

    nonisolated static func hasOnScreenWindow(pid: pid_t) -> Bool {
        normalWindowCount(pid: pid, onScreenOnly: true) > 0
    }

    nonisolated static func hasAnyNormalWindow(pid: pid_t) -> Bool {
        normalWindowCount(pid: pid, onScreenOnly: false) > 0
    }

    nonisolated static func isNewWindowMenuItemTitle(_ title: String) -> Bool {
        let normalized = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "…", with: "")
            .replacingOccurrences(of: "...", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        let blocked = [
            "private", "incognito", "inprivate", "tor", "guest", "profile",
            "tab", "folder", "smart", "group", "note", "message", "mail",
            "event", "reminder", "card", "contact", "playlist", "project",
            "workspace", "file"
        ]
        if blocked.contains(where: { normalized.contains($0) }) {
            return false
        }
        let allowed: Set<String> = [
            "new window",
            "new finder window",
            "new viewer window",
            "new browser window",
            "new editor window",
            "new terminal window",
            "new document"
        ]
        return allowed.contains(normalized)
    }

    /// Triggers an already-running app's "New Window" menu item in the background via Accessibility
    /// so macOS creates the window on the currently active Desktop without swooshing to another Space.
    nonisolated static func openNewWindowViaMenu(pid: pid_t) async -> Bool {
        await runAX {
            let app = appElement(pid: pid)
            guard let rawMenuBar = value(app, kAXMenuBarAttribute as String),
                  CFGetTypeID(rawMenuBar) == AXUIElementGetTypeID() else {
                return false
            }
            let menuBar = rawMenuBar as! AXUIElement
            var fallbackCandidate: AXUIElement?

            for barItem in children(menuBar) {
                for menu in children(barItem) {
                    for item in children(menu) {
                        let enabled = (value(item, kAXEnabledAttribute as String) as? Bool) ?? true
                        guard enabled, let title = stringAttribute(item, kAXTitleAttribute as String) else { continue }
                        guard isNewWindowMenuItemTitle(title) else { continue }

                        // Handle submenu items like Terminal's Shell -> New Window -> Basic (Cmd+N).
                        let submenus = children(item).filter { stringAttribute($0, "AXRole") == (kAXMenuRole as String) }
                        if let submenu = submenus.first {
                            let subItems = children(submenu).filter {
                                (value($0, kAXEnabledAttribute as String) as? Bool) ?? true
                            }
                            let preferredSub = subItems.first { sub in
                                stringAttribute(sub, "AXMenuItemCmdChar")?.uppercased() == "N" &&
                                ((value(sub, "AXMenuItemCmdModifiers") as? Int) ?? -1) == 0
                            } ?? subItems.first
                            if let preferredSub, performPress(preferredSub) {
                                return true
                            }
                            continue
                        }

                        let cmdChar = stringAttribute(item, "AXMenuItemCmdChar")?.uppercased()
                        let modifiers = (value(item, "AXMenuItemCmdModifiers") as? Int) ?? -1
                        if cmdChar == "N" && modifiers == 0 {
                            if performPress(item) { return true }
                        } else if fallbackCandidate == nil {
                            fallbackCandidate = item
                        }
                    }
                }
            }

            if let fallbackCandidate {
                return performPress(fallbackCandidate)
            }
            return false
        }
    }

    private static func missionControlHosts() -> [MissionControlHost] {
        // macOS 26/27+ hosts Mission Control's Spaces Bar in WindowManager; earlier macOS hosts it in Dock.
        let bundleIDs = ["com.apple.WindowManager", "com.apple.dock"]
        var hosts: [MissionControlHost] = []
        for bundleID in bundleIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                if !hosts.contains(where: { $0.pid == app.processIdentifier }) {
                    hosts.append(MissionControlHost(bundleID: bundleID, pid: app.processIdentifier))
                }
            }
        }
        return hosts
    }

    private static func presentFailureAlertWhenSafe(reason: String) async {
        // Ensure Mission Control is not covering the screen before running a modal alert.
        let hosts = missionControlHosts()
        if !hosts.isEmpty {
            if await isMissionControlOpen(hosts: hosts),
               let exposeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.exposelauncher") {
                _ = try? await openMissionControl(at: exposeURL)
                for _ in 0..<15 {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if !(await isMissionControlOpen(hosts: hosts)) { break }
                }
            }
            if await isMissionControlOpen(hosts: hosts) {
                logger.error("Mission Control remained open after failure (\(reason, privacy: .public)); skipping blocking modal alert.")
                NSSound.beep()
                return
            }
        }
        guard !presentingAlert else { return }
        presentingAlert = true
        defer { presentingAlert = false }
        let alert = NSAlert()
        alert.messageText = "Couldn’t confirm the new Desktop"
        alert.informativeText = "The session didn’t run (\(reason)). Check Accessibility permission for this build and Mission Control before retrying."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private static func openMissionControl(at url: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private nonisolated static func runAX<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            axQueue.async {
                continuation.resume(returning: work())
            }
        }
    }

    private nonisolated static func appElement(pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return app
    }

    private nonisolated static func copyAttribute(_ element: AXUIElement, _ key: String) -> (AXError, CFTypeRef?) {
        var result: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, key as CFString, &result)
        return (error, error == .success ? result : nil)
    }

    private nonisolated static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        copyAttribute(element, key).1
    }

    private nonisolated static func stringAttribute(_ element: AXUIElement, _ key: String) -> String? {
        (value(element, key) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func actionNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success,
              let list = names as? [String] else {
            return []
        }
        return list
    }

    private nonisolated static func elementFrame(_ element: AXUIElement) -> CGRect? {
        if let rawFrame = value(element, "AXFrame"),
           CFGetTypeID(rawFrame) == AXValueGetTypeID() {
            var rect = CGRect.zero
            if AXValueGetValue(rawFrame as! AXValue, .cgRect, &rect) {
                return rect
            }
        }
        guard let rawPos = value(element, kAXPositionAttribute as String),
              let rawSize = value(element, kAXSizeAttribute as String),
              CFGetTypeID(rawPos) == AXValueGetTypeID(),
              CFGetTypeID(rawSize) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPos as! AXValue, .cgPoint, &point),
              AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private nonisolated static func children(_ element: AXUIElement, _ id: String? = nil) -> [AXUIElement] {
        let items = value(element, "AXChildren") as? [AXUIElement] ?? []
        guard let id else { return items }
        return items.filter { stringAttribute($0, "AXIdentifier") == id }
    }

    private nonisolated static func findFirst(
        in root: AXUIElement,
        identifier: String,
        maxDepth: Int = 5
    ) -> AXUIElement? {
        guard maxDepth >= 0 else { return nil }
        let items = children(root)
        if let direct = items.first(where: { stringAttribute($0, "AXIdentifier") == identifier }) {
            return direct
        }
        guard maxDepth > 0 else { return nil }
        for child in items {
            if let found = findFirst(in: child, identifier: identifier, maxDepth: maxDepth - 1) {
                return found
            }
        }
        return nil
    }

    private nonisolated static func findAll(
        in root: AXUIElement,
        maxDepth: Int,
        matching predicate: (AXUIElement) -> Bool
    ) -> [AXUIElement] {
        var matches: [AXUIElement] = []
        func walk(_ element: AXUIElement, depth: Int) {
            for child in children(element) {
                if predicate(child) {
                    matches.append(child)
                }
                if depth > 0 {
                    walk(child, depth: depth - 1)
                }
            }
        }
        if maxDepth >= 0 {
            walk(root, depth: maxDepth)
        }
        return matches
    }

    private nonisolated static func performPress(_ element: AXUIElement) -> Bool {
        if AXUIElementPerformAction(element, kAXPressAction as CFString) == .success {
            return true
        }
        if AXUIElementPerformAction(element, kAXConfirmAction as CFString) == .success {
            return true
        }
        let available = actionNames(element).joined(separator: ",")
        let role = stringAttribute(element, "AXRole") ?? "unknown"
        let identifier = stringAttribute(element, "AXIdentifier") ?? "none"
        logger.error("performPress failed for role=\(role, privacy: .public) id=\(identifier, privacy: .public) actions=[\(available, privacy: .public)]")
        return false
    }

    private nonisolated static let localizedAddDesktopLabels: Set<String> = {
        var labels: Set<String> = ["add desktop", "add space"]
        if let wmBundle = Bundle(path: "/System/Library/CoreServices/WindowManager.app") {
            let localized = wmBundle.localizedString(forKey: "Add Desktop", value: "", table: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        if let dockBundle = Bundle(path: "/System/Library/CoreServices/Dock.app") {
            let localized = dockBundle.localizedString(forKey: "AXAddDesktop", value: "", table: "Accessibility")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        return labels
    }()

    private nonisolated static let localizedRemoveDesktopLabels: Set<String> = {
        var labels: Set<String> = ["remove desktop", "delete desktop", "close"]
        if let wmBundle = Bundle(path: "/System/Library/CoreServices/WindowManager.app") {
            let localized = wmBundle.localizedString(forKey: "Remove Desktop", value: "", table: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        if let dockBundle = Bundle(path: "/System/Library/CoreServices/Dock.app") {
            let localized = dockBundle.localizedString(forKey: "AXRemoveDesktop", value: "", table: "Accessibility")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        return labels
    }()

    private nonisolated static let localizedSpacesBarLabels: Set<String> = {
        var labels: Set<String> = ["spaces bar"]
        if let wmBundle = Bundle(path: "/System/Library/CoreServices/WindowManager.app") {
            let localized = wmBundle.localizedString(forKey: "Spaces Bar", value: "", table: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        if let dockBundle = Bundle(path: "/System/Library/CoreServices/Dock.app") {
            let localized = dockBundle.localizedString(forKey: "AXMissionControlSpacesBarGroup", value: "", table: "Accessibility")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        return labels
    }()

    nonisolated static func isAddDesktopLabel(_ text: String) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return localizedAddDesktopLabels.contains(normalized) ||
            normalized.contains("add desktop") ||
            normalized.contains("add space")
    }

    private nonisolated static func isRemoveDesktopLabel(_ text: String) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return localizedRemoveDesktopLabels.contains(normalized) ||
            normalized.contains("remove") ||
            normalized.contains("delete") ||
            normalized.contains("close")
    }

    private nonisolated static let localizedSingleDesktopLabels: Set<String> = {
        var labels: Set<String> = ["desktop"]
        if let wmBundle = Bundle(path: "/System/Library/CoreServices/WindowManager.app") {
            let localized = wmBundle.localizedString(forKey: "Desktop", value: "", table: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        if let dockBundle = Bundle(path: "/System/Library/CoreServices/Dock.app") {
            let localized = dockBundle.localizedString(forKey: "Desktop", value: "", table: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !localized.isEmpty { labels.insert(localized) }
        }
        return labels
    }()

    private nonisolated static func spaceLabel(_ element: AXUIElement) -> String? {
        for key in ["AXTitle", "AXDescription", "AXHelp", "AXValue"] {
            if let text = stringAttribute(element, key), !text.isEmpty {
                return text
            }
        }
        for child in children(element) {
            for key in ["AXValue", "AXTitle", "AXDescription"] {
                if let text = stringAttribute(child, key), !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    private nonisolated static func readSpaceButtons(
        from list: AXUIElement,
        excluding addButton: AXUIElement?
    ) -> (buttons: [AXUIElement], names: [String])? {
        func extract(from elements: [AXUIElement]) -> (buttons: [AXUIElement], names: [String]) {
            var candidates: [AXUIElement] = []
            for child in elements {
                if stringAttribute(child, "AXIdentifier") == "mc.spaces.add" { continue }
                if let addButton, CFEqual(child, addButton) { continue }
                let role = stringAttribute(child, "AXRole") ?? ""
                let isButtonLike = role.isEmpty ||
                    role == (kAXButtonRole as String) ||
                    role == (kAXRadioButtonRole as String) ||
                    actionNames(child).contains(kAXPressAction as String) ||
                    actionNames(child).contains(kAXConfirmAction as String)
                guard isButtonLike else { continue }
                candidates.append(child)
            }
            guard !candidates.isEmpty else { return ([], []) }

            // Prefer an attribute (AXTitle vs AXDescription) that gives every space a distinct non-empty label.
            for key in ["AXTitle", "AXDescription", "AXHelp", "AXValue"] {
                let rawLabels = candidates.map { stringAttribute($0, key) ?? "" }
                let filtered = zip(candidates, rawLabels).filter { !$0.1.isEmpty && !isAddDesktopLabel($0.1) }
                if filtered.count == candidates.count && Set(filtered.map(\.1)).count == filtered.count {
                    return (filtered.map(\.0), filtered.map(\.1))
                }
            }

            var buttons: [AXUIElement] = []
            var names: [String] = []
            for child in candidates {
                guard let label = spaceLabel(child), !isAddDesktopLabel(label) else { continue }
                buttons.append(child)
                names.append(label)
            }
            return (buttons, names)
        }

        let direct = extract(from: children(list))
        if !direct.buttons.isEmpty {
            return direct
        }
        // If spaces are wrapped in a single sub-container, inspect one level down.
        let nested = children(list).flatMap { children($0) }
        let fallback = extract(from: nested)
        return fallback.buttons.isEmpty ? nil : fallback
    }

    private nonisolated static func findSpacesList(in bar: AXUIElement) -> AXUIElement? {
        if let byID = findFirst(in: bar, identifier: "mc.spaces.list", maxDepth: 3) {
            return byID
        }
        return findAll(in: bar, maxDepth: 2) { element in
            stringAttribute(element, "AXRole") == (kAXListRole as String)
        }.first
    }

    private nonisolated static func findAddButton(
        in bar: AXUIElement,
        excludingList list: AXUIElement,
        displayRoot: AXUIElement?
    ) -> AXUIElement? {
        if let direct = findFirst(in: bar, identifier: "mc.spaces.add", maxDepth: 3) {
            return direct
        }
        if let displayRoot, let inDisplay = findFirst(in: displayRoot, identifier: "mc.spaces.add", maxDepth: 4) {
            return inDisplay
        }
        // Inspect siblings/children of the Spaces bar without descending into the Spaces list.
        var candidateButtons: [AXUIElement] = []
        func collectButtons(in element: AXUIElement, depth: Int) {
            for child in children(element) {
                if CFEqual(child, list) { continue }
                let role = stringAttribute(child, "AXRole") ?? ""
                if role == (kAXButtonRole as String) {
                    candidateButtons.append(child)
                }
                if depth > 0 {
                    collectButtons(in: child, depth: depth - 1)
                }
            }
        }
        collectButtons(in: bar, depth: 2)

        if let labeled = candidateButtons.first(where: { button in
            if let label = spaceLabel(button) {
                return isAddDesktopLabel(label)
            }
            return false
        }) {
            return labeled
        }
        let nonRemoveButtons = candidateButtons.filter { button in
            guard let label = spaceLabel(button) else { return true }
            return !isRemoveDesktopLabel(label)
        }
        if nonRemoveButtons.count == 1 {
            return nonRemoveButtons.first
        }
        return nil
    }

    private nonisolated static func buildSpacesContext(
        bar: AXUIElement,
        displayRoot: AXUIElement?,
        host: MissionControlHost
    ) -> SpacesContext? {
        guard let list = findSpacesList(in: bar),
              let addButton = findAddButton(in: bar, excludingList: list, displayRoot: displayRoot),
              let snapshot = readSpaceButtons(from: list, excluding: addButton) else {
            return nil
        }
        return SpacesContext(
            host: host,
            spacesBar: bar,
            spacesList: list,
            spaceButtons: snapshot.buttons,
            spaceNames: snapshot.names,
            addButton: addButton
        )
    }

    private nonisolated static func selectMainDisplayContext(_ contexts: [SpacesContext]) -> SpacesContext? {
        guard contexts.count > 1 else { return contexts.first }
        let mainDisplayID = CGMainDisplayID()
        let mainBounds = CGDisplayBounds(mainDisplayID)
        if let byDisplayID = contexts.first(where: { context in
            if (value(context.spacesBar, "AXDisplayID") as? NSNumber)?.uint32Value == mainDisplayID {
                return true
            }
            if let parent = value(context.spacesBar, kAXParentAttribute as String),
               CFGetTypeID(parent) == AXUIElementGetTypeID() {
                return (value(parent as! AXUIElement, "AXDisplayID") as? NSNumber)?.uint32Value == mainDisplayID
            }
            return false
        }) {
            return byDisplayID
        }
        if let byBounds = contexts.first(where: { context in
            guard let frame = elementFrame(context.spacesBar) else { return false }
            let center = CGPoint(x: frame.midX, y: frame.midY)
            return mainBounds.contains(center) || mainBounds.intersects(frame)
        }) {
            return byBounds
        }
        return contexts.first
    }

    private nonisolated static func findSpacesContext(in host: MissionControlHost) -> (context: SpacesContext?, apiDisabled: Bool) {
        let app = appElement(pid: host.pid)
        let (childrenErr, rawChildren) = copyAttribute(app, "AXChildren")
        if childrenErr == .apiDisabled {
            return (nil, true)
        }
        guard rawChildren != nil else {
            return (nil, false)
        }

        // Path 1: Classic mc -> mc.display -> mc.spaces hierarchy (macOS 13–15 Dock or WindowManager with mc.* IDs).
        if let mc = findFirst(in: app, identifier: "mc", maxDepth: 2) {
            let displays = children(mc, "mc.display")
            let displayRoots = displays.isEmpty ? [mc] : displays
            var contexts: [SpacesContext] = []
            for display in displayRoots {
                if let bar = findFirst(in: display, identifier: "mc.spaces", maxDepth: 3),
                   let ctx = buildSpacesContext(bar: bar, displayRoot: display, host: host) {
                    contexts.append(ctx)
                }
            }
            if let selected = selectMainDisplayContext(contexts) {
                return (selected, false)
            }
        }

        // Path 2: Direct mc.spaces anywhere under app (e.g. WindowManager Display -> SpacesBar).
        let idBars = findAll(in: app, maxDepth: 4) { element in
            stringAttribute(element, "AXIdentifier") == "mc.spaces"
        }
        if !idBars.isEmpty {
            let contexts = idBars.compactMap { bar -> SpacesContext? in
                let parentDisplay = (value(bar, kAXParentAttribute as String).flatMap {
                    CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil
                })
                return buildSpacesContext(bar: bar, displayRoot: parentDisplay, host: host)
            }
            if let selected = selectMainDisplayContext(contexts) {
                return (selected, false)
            }
        }

        // Path 3: Structural / localized Spaces Bar lookup (macOS 26/27 WindowManager ExportedMissionControlSpacesBar).
        let structuralBars = findAll(in: app, maxDepth: 4) { element in
            if let desc = stringAttribute(element, "AXDescription")?.lowercased(),
               localizedSpacesBarLabels.contains(desc) {
                return true
            }
            if let title = stringAttribute(element, "AXTitle")?.lowercased(),
               localizedSpacesBarLabels.contains(title) {
                return true
            }
            // Also match any container whose direct children include an AXList and an AXButton (Add Desktop).
            let kids = children(element)
            let hasList = kids.contains { stringAttribute($0, "AXRole") == (kAXListRole as String) }
            let hasButton = kids.contains { stringAttribute($0, "AXRole") == (kAXButtonRole as String) }
            return hasList && hasButton
        }
        if !structuralBars.isEmpty {
            let contexts = structuralBars.compactMap { bar -> SpacesContext? in
                let parentDisplay = (value(bar, kAXParentAttribute as String).flatMap {
                    CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil
                })
                return buildSpacesContext(bar: bar, displayRoot: parentDisplay, host: host)
            }
            if let selected = selectMainDisplayContext(contexts) {
                return (selected, false)
            }
        }

        return (nil, false)
    }

    private nonisolated static func logDiagnosticTree(for hosts: [MissionControlHost]) {
        for host in hosts {
            let app = appElement(pid: host.pid)
            let (err, raw) = copyAttribute(app, "AXChildren")
            guard err == .success, let top = raw as? [AXUIElement] else {
                logger.error("AX diag host=\(host.bundleID, privacy: .public) pid=\(host.pid, privacy: .public) err=\(err.rawValue, privacy: .public)")
                continue
            }
            var summary: [String] = []
            func describe(_ el: AXUIElement, depth: Int) {
                guard summary.count < 24 else { return }
                let role = stringAttribute(el, "AXRole") ?? "?"
                let id = stringAttribute(el, "AXIdentifier") ?? ""
                let sub = stringAttribute(el, "AXSubrole") ?? ""
                let kids = children(el)
                let prefix = String(repeating: ".", count: depth)
                summary.append("\(prefix)\(role)(\(id)\(sub.isEmpty ? "" : "/\(sub)"))[\(kids.count)]")
                if depth < 3 {
                    for kid in kids.prefix(8) {
                        describe(kid, depth: depth + 1)
                    }
                }
            }
            for child in top.prefix(6) {
                describe(child, depth: 0)
            }
            let joined = summary.joined(separator: " ")
            logger.error("AX diag host=\(host.bundleID, privacy: .public) top=\(top.count, privacy: .public): \(joined, privacy: .public)")
        }
    }

    private nonisolated static func isMissionControlOpen(hosts: [MissionControlHost]) async -> Bool {
        await runAX {
            for host in hosts {
                let app = appElement(pid: host.pid)
                if findFirst(in: app, identifier: "mc", maxDepth: 2) != nil {
                    return true
                }
                if findSpacesContext(in: host).context != nil {
                    return true
                }
                let hasSpacesBar = !findAll(in: app, maxDepth: 3) { element in
                    if stringAttribute(element, "AXIdentifier") == "mc.spaces" { return true }
                    if let desc = stringAttribute(element, "AXDescription")?.lowercased(),
                       localizedSpacesBarLabels.contains(desc) {
                        return true
                    }
                    if let title = stringAttribute(element, "AXTitle")?.lowercased(),
                       localizedSpacesBarLabels.contains(title) {
                        return true
                    }
                    return false
                }.isEmpty
                if hasSpacesBar {
                    return true
                }
            }
            return false
        }
    }

    private nonisolated static func attemptAddSpace(hosts: [MissionControlHost]) async -> AddSpaceAttempt {
        await runAX {
            var sawAPIDisabled = false
            for host in hosts {
                let result = findSpacesContext(in: host)
                if result.apiDisabled {
                    sawAPIDisabled = true
                    continue
                }
                guard let context = result.context else { continue }
                guard performPress(context.addButton) else {
                    return .failed("could not press Mission Control’s Add Desktop button")
                }
                return .added(host: host, names: context.spaceNames)
            }
            return .notReady(apiDisabled: sawAPIDisabled)
        }
    }

    private nonisolated static func findAddedSpace(host: MissionControlHost, before: [String]) async -> Int? {
        await runAX {
            guard let context = findSpacesContext(in: host).context else { return nil }
            return addedIndex(before: before, after: context.spaceNames)
        }
    }

    private nonisolated static func pressAddedSpace(host: MissionControlHost, before: [String], expectedIndex: Int) async -> Bool {
        await runAX {
            guard let context = findSpacesContext(in: host).context,
                  addedIndex(before: before, after: context.spaceNames) == expectedIndex,
                  context.spaceButtons.indices.contains(expectedIndex) else { return false }
            return performPress(context.spaceButtons[expectedIndex])
        }
    }

    nonisolated static func addedIndex(before: [String], after: [String]) -> Int? {
        guard !before.isEmpty, before.allSatisfy({ !$0.isEmpty }),
              after.count == before.count + 1, after.allSatisfy({ !$0.isEmpty }) else { return nil }
        let added = after.indices.filter { !after[$0].isEmpty && !before.contains(after[$0]) }
        if added.count == 1 {
            var remaining = after
            remaining.remove(at: added[0])
            return remaining == before ? added[0] : nil
        }

        // macOS 26/27 renames a lone unnumbered Desktop ("Desktop") to numbered Desktops
        // ("Desktop 1", "Desktop 2") when adding a second Desktop.
        if added.count == 2, added[1] == added[0] + 1 {
            let idx = added[0]
            guard idx < before.count else { return nil }
            let original = before[idx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let firstNew = after[idx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let secondNew = after[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard localizedSingleDesktopLabels.contains(original),
                  firstNew != secondNew,
                  firstNew.hasPrefix(original),
                  secondNew.hasPrefix(original) else {
                return nil
            }
            let prefixMatches = Array(before[..<idx]) == Array(after[..<idx])
            let suffixMatches = Array(before[(idx + 1)...]) == Array(after[(idx + 2)...])
            if prefixMatches && suffixMatches {
                return idx + 1
            }
        }
        return nil
    }

    private static func switchToNewSpace() async -> SwitchResult {
        let hosts = missionControlHosts()
        guard !hosts.isEmpty else {
            return .failed("WindowManager and Dock processes not found")
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.exposelauncher") else {
            return .failed("Mission Control app not found")
        }

        if !(await isMissionControlOpen(hosts: hosts)) {
            do {
                try await openMissionControl(at: url)
            } catch {
                return .failed("could not open Mission Control")
            }
        }

        // Phase 1: Wait for Mission Control spaces list and press the '+' button.
        var addedHost: MissionControlHost?
        var before: [String]?
        var sawAPIDisabled = false
        for attempt in 0..<28 {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if attempt == 9 {
                // Retry opening Mission Control once in case the initial launch was swallowed
                // while the Notch overlay or button focus was dismissing.
                _ = try? await openMissionControl(at: url)
            }
            switch await attemptAddSpace(hosts: hosts) {
            case .notReady(let apiDisabled):
                if apiDisabled { sawAPIDisabled = true }
                continue
            case .failed(let reason):
                return .failed(reason)
            case .added(let host, let names):
                addedHost = host
                before = names
            }
            if before != nil { break }
        }
        guard let activeHost = addedHost, let before else {
            await runAX { logDiagnosticTree(for: hosts) }
            if sawAPIDisabled {
                return .failed("Accessibility permission is not active for this rebuilt app")
            }
            return .failed("Mission Control’s Spaces bar did not expose the Add Desktop control")
        }

        // Phase 2: Separate budget to wait for the newly added Space to appear.
        var newIndex: Int?
        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if let index = await findAddedSpace(host: activeHost, before: before) {
                newIndex = index
                break
            }
        }
        guard let newIndex else {
            await runAX {
                let afterContext = findSpacesContext(in: activeHost).context
                let afterNames = afterContext?.spaceNames ?? []
                let beforeSummary = before.joined(separator: " | ")
                let afterSummary = afterNames.joined(separator: " | ")
                logger.error("Phase 2 mismatch: before=[\(beforeSummary, privacy: .public)] after=[\(afterSummary, privacy: .public)]")
                logDiagnosticTree(for: [activeHost])
            }
            return .failed("new Desktop did not appear in Mission Control")
        }

        // Phase 3: Press the new Space and wait for Space switch + Mission Control exit.
        let center = NSWorkspace.shared.notificationCenter
        var switched = false
        let observer = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { switched = true }
        }
        defer { center.removeObserver(observer) }

        guard await pressAddedSpace(host: activeHost, before: before, expectedIndex: newIndex) else {
            return .failed("could not select the new Desktop")
        }
        for tick in 0..<32 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if tick == 10 && !switched {
                // Retry pressing the new Space once if Mission Control was still animating on the first press.
                _ = await pressAddedSpace(host: activeHost, before: before, expectedIndex: newIndex)
            }
            if switched {
                if !(await isMissionControlOpen(hosts: hosts)) {
                    return .switched
                }
            }
        }
        let stillOpen = await isMissionControlOpen(hosts: hosts)
        logger.error("Phase 3 timeout: switched=\(switched, privacy: .public) mcOpen=\(stillOpen, privacy: .public)")
        return .failed("timed out waiting for the Desktop switch to finish")
    }
}
