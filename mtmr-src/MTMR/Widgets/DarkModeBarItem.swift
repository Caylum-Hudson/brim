import Cocoa

class DarkModeBarItem: CustomButtonTouchBarItem, Widget {
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.kind = .toggle(isOn: DarkMode.isEnabled)
        readout.symbol = DarkMode.isEnabled ? "moon.fill" : "sun.max.fill"
        readout.name = DarkMode.isEnabled ? "Dark" : "Light"
        return readout
    }

    static var name: String = "darkmode"
    static var identifier: String = "com.toxblh.mtmr.darkmode"

    private var themeObserver: NSObjectProtocol?
    private var openObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        isBordered = false
        setWidth(value: 38)

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in self?.DarkModeToggle() })

        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
            self.themeObserver = nil
        }
        if let openObserver {
            NotificationCenter.default.removeObserver(openObserver)
            self.openObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    /// Tests stand in for this, so a check never changes the Mac's appearance.
    static var switchAppearance: (Bool) -> Int? = isSelfTestBuild ? { _ in nil } : { DarkMode.toggle(force: $0) }

    func DarkModeToggle() {
        let targetState = !DarkMode.isEnabled
        let switchAppearance = Self.switchAppearance
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let errorNumber = switchAppearance(targetState)
            DispatchQueue.main.async {
                self?.refresh()
                if let errorNumber { Self.problem(errorNumber: errorNumber).show() }
            }
        }
    }

    private static func problem(errorNumber: Int) -> ProblemAlert {
        // macOS doesn't let Brim control System Events.
        guard errorNumber == -1743 else {
            return ProblemAlert(title: "Dark Mode Didn’t Change",
                                message: "macOS couldn’t switch the appearance. Try again, or change it in System Settings → Appearance.")
        }
        return ProblemAlert(title: "Brim Can’t Switch Dark Mode",
                            message: "Turn on System Events for Brim in System Settings → Privacy & Security → Automation.",
                            buttons: [("Open Settings", { StudioPermissions.openPrivacySettings("Automation") }), ("Cancel", nil)])
    }

    @objc func refresh() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refresh() }
            return
        }
        let enabled = DarkMode.isEnabled
        let symbolName = enabled ? "moon.fill" : "sun.max.fill"
        let fallbackName = enabled ? "dark-mode-on" : "dark-mode-off"
        if let symbolImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: enabled ? "Dark Mode On" : "Dark Mode Off") {
            symbolImage.size = NSSize(width: 20, height: 20)
            symbolImage.isTemplate = true
            image = symbolImage
        } else {
            image = StudioControlStyle.image("darkMode", fallback: NSImage(named: fallbackName))
        }
    }
}


struct DarkMode {
    private static let prefix = "tell application \"System Events\" to tell appearance preferences to"

    static var isEnabled: Bool {
        get {
            if let app = NSApp {
                return app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            }
            return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        }
        set {
            toggle(force: newValue)
        }
    }

    /// Returns the AppleScript error number when macOS didn't switch.
    @discardableResult
    static func toggle(force: Bool? = nil) -> Int? {
        let value = force.map(String.init) ?? "not dark mode"
        return executeAppleScript("\(prefix) set dark mode to \(value)").errorNumber
    }
}

func runAppleScript(_ source: String) -> String? {
    executeAppleScript(source).output
}

private func executeAppleScript(_ source: String) -> (output: String?, errorNumber: Int?) {
    var error: NSDictionary?
    guard let script = NSAppleScript(source: source) else { return (nil, -1) }
    let descriptor = script.executeAndReturnError(&error)
    if let error {
        return (nil, error[NSAppleScript.errorNumber] as? Int ?? -1)
    }
    return (descriptor.stringValue, nil)
}

