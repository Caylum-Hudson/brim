import Darwin
import Foundation

enum StudioHardware {
    /// Known Apple MacBook Pro hardware identifiers equipped with a physical Touch Bar.
    private static let touchBarModels: Set<String> = [
        "MacBookPro13,2", "MacBookPro13,3",
        "MacBookPro14,2", "MacBookPro14,3",
        "MacBookPro15,1", "MacBookPro15,2", "MacBookPro15,3", "MacBookPro15,4",
        "MacBookPro16,1", "MacBookPro16,2", "MacBookPro16,3", "MacBookPro16,4",
        "MacBookPro17,1",
        "Mac14,7",
    ]

    static let modelIdentifier: String = {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }()

    static let hasPhysicalTouchBar: Bool = touchBarModels.contains(modelIdentifier)
}

struct AppSettings {
    private static var simulatorSessionOverride: Bool?
    private static var simulatorModeSessionOverride: String?
    private static var touchBarSessionOverride: Bool?

    private static let simulatorDefaultsKey = "nz.caylum.touchbarstudio.simulator"

    private static var storedSimulatorEnabled: Bool {
        get {
            if let explicit = UserDefaults.standard.object(forKey: simulatorDefaultsKey) as? Bool {
                return explicit
            }
            // Auto-detect hardware on first launch: physical Touch Bar Macs use hardware,
            // Notch / non-Touch-Bar Macs default to the Notch Drop-Down.
            return !StudioHardware.hasPhysicalTouchBar
        }
        set {
            UserDefaults.standard.set(newValue, forKey: simulatorDefaultsKey)
            UserDefaults.standard.synchronize()
        }
    }

    @UserDefault(key: "nz.caylum.touchbarstudio.simulatorMode", defaultValue: "notch")
    private static var storedSimulatorMode: String

    static var simulatorMode: String {
        get { simulatorModeSessionOverride ?? storedSimulatorMode }
        set {
            simulatorModeSessionOverride = nil
            storedSimulatorMode = newValue
        }
    }

    @UserDefault(key: "nz.caylum.touchbarstudio.simulatorNotchStyle", defaultValue: "auto")
    static var simulatorNotchStyle: String

    /// See `NotchLook`.
    @UserDefault(key: "nz.caylum.touchbarstudio.notchLook", defaultValue: "dials")
    static var notchLook: String

    /// The look someone chose, or nil while they are on the default.
    static var savedNotchLook: String? { UserDefaults.standard.string(forKey: "nz.caylum.touchbarstudio.notchLook") }

    /// Whether the notch has ever been switched on or off by hand.
    static var hasSavedSimulatorChoice: Bool { UserDefaults.standard.object(forKey: simulatorDefaultsKey) != nil }

    /// What a new user's notch starts on. Glass needs macOS 26.
    static var newUserNotchLook: NotchLook { hasLiquidGlass ? .glass : .dials }
    /// A variable so the checks can stand in for an older Mac.
    static var hasLiquidGlass: Bool = { if #available(macOS 26.0, *) { return true }; return false }()

    /// How much Liquid Glass is dimmed, from 0 (clear) to 1. Nil follows macOS. See `NotchGlass`.
    static var glassAmount: Double? {
        get { (UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.glassAmount") as? NSNumber)?.doubleValue }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: "nz.caylum.touchbarstudio.glassAmount") }
            else { UserDefaults.standard.removeObject(forKey: "nz.caylum.touchbarstudio.glassAmount") }
        }
    }

    @UserDefault(key: "nz.caylum.touchbarstudio.simulatorTrigger", defaultValue: "hover")
    static var simulatorTrigger: String

    @UserDefault(key: "nz.caylum.touchbarstudio.simulatorHotkey", defaultValue: "optionShiftT")
    static var simulatorHotkey: String

    @UserDefault(key: "nz.caylum.touchbarstudio.simulatorHideAfterTap", defaultValue: false)
    static var simulatorHideAfterTap: Bool

    @UserDefault(key: "nz.caylum.touchbarstudio.simulatorHideInFullScreen", defaultValue: false)
    static var simulatorHideInFullScreen: Bool

    @UserDefault(key: "nz.caylum.touchbarstudio.touchBarEnabled", defaultValue: true)
    private static var storedTouchBarEnabled: Bool

    static var simulatorEnabled: Bool {
        get { simulatorSessionOverride ?? storedSimulatorEnabled }
        set {
            simulatorSessionOverride = nil
            storedSimulatorEnabled = newValue
        }
    }

    static var touchBarEnabled: Bool {
        get { touchBarSessionOverride ?? storedTouchBarEnabled }
        set {
            touchBarSessionOverride = nil
            storedTouchBarEnabled = newValue
        }
    }

    static func enableSimulatorForSessionOnly() {
        simulatorSessionOverride = true
        touchBarSessionOverride = true
    }

    static func setSimulatorEnabledForSessionOnly(_ enabled: Bool) {
        simulatorSessionOverride = enabled
    }

    static func setSimulatorModeForSessionOnly(_ mode: String) {
        simulatorModeSessionOverride = mode
    }

    static func clearSessionOverrides() {
        simulatorSessionOverride = nil
        simulatorModeSessionOverride = nil
        touchBarSessionOverride = nil
    }

    // Legacy dial definitions may still be decoded from older files.
    static var customResolveInteractionAllowed: Bool { false }

    @UserDefault(key: "com.toxblh.mtmr.settings.showControlStrip", defaultValue: false)
    static var showControlStripState: Bool

    /// Native Control Strip preservation uses the compact custom modal. An
    /// expanded native volume or brightness slider temporarily takes the
    /// full bar and returns to this preference when dismissed.
    static func shouldUseCompactControlStripPresentation(keepControlStrip: Bool, sliderExpanded: Bool) -> Bool {
        return keepControlStrip && !sliderExpanded
    }
    
    @UserDefault(key: "com.toxblh.mtmr.settings.hapticFeedback", defaultValue: true)
    static var hapticFeedbackState: Bool
    
    @UserDefault(key: "com.toxblh.mtmr.settings.multitouchGestures", defaultValue: true)
    static var multitouchGestures: Bool
    
    @UserDefault(key: "com.toxblh.mtmr.blackListedApps", defaultValue: [])
    static var blacklistedAppIds: [String]
    
    @UserDefault(key: "com.toxblh.mtmr.dock.persistent", defaultValue: [])
    static var dockPersistentAppIds: [String]
}

@propertyWrapper
struct UserDefault<T> {
    let key: String
    let defaultValue: T
    var wrappedValue: T {
        get {
            return UserDefaults.standard.object(forKey: key) as? T ?? defaultValue
        }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            UserDefaults.standard.synchronize()
        }
    }
}
