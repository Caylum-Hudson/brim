import Cocoa
import CryptoKit
import Darwin

/// A session contains data only. It cannot supply executable paths or command arguments.
struct LaunchSession: Codable {
    let apps: [String]
    let websites: [String]
    let shortcut: String
    let newDesktop: Bool?

    private enum CodingKeys: String, CodingKey {
        case apps
        case websites
        case shortcut
        case newDesktop
    }

    private struct AnyCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = "\(intValue)" }
    }

    init(apps: [String], websites: [String], shortcut: String, newDesktop: Bool? = nil) {
        self.apps = apps
        self.websites = websites
        self.shortcut = shortcut
        self.newDesktop = newDesktop
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.container(keyedBy: AnyCodingKey.self)
        let allowed: Set<String> = ["apps", "websites", "shortcut", "newDesktop"]
        for key in raw.allKeys where !allowed.contains(key.stringValue) {
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: raw,
                debugDescription: "Unknown launchSession key: \(key.stringValue)"
            )
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        apps = try container.decode([String].self, forKey: .apps)
        websites = try container.decode([String].self, forKey: .websites)
        shortcut = try container.decode(String.self, forKey: .shortcut)
        if container.contains(.newDesktop) {
            newDesktop = try container.decode(Bool.self, forKey: .newDesktop)
        } else {
            newDesktop = nil
        }
    }

    private static let forbiddenFormatScalars: Set<UInt32> = [
        0x200E, 0x200F,
        0x202A, 0x202B, 0x202C, 0x202D, 0x202E,
        0x2066, 0x2067, 0x2068, 0x2069,
        0xFEFF
    ]
    private static let newlineScalars: Set<UInt32> = [
        0x000A, 0x000D, 0x0085, 0x2028, 0x2029
    ]

    static func containsForbiddenTextCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.controlCharacters.contains(scalar) ||
            newlineScalars.contains(scalar.value) ||
            forbiddenFormatScalars.contains(scalar.value)
        }
    }

    static func safeDisplayText(_ text: String) -> String {
        String(text.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) &&
            !newlineScalars.contains(scalar.value) &&
            !forbiddenFormatScalars.contains(scalar.value)
        })
    }

    static func isValidShortcut(_ shortcut: String) -> Bool {
        shortcut.unicodeScalars.count <= 100 &&
        shortcut.utf8.count <= 400 &&
        !shortcut.hasPrefix("-") &&
        shortcut == shortcut.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !containsForbiddenTextCharacters(shortcut)
    }

    static func website(_ text: String) -> URL? {
        guard text.utf8.count <= 2048, !text.contains("\\"),
              text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !containsForbiddenTextCharacters(text) else { return nil }
        let lower = text.lowercased()
        let prefixLength: Int
        if lower.hasPrefix("https://") { prefixLength = 8 }
        else if lower.hasPrefix("http://") { prefixLength = 7 }
        else { return nil }
        let afterScheme = text.dropFirst(prefixLength)
        let authority = afterScheme.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        guard !authority.isEmpty, !authority.contains("@") else { return nil }
        let portSubstring: Substring?
        if authority.hasPrefix("[") {
            guard let closeBracket = authority.firstIndex(of: "]") else { return nil }
            let rest = authority[authority.index(after: closeBracket)...]
            if rest.isEmpty {
                portSubstring = nil
            } else if rest.hasPrefix(":") {
                portSubstring = rest.dropFirst()
            } else {
                return nil
            }
        } else if let colon = authority.firstIndex(of: ":") {
            let rest = authority[authority.index(after: colon)...]
            guard !rest.contains(":") else { return nil }
            portSubstring = rest
        } else {
            portSubstring = nil
        }
        if let portSubstring, !portSubstring.isEmpty {
            guard portSubstring.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let parsedPort = Int(portSubstring),
                  (1...65535).contains(parsedPort) else { return nil }
        }
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              components.user == nil, components.password == nil,
              let host = components.host, !host.isEmpty else { return nil }
        if let port = components.port {
            guard (1...65535).contains(port) else { return nil }
        }
        if host.contains("[") || host.contains("]") {
            guard host.hasPrefix("["), host.hasSuffix("]") else { return nil }
            let inner = String(host.dropFirst().dropLast())
            var address = in6_addr()
            guard inner.withCString({ inet_pton(AF_INET6, $0, &address) }) == 1 else { return nil }
        }
        guard let url = StudioStore.allowedURL(text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    var valid: Bool {
        apps.count <= 12 && websites.count <= 20 &&
        (!apps.isEmpty || !websites.isEmpty || !shortcut.isEmpty || newDesktop == true) &&
        Set(apps).count == apps.count && Set(websites).count == websites.count &&
        apps.allSatisfy { id in
            id.utf8.count <= 255 && id.range(of: "\\A[A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)*\\z", options: .regularExpression) != nil
        } && websites.allSatisfy { Self.website($0) != nil } &&
        Self.isValidShortcut(shortcut)
    }

    static func parse(_ raw: Any?) -> LaunchSession? {
        guard let dictionary = raw as? [String: Any],
              JSONSerialization.isValidJSONObject(dictionary),
              Set(dictionary.keys).isSubset(of: ["apps", "websites", "shortcut", "newDesktop"]),
              !(dictionary["newDesktop"] is NSNull),
              let data = try? JSONSerialization.data(withJSONObject: dictionary),
              let session = try? JSONDecoder().decode(Self.self, from: data),
              session.valid else { return nil }
        return session
    }

    static var isReviewing = false
    private static var isPresentingWarning = false
    private static var warningScheduled = false
    private static var pendingWarnings: [String] = []

    private static func warn(_ message: String) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { warn(message) }
            return
        }
        let cleaned = safeDisplayText(message)
        if !cleaned.isEmpty, !pendingWarnings.contains(cleaned) {
            pendingWarnings.append(cleaned)
        }
        scheduleWarningPresentation()
    }

    private static func scheduleWarningPresentation() {
        guard !isPresentingWarning, !isReviewing, !warningScheduled, !pendingWarnings.isEmpty else { return }
        warningScheduled = true
        DispatchQueue.main.async { presentPendingWarnings() }
    }

    private static func presentPendingWarnings() {
        warningScheduled = false
        guard !isPresentingWarning, !isReviewing, !pendingWarnings.isEmpty else { return }
        isPresentingWarning = true
        defer {
            isPresentingWarning = false
            scheduleWarningPresentation()
        }
        let messages = pendingWarnings
        pendingWarnings.removeAll()
        let alert = NSAlert()
        alert.messageText = "Session needs attention"
        alert.informativeText = messages.joined(separator: "\n\n")
        // Show it on the Desktop in use first, so activating Brim doesn't switch to one with its other windows.
        alert.layout()
        alert.window.collectionBehavior.insert(.moveToActiveSpace)
        alert.window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    var approvalKey: String? {
        let canonical = LaunchSession(
            apps: apps,
            websites: websites,
            shortcut: shortcut,
            newDesktop: newDesktop == true ? true : nil
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(canonical) else { return nil }
        return "approvedSession." + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // Approvals are local to this Mac and never travel with exported workspaces.
    private func approved(review: Bool) -> Bool {
        guard let key = approvalKey else { return false }
        if !review && UserDefaults.standard.bool(forKey: key) { return true }
        guard !Self.isReviewing, !Self.isPresentingWarning else { return false }
        Self.isReviewing = true
        defer {
            Self.isReviewing = false
            Self.scheduleWarningPresentation()
        }
        let alert = NSAlert()
        alert.messageText = "Allow this session on this Mac?"
        alert.informativeText = "Review these destinations. Future taps will run this combination immediately."
        var lines = shortcut.isEmpty ? [] : ["Apple Shortcut: " + Self.safeDisplayText(shortcut)]
        if newDesktop == true { lines.insert("Create and switch to a new Desktop", at: 0) }
        lines += apps.map { id in
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let name = Self.safeDisplayText(url.deletingPathExtension().lastPathComponent)
                let path = Self.safeDisplayText(url.path)
                return "App: \(name) (\(path))"
            }
            return "App (not installed): \(Self.safeDisplayText(id))"
        }
        lines += websites.map { Self.safeDisplayText($0) }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: 170))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame: scroll.contentView.bounds)
        text.isEditable = false
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        text.string = lines.joined(separator: "\n")
        scroll.documentView = text
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Allow & Run")
        NotchApprovalHold.begin()
        defer { NotchApprovalHold.end() }
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    func launch(review: Bool = false) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.launch(review: review) }
            return
        }
        guard valid, approved(review: review) else { return }
        if newDesktop == true {
            Task { @MainActor in
                let desktopsBefore = DesktopWindows.allDesktops()
                // Windows are only ever closed on a Mac where Brim can't move them.
                let preCapturedPIDs = DesktopWindows.canMove ? [] : self.apps
                    .filter { Self.singleWindowReopenBundleIDs.contains($0) }
                    .compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.processIdentifier }
                let preCapturedCloseButtons = await SessionDesktop.captureSafeCloseButtons(for: preCapturedPIDs)
                SessionDesktop.create {
                    await self.openDestinationsOnNewDesktop(
                        desktopsBefore: desktopsBefore,
                        preCapturedCloseButtons: preCapturedCloseButtons
                    )
                }
            }
        } else {
            openDestinations()
        }
    }

    /// Single-window apps that stay running safely with no data loss when their window is closed. Only used
    /// where a window can't be moved, so they can reopen on the new Desktop without switching back.
    private static let singleWindowReopenBundleIDs: Set<String> = [
        "com.spotify.client",
        "com.apple.Music",
        "com.apple.podcasts",
        "com.hnc.Discord",
        "com.tinyspeck.slackmacgap",
        "net.whatsapp.WhatsApp",
        "ru.keepcoder.Telegram",
        "com.apple.MobileSMS",
        "com.apple.iCal",
        "com.apple.reminders",
        "com.apple.Notes",
        "notion.id",
        "com.apple.systempreferences",
        "com.apple.AppStore"
    ]

    private static let chromiumBrowserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary",
        "com.google.Chrome.dev",
        "com.brave.Browser",
        "com.brave.Browser.beta",
        "com.brave.Browser.nightly",
        "com.microsoft.edgemac",
        "com.microsoft.edgemac.Beta",
        "com.microsoft.edgemac.Dev",
        "com.microsoft.edgemac.Canary",
        "com.vivaldi.Vivaldi",
        "com.vivaldi.Vivaldi.snapshot",
        "com.operasoftware.Opera",
        "com.operasoftware.OperaGX",
        "org.chromium.Chromium",
        "company.thebrowser.Browser"
    ]

    private static let newWindowEditorBundleIDs: Set<String> = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
        "com.exafunction.windsurf",
        "com.visualstudio.code.oss"
    ]

    private func runShortcutIfNeeded(missing: inout [String]) {
        guard !shortcut.isEmpty else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        task.arguments = ["run", shortcut]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { process in
            if process.terminationStatus != 0 {
                Self.warn("Could not complete “\(Self.safeDisplayText(self.shortcut))”. Check its name and run it once in Shortcuts to review permissions.")
            }
        }
        do { try task.run() } catch { missing.append(shortcut) }
    }

    private static func runBundleExecutable(at appURL: URL, arguments: [String]) -> Bool {
        guard let executableURL = Bundle(url: appURL)?.executableURL else { return false }
        let task = Process()
        task.executableURL = executableURL
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            return true
        } catch {
            return false
        }
    }

    @MainActor
    private static func waitForNewOnScreenWindow(pid: pid_t, above baseline: Int, timeoutSeconds: Double) async -> Bool {
        let iterations = max(1, Int((timeoutSeconds / 0.1).rounded(.up)))
        for _ in 0..<iterations {
            if SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: true) > baseline {
                return true
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: true) > baseline
    }

    @MainActor
    private static func waitForLaunchedAppsOnScreen(_ bundleIDs: [String], timeoutSeconds: Double) async {
        guard !bundleIDs.isEmpty else { return }
        let iterations = max(1, Int((timeoutSeconds / 0.12).rounded(.up)))
        for _ in 0..<iterations {
            let allVisible = bundleIDs.allSatisfy { id in
                NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
                    SessionDesktop.hasOnScreenWindow(pid: $0.processIdentifier)
                }
            }
            if allVisible { return }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
    }

    /// The one sentence shown when an open app couldn't be brought over.
    static func notMovedMessage(_ names: [String], fullScreen: Bool) -> String {
        let list = names.count > 2
            ? names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
            : names.joined(separator: " and ")
        let reason = fullScreen ? " because \(names.count == 1 ? "it’s" : "they’re") in full screen" : ""
        return "Couldn’t move \(list) to the new Desktop\(reason)."
    }

    private struct ChosenApp {
        let id: String
        let url: URL
        let wasRunning: Bool
        var arrival = DesktopWindows.Arrival.arrived

        var name: String { url.deletingPathExtension().lastPathComponent }
        var pids: [pid_t] { NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier) }
    }

    @MainActor
    private static func bring(_ entry: ChosenApp, to target: UInt64?) async -> DesktopWindows.Arrival {
        var result = DesktopWindows.Arrival.arrived
        for pid in entry.pids {
            let arrival = await DesktopWindows.bring(pid: pid, to: target)
            SessionDesktop.logSessionStep("App \(entry.id): move to new Desktop -> \(arrival)")
            if arrival != .arrived { result = arrival }
        }
        return result
    }

    private static func isShowing(_ entry: ChosenApp) -> Bool {
        entry.pids.contains { SessionDesktop.hasOnScreenWindow(pid: $0) }
    }

    @MainActor
    private static func waitUntilShowing(_ entry: ChosenApp, timeoutSeconds: Double) async -> Bool {
        for _ in 0..<max(1, Int((timeoutSeconds / 0.1).rounded(.up))) {
            if isShowing(entry) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return isShowing(entry)
    }

    private static func open(_ url: URL, activates: Bool = true) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activates
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error { warn(error.localizedDescription) }
        }
    }

    /// Shows an app on the new Desktop once its windows are there. False if it has to stay behind.
    @MainActor
    private static func show(_ entry: ChosenApp, closeButtons: [pid_t: [AXUIElement]]) async -> Bool {
        for pid in entry.pids { NSRunningApplication(processIdentifier: pid)?.unhide() }
        if entry.arrival == .arrived {
            // Nothing is left on another Desktop, so this can't switch away. It reopens a closed window here.
            open(entry.url)
            if await waitUntilShowing(entry, timeoutSeconds: 1.5) { return true }
            // Some apps, Spotify among them, ignore the first request after their window was closed.
            open(entry.url)
            if await waitUntilShowing(entry, timeoutSeconds: 1.5) { return true }
        } else if isShowing(entry) {
            return true
        }

        // Ask for a new window, without activating an app whose windows are somewhere else. Not for one
        // that was only just launched: it is still starting and would end up with two.
        guard entry.wasRunning, let pid = entry.pids.first else { return false }
        if await SessionDesktop.openNewWindowViaMenu(pid: pid),
           await waitUntilShowing(entry, timeoutSeconds: 1.5) {
            SessionDesktop.logSessionStep("App \(entry.id): AX New Window succeeded")
            return true
        }
        if chromiumBrowserBundleIDs.contains(entry.id) || newWindowEditorBundleIDs.contains(entry.id),
           runBundleExecutable(at: entry.url, arguments: ["--new-window"]),
           await waitUntilShowing(entry, timeoutSeconds: 1.5) {
            SessionDesktop.logSessionStep("App \(entry.id): CLI --new-window succeeded")
            return true
        }
        // Without a way to move windows: close and reopen apps that lose nothing that way.
        guard !DesktopWindows.canMove, singleWindowReopenBundleIDs.contains(entry.id) else { return false }
        let closed = await SessionDesktop.closeWindowsForReopen(pid: pid, preCapturedCloseButtons: closeButtons[pid] ?? [])
        SessionDesktop.logSessionStep("App \(entry.id): closeWindowsForReopen -> \(closed)")
        guard closed else { return false }
        for _ in 0..<14 {
            if SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: false) == 0 { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        open(entry.url)
        if await waitUntilShowing(entry, timeoutSeconds: 1.5) { return true }
        open(entry.url)
        return await waitUntilShowing(entry, timeoutSeconds: 1.5)
    }

    @MainActor
    private func openDestinationsOnNewDesktop(desktopsBefore: Set<UInt64>, preCapturedCloseButtons: [pid_t: [AXUIElement]]) async {
        let workspace = NSWorkspace.shared
        let target = DesktopWindows.newDesktop(since: desktopsBefore)
        var missing = [String]()
        runShortcutIfNeeded(missing: &missing)

        let validURLs = websites.compactMap { address -> URL? in
            if let url = Self.website(address) { return url }
            missing.append(address)
            return nil
        }
        let browserURL = validURLs.first.flatMap { workspace.urlForApplication(toOpen: $0) }
        let browserBundleID = browserURL.flatMap { Bundle(url: $0)?.bundleIdentifier }

        // Step 1: move the windows of apps that are already open. Nothing is activated yet, because
        // activating an app whose windows are on another Desktop switches away from the new one.
        var chosen = [ChosenApp]()
        for id in apps {
            guard let url = workspace.urlForApplication(withBundleIdentifier: id) else {
                missing.append(id)
                continue
            }
            var entry = ChosenApp(id: id, url: url,
                                  wasRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty)
            if entry.wasRunning { entry.arrival = await Self.bring(entry, to: target) }
            chosen.append(entry)
        }

        // The website step opens the default browser itself, so it isn't launched or reopened twice.
        let isBrowser = { (entry: ChosenApp) in !validURLs.isEmpty && entry.id == browserBundleID }

        // Step 2: launch the rest, then fetch any window macOS put back on an old Desktop.
        let launching = chosen.filter { !$0.wasRunning && !isBrowser($0) }
        for entry in launching { Self.open(entry.url, activates: false) }
        await Self.waitForLaunchedAppsOnScreen(launching.map(\.id), timeoutSeconds: 2.5)

        // Step 3: bring each app forward on the new Desktop.
        var notMoved = [ChosenApp]()
        for var entry in chosen where !isBrowser(entry) {
            if !entry.wasRunning { entry.arrival = await Self.bring(entry, to: target) }
            let shown = await Self.show(entry, closeButtons: preCapturedCloseButtons)
            // A newly launched app with no window yet is most likely still starting.
            if !shown, entry.wasRunning { notMoved.append(entry) }
        }

        // Step 4: open websites in a new browser window on the new Desktop.
        if !validURLs.isEmpty {
            if let browserURL, let browserBundleID {
                await Self.openWebsitesInNewWindow(
                    validURLs,
                    browserURL: browserURL,
                    browserBundleID: browserBundleID,
                    target: target
                )
                notMoved += chosen.filter { isBrowser($0) && $0.wasRunning && $0.arrival != .arrived && !Self.isShowing($0) }
            } else if let browserURL {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                workspace.open(validURLs, withApplicationAt: browserURL, configuration: config) { _, error in
                    if let error { Self.warn(error.localizedDescription) }
                }
            } else {
                for url in validURLs where !workspace.open(url) {
                    missing.append(url.absoluteString)
                }
            }
        }

        if !notMoved.isEmpty {
            Self.warn(Self.notMovedMessage(notMoved.map(\.name), fullScreen: notMoved.allSatisfy { $0.arrival == .fullScreen }))
        }
        if !missing.isEmpty { Self.warn("Could not open " + missing.joined(separator: ", ")) }
    }

    @MainActor
    private static func openWebsitesInNewWindow(
        _ urls: [URL],
        browserURL: URL,
        browserBundleID: String,
        target: UInt64?
    ) async {
        let workspace = NSWorkspace.shared
        func openLinks(activates: Bool = true) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = activates
            workspace.open(urls, withApplicationAt: browserURL, configuration: config) { _, error in
                if let error { warn(error.localizedDescription) }
            }
        }
        guard let runningBrowser = NSRunningApplication.runningApplications(withBundleIdentifier: browserBundleID).first,
              SessionDesktop.hasAnyNormalWindow(pid: runningBrowser.processIdentifier) else {
            // Not running, or no window anywhere: opening the links makes a new window on this Desktop.
            openLinks()
            // A browser restoring its last session may put that window back on an old Desktop.
            for _ in 0..<25 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if let browser = NSRunningApplication.runningApplications(withBundleIdentifier: browserBundleID).first,
                   SessionDesktop.hasAnyNormalWindow(pid: browser.processIdentifier) {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    _ = await DesktopWindows.bring(pid: browser.processIdentifier, to: target)
                    break
                }
            }
            return
        }

        let pid = runningBrowser.processIdentifier
        runningBrowser.unhide()
        let onScreenBefore = SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: true)

        // Primary path for ALL already-running browsers (Firefox, Safari, Chrome, Brave, Edge, Arc, etc.):
        // trigger File -> New Window inside the already-running browser via Accessibility so no second
        // browser binary is ever spawned (avoids Firefox "Profile Missing" / profile lock dialogs).
        if await SessionDesktop.openNewWindowViaMenu(pid: pid),
           await waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 2.0) {
            SessionDesktop.logSessionStep("Browser \(browserBundleID): AX New Window succeeded")
            try? await Task.sleep(nanoseconds: 250_000_000)
            openLinks()
            return
        }

        // Secondary path for Chromium browsers if the menu item was unavailable.
        if chromiumBrowserBundleIDs.contains(browserBundleID) {
            if runBundleExecutable(at: browserURL, arguments: ["--new-window"] + urls.map(\.absoluteString)) {
                if await waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 2.0) {
                    SessionDesktop.logSessionStep("Browser \(browserBundleID): CLI --new-window succeeded")
                    return
                }
            }
        }

        // Last resort so the links still open. With no window here, stay put and say where they went.
        SessionDesktop.logSessionStep("Browser \(browserBundleID): falling back to workspace.open")
        let here = SessionDesktop.hasOnScreenWindow(pid: pid)
        openLinks(activates: here)
        if !here {
            warn("Your websites opened in \(browserURL.deletingPathExtension().lastPathComponent) on another Desktop.")
        }
    }

