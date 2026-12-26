import Cocoa
import ApplicationServices
import CoreGraphics

/// Self-test builds use stand-ins for anything that would show on screen or change the Mac.
/// A constant rather than `#if` around each one, so every build compiles both.
#if STUDIO_SELF_TEST
let isSelfTestBuild = true
#else
let isSelfTestBuild = false
#endif

/// Check permission silently. Opening settings is always an explicit user action.
enum StudioPermissions {
    static var keyboardAccess: Bool { AXIsProcessTrusted() }

    /// Read-only preflight values from this process. Neither check prompts or posts input.
    static var statusFields: [String: Any] {
        let accessibilityTrusted = AXIsProcessTrusted()
        return [
            "keyboardAccess": accessibilityTrusted, // Compatibility for existing clients.
            "accessibilityTrusted": accessibilityTrusted,
            "eventPostingAllowed": CGPreflightPostEventAccess()
        ]
    }

    /// Tests stand in for these, so a check can't show a prompt, reset access or open Settings.
    static var isAccessibilityTrusted: () -> Bool = { AXIsProcessTrusted() }
    static var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    static var requestAccessibility: (@escaping () -> Void) -> Void = isSelfTestBuild ? { $0() } : { systemAccessibilityRequest(done: $0) }
    static var openURL: (URL) -> Void = isSelfTestBuild ? { _ in } : { NSWorkspace.shared.open($0) }
    private static var isPreparingRequest = false
    private static var lastBlockedPressRequest: TimeInterval?

    /// The system's own request, with its button to System Settings. Only for a click that needs it.
    static func askForAccessibility() {
        guard !isAccessibilityTrusted(), !isPreparingRequest else { return }
        isPreparingRequest = true
        requestAccessibility { isPreparingRequest = false }
    }

    private static func systemAccessibilityRequest(done: @escaping () -> Void) {
        clearOutdatedAccess {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            done()
        }
    }

    /// A key or media button the user pressed. While macOS blocks it, ask for access instead of doing nothing.
    static func sendUserKey(_ action: () -> Void) {
        if !performKeyboardAction(isTrusted: isAccessibilityTrusted, action) { askAfterBlockedPress() }
    }

    /// Swipes and held buttons repeat, so ask at most once every ten seconds.
    private static func askAfterBlockedPress() {
        guard Thread.isMainThread else { return DispatchQueue.main.async(execute: askAfterBlockedPress) }
        let now = uptime()
        if let last = lastBlockedPressRequest, now - last < 10 { return }
        guard !isPreparingRequest else { return }
        lastBlockedPressRequest = now
        askForAccessibility()
    }

    /// Privacy & Security, at one of its pages.
    static func openPrivacySettings(_ page: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(page)") else { return }
        openURL(url)
    }

    /// After an update, macOS can keep the last version's entry: its switch looks on but does nothing.
    /// Removing Brim's own entry lets the request add this version, so only the switch is left to turn on.
    private static func clearOutdatedAccess(then ask: @escaping () -> Void) {
        guard let app = Bundle.main.bundleIdentifier else { return ask() }
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", app]
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        reset.terminationHandler = { _ in DispatchQueue.main.async(execute: ask) }
        do { try reset.run() } catch { ask() }
    }

    /// Accessibility settings, or the request itself while Brim isn't allowed yet.
    static func openSettings() -> Bool {
        guard AXIsProcessTrusted() else { askForAccessibility(); return true }
        guard let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// Never synthesize input while macOS considers this build untrusted.
    @discardableResult
    static func performKeyboardAction(isTrusted: () -> Bool = { AXIsProcessTrusted() }, _ action: () -> Void) -> Bool {
        guard isTrusted() else { return false }
        action()
        return true
    }
}

/// A short alert for a click that couldn't do its job, with a button that helps when there is one.
struct ProblemAlert {
    let title: String
    let message: String
    /// The first is the default. A button without an action only closes the alert.
    var buttons: [(title: String, action: (() -> Void)?)] = [("OK", nil)]

    /// Tests stand in for this, so a check can't show an alert.
    static var presenter: (ProblemAlert) -> Void = isSelfTestBuild ? { _ in } : { runModal($0) }

    func show() {
        guard Thread.isMainThread else { return DispatchQueue.main.async { show() } }
        Self.presenter(self)
    }

    private static func runModal(_ problem: ProblemAlert) {
        // After the click that asked for it has finished.
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = problem.title
            alert.informativeText = problem.message
            for (index, button) in problem.buttons.enumerated() {
                let added = alert.addButton(withTitle: button.title)
                if index > 0, button.title == "OK" { added.keyEquivalent = "\u{1b}" }
            }
            NSApp.activate(ignoringOtherApps: true)
            let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if problem.buttons.indices.contains(index) { problem.buttons[index].action?() }
        }
    }
}
