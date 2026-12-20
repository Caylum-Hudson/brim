import Cocoa

class DarkModeBarItem: CustomButtonTouchBarItem, Widget {
    static var name: String = "darkmode"
    static var identifier: String = "com.toxblh.mtmr.darkmode"

    private var timer: Timer?
    private var themeObserver: NSObjectProtocol?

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

        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.refresh()
        }

        refresh()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
        timer = nil
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
            self.themeObserver = nil
        }
    }

    func DarkModeToggle() {
        let targetState = !DarkMode.isEnabled
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            DarkMode.toggle(force: targetState)
            DispatchQueue.main.async {
                self?.refresh()
            }
        }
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

    static func toggle(force: Bool? = nil) {
        let value = force.map(String.init) ?? "not dark mode"
        _ = runAppleScript("\(prefix) set dark mode to \(value)")
    }
}

func runAppleScript(_ source: String) -> String? {
    var error: NSDictionary?
    guard let script = NSAppleScript(source: source) else { return nil }
    let descriptor = script.executeAndReturnError(&error)
    if error != nil {
        return nil
    }
    return descriptor.stringValue
}

