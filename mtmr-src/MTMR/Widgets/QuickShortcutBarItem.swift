import Cocoa
import CryptoKit

final class QuickShortcutBarItem: CustomButtonTouchBarItem {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.name = title
        return readout
    }

    private static let maxVisibleTitleCharacters = 16
    private let shortcut: String

    private static func clippedLabel(_ text: String) -> String {
        guard text.count > maxVisibleTitleCharacters else { return text }
        return String(text.prefix(maxVisibleTitleCharacters - 1)) + "…"
    }

    init(identifier: NSTouchBarItem.Identifier, shortcut: String, title: String? = nil) {
        self.shortcut = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawDisplayTitle: String
        if !trimmedTitle.isEmpty {
            rawDisplayTitle = LaunchSession.safeDisplayText(trimmedTitle)
        } else if !self.shortcut.isEmpty {
            rawDisplayTitle = LaunchSession.safeDisplayText(self.shortcut)
        } else {
            rawDisplayTitle = "Shortcut"
        }
        let displayTitle = Self.clippedLabel(rawDisplayTitle)

        super.init(identifier: identifier, title: displayTitle)
        isBordered = true

        let fallbackImage = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Shortcut")
        fallbackImage?.isTemplate = true
        image = StudioControlStyle.image("quickShortcut", fallback: fallbackImage)

        let safeName = LaunchSession.safeDisplayText(self.shortcut)
        view.setAccessibilityLabel(safeName.isEmpty ? "Shortcut" : "Run Shortcut: \(safeName)")
        view.toolTip = safeName.isEmpty ? "Shortcut (not configured)" : "Run Apple Shortcut: \(safeName)"

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.runShortcut()
        })
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func approvalKey(for shortcut: String) -> String {
        let digest = SHA256.hash(data: Data(shortcut.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return "approvedQuickShortcut." + digest
    }

    private func isApproved() -> Bool {
        let key = Self.approvalKey(for: shortcut)
        if UserDefaults.standard.bool(forKey: key) {
            return true
        }
        guard !LaunchSession.isReviewing else { return false }
        LaunchSession.isReviewing = true
        defer { LaunchSession.isReviewing = false }

        let safeShortcut = LaunchSession.safeDisplayText(shortcut)
        let alert = NSAlert()
        alert.messageText = "Allow this shortcut on this Mac?"
        alert.informativeText = "Review this Apple Shortcut before running it. Future taps will run it immediately."

        let text = NSTextField(labelWithString: "Apple Shortcut: \(safeShortcut)")
        text.lineBreakMode = .byTruncatingTail
        alert.accessoryView = text

        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Allow & Run")

        NotchApprovalHold.begin()
        defer { NotchApprovalHold.end() }
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else {
            return false
        }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    private func runShortcut() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.runShortcut()
            }
            return
        }

        guard !shortcut.isEmpty, LaunchSession.isValidShortcut(shortcut) else {
            Self.presentWarning("This shortcut name is invalid or empty.")
            return
        }
        guard isApproved() else { return }

        let shortcutName = shortcut
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        task.arguments = ["run", shortcutName]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { process in
            if process.terminationStatus != 0 {
                let safeName = LaunchSession.safeDisplayText(shortcutName)
                Self.presentWarning("Could not complete “\(safeName)”. Check its name and run it once in Shortcuts to review permissions.")
            }
        }

        do {
            try task.run()
        } catch {
            let safeName = LaunchSession.safeDisplayText(shortcutName)
            Self.presentWarning("Could not run “\(safeName)”. Make sure Apple Shortcuts is available on this Mac.")
        }
    }

    private static func presentWarning(_ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Shortcut Unavailable"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