#if STUDIO_SELF_TEST
    static func runDesktopChecks() {
        let layout = DesktopWindows.Layout(current: 9, desktops: [1, 2, 9], fullScreen: [5])
        func window(_ id: UInt32, _ desktops: [UInt64], fullSize: Bool = true) -> DesktopWindows.Window {
            DesktopWindows.Window(id: id, desktops: desktops, isFullSize: fullSize)
        }
        // Windows on old Desktops move, including a closed one kept by its app. Never shown, already
        // here, on every Desktop or on another display: left alone.
        let plan = DesktopWindows.plan(
            [window(1, [1]), window(2, [2], fullSize: false), window(3, []), window(4, [9]),
             window(5, [1, 9]), window(6, [77])], target: 9, layout: layout)
        precondition(plan.move == [1, 2] && !plan.fullScreen)
        precondition(DesktopWindows.plan([window(7, [5])], target: 9, layout: layout) == ([], true))
        precondition(!DesktopWindows.plan([window(8, [5], fullSize: false)], target: 9, layout: layout).fullScreen)
        precondition(notMovedMessage(["Spotify"], fullScreen: false) == "Couldn’t move Spotify to the new Desktop.")
        precondition(notMovedMessage(["Spotify", "Notes", "Music"], fullScreen: true)
            == "Couldn’t move Spotify, Notes and Music to the new Desktop because they’re in full screen.")
    }
#endif

    private func openDestinations() {
        let workspace = NSWorkspace.shared
        var missing = [String]()
        runShortcutIfNeeded(missing: &missing)
        for id in apps {
            guard let url = workspace.urlForApplication(withBundleIdentifier: id) else {
                missing.append(id)
                continue
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            workspace.openApplication(at: url, configuration: config) { _, error in
                if let error { Self.warn(error.localizedDescription) }
            }
        }
        let validURLs = websites.compactMap { address -> URL? in
            if let url = Self.website(address) { return url }
            missing.append(address)
            return nil
        }
        if !validURLs.isEmpty {
            if let first = validURLs.first, let browserURL = workspace.urlForApplication(toOpen: first) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                workspace.open(validURLs, withApplicationAt: browserURL, configuration: config) { _, error in
                    if let error { Self.warn(error.localizedDescription) }
                }
            } else {
                for url in validURLs where !workspace.open(url) {
                    missing.append(url.absoluteString)
                }
            }
        }
        if !missing.isEmpty { Self.warn("Could not open " + missing.joined(separator: ", ")) }
    }
}
