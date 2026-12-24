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
                let preCapturedPIDs = self.apps
                    .filter { Self.singleWindowReopenBundleIDs.contains($0) }
                    .compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.processIdentifier }
                let preCapturedCloseButtons = await SessionDesktop.captureSafeCloseButtons(for: preCapturedPIDs)
                SessionDesktop.create {
                    await self.openDestinationsOnNewDesktop(preCapturedCloseButtons: preCapturedCloseButtons)
                }
            }
        } else {
            openDestinations()
        }
    }

    /// Single-window apps that stay running safely with no data loss when their window is closed,
    /// allowing them to reopen cleanly on the newly created Desktop without swooshing back.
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

    @MainActor
    private func openDestinationsOnNewDesktop(preCapturedCloseButtons: [pid_t: [AXUIElement]]) async {
        let workspace = NSWorkspace.shared
        var missing = [String]()
        runShortcutIfNeeded(missing: &missing)

        let validURLs = websites.compactMap { address -> URL? in
            if let url = Self.website(address) { return url }
            missing.append(address)
            return nil
        }
        let browserURL = validURLs.first.flatMap { workspace.urlForApplication(toOpen: $0) }
        let browserBundleID = browserURL.flatMap { Bundle(url: $0)?.bundleIdentifier }

        // If the default browser is also listed in `apps` and we have websites to open,
        // let the dedicated new-browser-window step open it with those URLs.
        let appIDs = apps.filter { id in
            guard !validURLs.isEmpty, let browserBundleID else { return true }
            return id != browserBundleID
        }

        // Step 1: Launch apps that are not currently running first and let their windows
        // appear on the new Desktop before touching any already-running app or browser.
        var notRunningIDs: [String] = []
        var alreadyRunning: [(id: String, url: URL, app: NSRunningApplication)] = []
        for id in appIDs {
            guard let url = workspace.urlForApplication(withBundleIdentifier: id) else {
                missing.append(id)
                continue
            }
            if let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                alreadyRunning.append((id: id, url: url, app: runningApp))
            } else {
                notRunningIDs.append(id)
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                workspace.openApplication(at: url, configuration: config) { _, error in
                    if let error { Self.warn(error.localizedDescription) }
                }
            }
        }
        if !notRunningIDs.isEmpty {
            await Self.waitForLaunchedAppsOnScreen(notRunningIDs, timeoutSeconds: 2.5)
        }

        // Step 2: Open already-running apps on the new Desktop without swooshing to another Space.
        for entry in alreadyRunning {
            let pid = entry.app.processIdentifier
            let onScreenBefore = SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: true)
            let anyBefore = SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: false)
            if onScreenBefore > 0 || anyBefore == 0 {
                SessionDesktop.logSessionStep("App \(entry.id): open directly (onScreen=\(onScreenBefore), any=\(anyBefore))")
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                workspace.openApplication(at: entry.url, configuration: config) { _, error in
                    if let error { Self.warn(error.localizedDescription) }
                }
                if anyBefore == 0 {
                    _ = await Self.waitForNewOnScreenWindow(pid: pid, above: 0, timeoutSeconds: 1.5)
                }
                continue
            }

            // Try opening a fresh window in the background via Accessibility File -> New Window first
            // (never spawns a duplicate browser/app executable or triggers profile-missing dialogs).
            var openedOnNewDesktop = false
            if await SessionDesktop.openNewWindowViaMenu(pid: pid) {
                openedOnNewDesktop = await Self.waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 1.5)
                SessionDesktop.logSessionStep("App \(entry.id): AX New Window -> \(openedOnNewDesktop)")
            }
            if !openedOnNewDesktop,
               Self.chromiumBrowserBundleIDs.contains(entry.id) || Self.newWindowEditorBundleIDs.contains(entry.id) {
                if Self.runBundleExecutable(at: entry.url, arguments: ["--new-window"]) {
                    openedOnNewDesktop = await Self.waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 1.5)
                    SessionDesktop.logSessionStep("App \(entry.id): CLI --new-window -> \(openedOnNewDesktop)")
                }
            }
            // For background-safe single-window apps (e.g. Spotify, Music, Discord, Slack, Notes),
            // close the window on the previous Desktop (keeping playback/state intact) and reopen on the new Desktop.
            if !openedOnNewDesktop, Self.singleWindowReopenBundleIDs.contains(entry.id) {
                let closed = await SessionDesktop.closeWindowsForReopen(
                    pid: pid,
                    preCapturedCloseButtons: preCapturedCloseButtons[pid] ?? []
                )
                SessionDesktop.logSessionStep("App \(entry.id): closeWindowsForReopen -> \(closed)")
                if closed {
                    for _ in 0..<14 {
                        if SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: false) == 0 { break }
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    workspace.openApplication(at: entry.url, configuration: config) { _, error in
                        if let error { Self.warn(error.localizedDescription) }
                    }
                    openedOnNewDesktop = await Self.waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 1.5)
                    if !openedOnNewDesktop {
                        // CEF/Electron apps like Spotify occasionally swallow the first reopen right after closing their window; retry once.
                        workspace.openApplication(at: entry.url, configuration: config) { _, _ in }
                        openedOnNewDesktop = await Self.waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 1.5)
                    }
                    SessionDesktop.logSessionStep("App \(entry.id): reopened on new Desktop -> \(openedOnNewDesktop)")
                }
            }
        }

        // Step 3: Open websites in a brand-new browser window on the new Desktop.
        if !validURLs.isEmpty {
            if let browserURL, let browserBundleID {
                await Self.openWebsitesInNewWindow(
                    validURLs,
                    browserURL: browserURL,
                    browserBundleID: browserBundleID
                )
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

        if !missing.isEmpty { Self.warn("Could not open " + missing.joined(separator: ", ")) }
    }

    @MainActor
    private static func openWebsitesInNewWindow(
        _ urls: [URL],
        browserURL: URL,
        browserBundleID: String
    ) async {
        let workspace = NSWorkspace.shared
        guard let runningBrowser = NSRunningApplication.runningApplications(withBundleIdentifier: browserBundleID).first,
              SessionDesktop.hasAnyNormalWindow(pid: runningBrowser.processIdentifier) else {
            // Browser is not running yet (or has no open windows anywhere): opening directly creates
            // a brand-new window right on the active Desktop with all URLs as tabs.
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            workspace.open(urls, withApplicationAt: browserURL, configuration: config) { _, error in
                if let error { Self.warn(error.localizedDescription) }
            }
            return
        }

        let pid = runningBrowser.processIdentifier
        let onScreenBefore = SessionDesktop.normalWindowCount(pid: pid, onScreenOnly: true)

        // Primary path for ALL already-running browsers (Firefox, Safari, Chrome, Brave, Edge, Arc, etc.):
        // trigger File -> New Window inside the already-running browser via Accessibility so no second
        // browser binary is ever spawned (avoids Firefox "Profile Missing" / profile lock dialogs).
        if await SessionDesktop.openNewWindowViaMenu(pid: pid),
           await waitForNewOnScreenWindow(pid: pid, above: onScreenBefore, timeoutSeconds: 2.0) {
            SessionDesktop.logSessionStep("Browser \(browserBundleID): AX New Window succeeded")
            try? await Task.sleep(nanoseconds: 250_000_000)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            workspace.open(urls, withApplicationAt: browserURL, configuration: config) { _, error in
                if let error { Self.warn(error.localizedDescription) }
            }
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

        // Last-resort fallback so the user's links still open if the browser exposes no new-window path.
        SessionDesktop.logSessionStep("Browser \(browserBundleID): falling back to workspace.open")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        workspace.open(urls, withApplicationAt: browserURL, configuration: config) { _, error in
            if let error { Self.warn(error.localizedDescription) }
        }
    }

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
