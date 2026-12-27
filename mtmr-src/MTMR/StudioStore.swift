import Cocoa
import ImageIO

/// What a Mac with no saved layout shows. Someone new starts on the Everyday pack. Anyone who has
/// used Brim before stays on the layout they had. Which of the two is decided once, at the first
/// launch that asks, before Brim has written anything, and kept.
enum StartingLayout: String {
    /// Used Brim before.
    case updating
    /// New, and hasn't said which Mac this is, so the hardware answers.
    case new
    /// New, and chose the notch.
    case notch
    /// New, and chose the Touch Bar.
    case touchBar

    static let key = "nz.caylum.touchbarstudio.startingLayout"
    /// Nil until decided, as in the checks, which counts as updating.
    static var saved: StartingLayout? { UserDefaults.standard.string(forKey: key).flatMap(StartingLayout.init) }
    static var isNewUser: Bool { saved != nil && saved != .updating }
    /// A variable so the checks can stand in for a Touch Bar Mac.
    static var hasTouchBar = StudioHardware.hasPhysicalTouchBar

    /// Any setting of ours, a saved layout or the window's own storage means an earlier Brim was here.
    static func decide(defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? "nz.caylum.touchbarstudio",
                       library: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")) {
        guard defaults.string(forKey: key) == nil else { return }
        let used = defaults.persistentDomain(forName: domain)?.isEmpty == false
            || ["Application Support/TouchBarStudio", "WebKit/\(domain)"].contains {
                FileManager.default.fileExists(atPath: library.appendingPathComponent($0).path)
            }
        defaults.set((used ? StartingLayout.updating : .new).rawValue, forKey: key)
        defaults.synchronize()
    }

    /// The welcome's answer. Only someone new has a starting layout that follows it.
    static func choose(touchBar: Bool) {
        guard isNewUser else { return }
        UserDefaults.standard.set((touchBar ? StartingLayout.touchBar : .notch).rawValue, forKey: key)
    }

    static var usesEveryday: Bool { saved == .notch || saved == .new && !hasTouchBar }

    static var builtIn: [[String: Any]] {
        [["type": "timeButton", "formatTemplate": "HH:mm", "align": "left"],
         ["type": "previous"], ["type": "play"], ["type": "next"],
         ["type": "brightness", "align": "right", "width": 40],
         ["type": "volume", "align": "right", "width": 40]]
    }

    /// The same layout the Everyday starter pack makes. Studio's tests fail if the two differ.
    static var everyday: [[String: Any]]? {
        Bundle.main.url(forResource: "everyday-layout", withExtension: "json", subdirectory: "WebApp")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
    }

    static var items: [[String: Any]] { (usesEveryday ? everyday : nil) ?? builtIn }
}

final class StudioStore {
    static let shared = StudioStore()
    let directory: URL
    var file: URL { directory.appendingPathComponent("workspace.json") }
    var workspace: [String: Any] = [:]
    private(set) var workspaceLoadError: String?
    var activeProfile = "default"
    /// Weather cities saved from the notch since launch. See `keepingWeatherCities`.
    var weatherCityEdits: [WeatherCityEdit] = []
    var keepControlStrip: Bool { AppSettings.showControlStripState }
    var apiWorkspace: [String:Any] {
        var result = workspace
        var settings = result["settings"] as? [String:Any] ?? [:]
        settings["keepControlStrip"] = AppSettings.showControlStripState
        result["settings"] = settings
        return result
    }
    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/TouchBarStudio")) {
        self.directory = directory
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let data = try Data(contentsOf: file)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String:Any], Self.isWorkspace(json) else {
                workspaceLoadError = "The saved workspace is not a valid version 1 workspace."
                return
            }
            try Self.validateLayoutLimits(json)
            workspace = json
            // The look is a preference. 0.25.1 could leave a stale one here from a backup.
            if var settings = workspace["settings"] as? [String:Any] {
                settings["notchLook"] = nil
                workspace["settings"] = settings
            }
            if let keepControlStrip = (json["settings"] as? [String:Any])?["keepControlStrip"] as? Bool {
                AppSettings.showControlStripState = keepControlStrip
            }
        } catch {
            workspaceLoadError = "The saved workspace could not be read: \(error.localizedDescription)"
        }
    }

    private static func isWorkspace(_ json: [String:Any]) -> Bool {
        json["version"] as? Int == 1 &&
        (json["profiles"] as? [String:[String:Any]])?["default"]?["items"] is [[String:Any]]
    }

    static func validateUniqueProfileBundleIdentifiers(_ profiles: [String:[String:Any]]) throws {
        var bundleIdentifiers: [String] = []
        for (key, profile) in profiles where key != "default" && profile["enabled"] as? Bool != false {
            guard let bundleIdentifier = profile["bundleId"] as? String,
                  !bundleIdentifier.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                throw NSError(domain:"Studio",code:8,userInfo:[NSLocalizedDescriptionKey:"Enabled app profiles need a bundle identifier."])
            }
            bundleIdentifiers.append(bundleIdentifier.trimmingCharacters(in:.whitespacesAndNewlines))
        }
        guard Set(bundleIdentifiers).count == bundleIdentifiers.count else {
            throw NSError(domain:"Studio",code:7,userInfo:[NSLocalizedDescriptionKey:"Enabled app profiles must use unique bundle identifiers."])
        }
    }

    @discardableResult
    static func preserveWorkspaceBeforeReplacement(file: URL, directory: URL) throws -> URL? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file)
        let isValid = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any]
        let backup: URL
        if let isValid, (try? Self.validateLayoutLimits(isValid)) != nil {
            backup = directory.appendingPathComponent("workspace.previous.json")
        } else {
            backup = directory.appendingPathComponent("workspace.unreadable-\(UUID().uuidString).json")
        }
        try data.write(to: backup, options: .atomic)
        return backup
    }
    func save(_ data: [String:Any], allowReplacingUnreadable: Bool = false) throws {
        guard data["version"] as? Int == 1, let profiles = data["profiles"] as? [String:[String:Any]], profiles["default"]?["items"] is [[String:Any]] else { throw NSError(domain:"Studio",code:1,userInfo:[NSLocalizedDescriptionKey:"A Default profile is required."]) }
        if workspaceLoadError != nil && !allowReplacingUnreadable {
            throw NSError(domain:"Studio",code:6,userInfo:[NSLocalizedDescriptionKey:"The saved workspace could not be read. Import a workspace or explicitly confirm replacement before saving."])
        }
        try Self.validateLayoutLimits(data)
        try Self.validateUniqueProfileBundleIdentifiers(profiles)
        // Such a filter fails the checks below, so say which setting it is.
        for profile in profiles.values {
            let pages = (profile["resolvePageLayouts"] as? [String:[[String:Any]]]).map { Array($0.values) } ?? []
            let layouts = [profile["items"], profile["legacyItems"]].compactMap { $0 as? [[String:Any]] } + pages
            if layouts.contains(where: Self.hasUnusableDockFilter) {
                throw NSError(domain:"Studio",code:15,userInfo:[NSLocalizedDescriptionKey:
                    "The Dock widget’s app filter can’t be used. Fix or clear its App name pattern, then Apply again."])
            }
        }
        // Validate every layout before replacing the saved configuration.
        for (id, profile) in profiles {
            guard !["__proto__","constructor","prototype"].contains(id) else { throw CocoaError(.fileReadCorruptFile) }
            guard let items = profile["items"] as? [[String:Any]] else { throw NSError(domain:"Studio",code:2,userInfo:[NSLocalizedDescriptionKey:"Invalid profile items."]) }
            guard validates(items) else { throw NSError(domain:"Studio",code:3,userInfo:[NSLocalizedDescriptionKey:"A profile contains an unsupported runtime control."]) }
            if let legacy = profile["legacyItems"] {
                guard let archived = legacy as? [[String:Any]], validates(archived, archived:true) else {
                    throw NSError(domain:"Studio",code:9,userInfo:[NSLocalizedDescriptionKey:"Unsupported control in archived layout."])
                }
            }
            if let pageLayouts = profile["resolvePageLayouts"] {
                guard let layouts = pageLayouts as? [String:[[String:Any]]] else { throw NSError(domain:"Studio",code:4,userInfo:[NSLocalizedDescriptionKey:"Invalid Resolve page layouts."]) }
                for (page, pageItems) in layouts {
                    guard ResolvePageDetection.labels[page] != nil, validates(pageItems, archived:true) else {
                        throw NSError(domain:"Studio",code:5,userInfo:[NSLocalizedDescriptionKey:"A Resolve page layout contains an unsupported control."])
                    }
                }
            }
        }
        var workspaceToSave = data
        var settings = data["settings"] as? [String:Any] ?? [:]
        // Older workspace files do not carry this preference. Keep the
        // current native setting and include its effective value next time
        // the workspace is saved.
        let keepControlStrip = settings["keepControlStrip"] as? Bool ?? AppSettings.showControlStripState
        settings["keepControlStrip"] = keepControlStrip
        settings["notchLook"] = nil
        workspaceToSave["settings"] = settings
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let encoded = try JSONSerialization.data(withJSONObject:workspaceToSave,options:[.prettyPrinted,.sortedKeys])
        try Self.preserveWorkspaceBeforeReplacement(file:file,directory:directory)
        try encoded.write(to:file,options:.atomic)
        workspace = workspaceToSave
        workspaceLoadError = nil
        AppSettings.showControlStripState = keepControlStrip
        if self === StudioStore.shared { TouchBarController.shared.showPalette(.saved) }
        TouchBarController.shared.resetStudioNavigation()
        TouchBarController.shared.reloadStandardConfig()
    }

    func setKeepControlStrip(_ enabled: Bool) throws {
        var updatedWorkspace = workspace
        var settings = updatedWorkspace["settings"] as? [String:Any] ?? [:]
        settings["keepControlStrip"] = enabled
        updatedWorkspace["settings"] = settings

        if FileManager.default.fileExists(atPath:file.path),
           let profiles = updatedWorkspace["profiles"] as? [String:[String:Any]],
           profiles["default"]?["items"] is [[String:Any]] {
            let encoded = try JSONSerialization.data(withJSONObject:updatedWorkspace,options:[.prettyPrinted,.sortedKeys])
            try encoded.write(to:file,options:.atomic)
        }

        workspace = updatedWorkspace
        AppSettings.showControlStripState = enabled
    }
    static func allowedURL(_ string: String) -> URL? {
        guard let url = URL(string:string), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "mailto" { return url.path.isEmpty ? nil : url }
        guard ["http","https"].contains(scheme), url.host?.isEmpty == false else { return nil }
        return url
    }

    /// The same layout with any Dock filter that cannot be used left out, so Studio can go on showing
    /// every other edit while that one is being typed. Saving stays as strict as ever.
    static func withoutUnusableDockFilters(_ items: [[String:Any]]) -> [[String:Any]] {
        items.map { item in
            var item = item
            if item["type"] as? String == "dock", let filter = item["filter"] as? String,
               !filter.isEmpty, safeRegex(filter) == nil { item.removeValue(forKey: "filter") }
            if let children = item["items"] as? [[String:Any]] { item["items"] = withoutUnusableDockFilters(children) }
            return item
        }
    }

    private static func hasUnusableDockFilter(_ items: [[String:Any]]) -> Bool {
        items.contains { item in
            if item["type"] as? String == "dock", let filter = item["filter"] as? String,
               !filter.isEmpty, safeRegex(filter) == nil { return true }
            return hasUnusableDockFilter(item["items"] as? [[String:Any]] ?? [])
        }
    }

    static func safeRegex(_ pattern: String) -> NSRegularExpression? {
        guard !pattern.isEmpty, pattern.count <= 128 else { return nil }
        // Reject nested quantifiers such as (a+)+, (a*)*, (a|aa)+ that trigger backtracking ReDoS.
        if pattern.range(of: #"\([^)]*[+*?][^)]*\)[+*?{]"#, options: .regularExpression) != nil { return nil }
        return try? NSRegularExpression(pattern: pattern)
    }

    private static let controlTypes: Set<String> = [
        "volume","mute","volumeDown","volumeUp","previous","play","next","brightness","brightnessDown",
        "brightnessUp","illuminationDown","illuminationUp","timeButton","pomodoro","battery","systemMonitor",
        "inputsource","dock","appButton","appBlock","windowSnap","micMute","audioOutput","quickShortcut","staticButton","group","escape","delete","exitTouchbar","cpu","ramUsage",
        "gpuUsage","cpuTemperature","boardTemperature","weather","yandexWeather","currency","upnext",
        "music","nightShift","darkMode","dnd","network","sleep","displaySleep","close",
        "notchProfile","notchPin","notchFileShelf","notchAirDrop","notchScratchpad","notchMirror","notchClipboard","notchMiniMedia",
        "notchRecentTray","notchAppVolume","notchKeepAwake","notchRunawayAlert","notchMeetingMode",
        "notchColorPicker","notchConvert"
    ]
    private static let controlKeys: Set<String> = [
        "type","title","width","align","bordered","background","matchAppId","studioId","studioPreviewSignature",
        "studioPosition","studioGap","autoFitContent","image","actions","action","longAction","keycode","longKeycode",
        "modifiers","longModifiers","url","longUrl","items","formatTemplate","locale","timeZone","workTime",
        "restTime","metrics","autoResize","filter","bundleId","showLabel","apps","mode","shortcut","city","refreshInterval","units","api_key","icon_type","from","to",
        "maxToShow","flip","full","disableMarquee","notchZone","notchTall","notchAlone"
    ]

    // Count groups and their descendants before filtering or decoding any widgets.
    static let maxLayoutItems = 256
    static let maxWorkspaceItems = 2048
    static let maxGroupDepth = 8

    private static func layoutCount(_ items: [[String:Any]], depth: Int = 0, remaining: Int = maxLayoutItems) throws -> Int {
        guard depth <= maxGroupDepth, items.count <= remaining else {
            throw NSError(domain:"Studio", code:10, userInfo:[NSLocalizedDescriptionKey:
                "Each layout supports up to 256 controls including groups, with up to 8 levels of submenus."])
        }
        var count = items.count
        for item in items {
            if let children = item["items"] {
                guard item["type"] as? String == "group", let nested = children as? [[String:Any]] else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                count += try layoutCount(nested, depth:depth + 1, remaining:remaining - count)
            }
            if let color = item["background"], (color as? String)?.studioColor == nil {
                throw NSError(domain:"Studio", code:11, userInfo:[NSLocalizedDescriptionKey:"Invalid hexadecimal widget color."])
            }
            for (key, minimum) in [("width",1.0), ("studioPosition",0.0)] {
                guard let value = item[key] else { continue }
                // Older editors serialize automatic width as JSON null.
                if key == "width", value is NSNull { continue }
                guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      (minimum...Double(StudioLayout.width)).contains(number.doubleValue) else {
                    throw NSError(domain:"Studio", code:12, userInfo:[NSLocalizedDescriptionKey:
                        "Widget widths must be 1–1085 and X positions must be 0–1085."])
                }
            }
        }
        return count
    }

    static func validateLayoutLimits(_ data: [String:Any]) throws {
        guard isWorkspace(data), let profiles = data["profiles"] as? [String:[String:Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let raw = data["settings"] {
            guard let settings = raw as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
            for key in ["background","accent"] where settings[key] != nil {
                guard (settings[key] as? String)?.studioColor != nil else {
                    throw NSError(domain:"Studio", code:13, userInfo:[NSLocalizedDescriptionKey:
                        "Expected a hexadecimal background or accent color."])
                }
            }
        }
        var total = 0
        func check(_ raw: Any?) throws {
            guard let items = raw as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
            total += try layoutCount(items)
            guard total <= maxWorkspaceItems else {
                throw NSError(domain:"Studio", code:14, userInfo:[NSLocalizedDescriptionKey:
                    "A workspace supports up to 2048 controls including archived layouts."])
            }
        }
        for profile in profiles.values {
            try check(profile["items"])
            if let legacy = profile["legacyItems"] { try check(legacy) }
            if let raw = profile["resolvePageLayouts"] {
                guard let pages = raw as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
                for page in pages.values { try check(page) }
            }
        }
    }

    func validates(_ items: [[String:Any]], archived: Bool = false) -> Bool {
        let safe = safeItems(items, archived:archived)
        guard NSArray(array:items).isEqual(to:safe),
              let data = try? JSONSerialization.data(withJSONObject:safe) else { return false }
        return data.barItemDefinitions() != nil
    }

    private func archivedControl(_ type: String) -> Bool {
        ["resolveColorDial","resolveNumericDial","resolveTimelineJog"].contains(type)
    }

    func safeItems(_ items: [[String:Any]], archived: Bool = false) -> [[String:Any]] {
        guard (try? Self.layoutCount(items)) != nil else { return [] }
        return filteredItems(items, archived:archived)
    }

    private static let legacyActionKeys: Set<String> = [
        "action","longAction","url","longUrl","keycode","longKeycode","modifiers","longModifiers"
    ]

    private func filteredItems(_ items: [[String:Any]], archived: Bool, depth: Int = 0) -> [[String:Any]] {
        items.compactMap { original in
            let target = (original["matchAppId"] as? String ?? "").lowercased()
            guard let type = original["type"] as? String, Self.controlTypes.contains(type) || (archived && archivedControl(type)),
                  archived || (!target.contains("davinciresolve") && !target.contains("lightroom")) else { return nil }
            var item = original.filter { Self.controlKeys.contains($0.key) ||
                (archived && ["parameter","channel","sensitivity","step","binding"].contains($0.key)) }
            let rawActions = item["actions"] as? [[String:Any]]
            let hasLaunchSession = rawActions?.contains { ($0["action"] as? String) == "launchSession" } == true
            if hasLaunchSession {
                for key in Self.legacyActionKeys { item.removeValue(forKey:key) }
            } else {
                for (key, link) in [("action","url"),("longAction","longUrl")] {
                    let validURL = Self.allowedURL(item[link] as? String ?? "") != nil
                    if !validURL { item.removeValue(forKey:link) }
                    if let action = item[key] as? String,
                       !["hidKey","keyPress","none"].contains(action) && !(action == "openUrl" && validURL) {
                        item.removeValue(forKey:key)
                    }
                }
            }
            if let actions = rawActions {
                item["actions"] = actions.compactMap { action -> [String:Any]? in
                    if action["action"] as? String == "launchSession" {
                        guard type == "staticButton",
                              item["title"] is String,
                              actions.count == 1,
                              action["trigger"] as? String == "singleTap",
                              Set(action.keys).isSubset(of:["trigger","action","session"]),
                              LaunchSession.parse(action["session"]) != nil else { return nil }
                        return action.filter { ["trigger","action","session"].contains($0.key) }
                    }
                    guard !hasLaunchSession,
                          let name = action["action"] as? String,
                          ["hidKey","keyPress","openUrl"].contains(name),
                          name != "openUrl" || Self.allowedURL(action["url"] as? String ?? "") != nil else { return nil }
                    return action.filter { ["trigger","action","keycode","modifiers"].contains($0.key) || ($0.key == "url" && name == "openUrl") }
                }
            } else { item.removeValue(forKey:"actions") }
            if let image = item["image"] as? [String:String] {
                item["image"] = image.filter { key, value in
                    key == "base64" || (key == "studioSymbol" && value.range(of:"^[a-zA-Z0-9_-]+$",options:.regularExpression) != nil)
                }
            } else { item.removeValue(forKey:"image") }
            if let pattern = item["matchAppId"] as? String, Self.safeRegex(pattern) == nil {
                item.removeValue(forKey:"matchAppId")
            }
            if type == "dock", let filter = item["filter"] as? String, !filter.isEmpty, Self.safeRegex(filter) == nil {
                item.removeValue(forKey:"filter")
            }
            let validBundleId: (String) -> Bool = { id in
                id.utf8.count <= 255 && id.range(of: "\\A[A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)*\\z", options: .regularExpression) != nil
            }
            if type == "appButton" {
                if let rawId = item["bundleId"] as? String {
                    let trimmed = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || validBundleId(trimmed) {
                        item["bundleId"] = trimmed
                    } else {
                        item.removeValue(forKey: "bundleId")
                    }
                } else if item["bundleId"] != nil {
                    item.removeValue(forKey: "bundleId")
                }
                if let showLabel = item["showLabel"], !(showLabel is Bool) {
                    item.removeValue(forKey: "showLabel")
                }
            }
            if type == "appBlock" {
                if let rawApps = item["apps"] as? [String] {
                    var seen = Set<String>()
                    let clean = rawApps.compactMap { raw -> String? in
                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, validBundleId(trimmed), seen.insert(trimmed).inserted else { return nil }
                        return trimmed
                    }
                    item["apps"] = Array(clean.prefix(12))
                } else if item["apps"] != nil {
                    item.removeValue(forKey: "apps")
                }
            }
            if type == "windowSnap", let rawMode = item["mode"] {
                if let mode = rawMode as? String, ["strip", "leftHalf", "rightHalf", "maximize", "center"].contains(mode) {
                    item["mode"] = mode
                } else {
                    item.removeValue(forKey: "mode")
                }
            }
            if type == "quickShortcut" {
                if let rawShortcut = item["shortcut"] as? String {
                    let trimmed = rawShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || LaunchSession.isValidShortcut(trimmed) {
                        item["shortcut"] = trimmed
                    } else {
                        item.removeValue(forKey: "shortcut")
                    }
                } else if item["shortcut"] != nil {
                    item.removeValue(forKey: "shortcut")
                }
            }
            if type == "weather", let rawCity = item["city"] {
                if let city = rawCity as? String {
                    let trimmed = city.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.count <= 80 && !LaunchSession.containsForbiddenTextCharacters(trimmed) {
                        item["city"] = trimmed
                    } else {
                        item.removeValue(forKey: "city")
                    }
                } else {
                    item.removeValue(forKey: "city")
                }
            }
            if depth > 0 {
                item.removeValue(forKey: "notchZone")
            } else if let rawZone = item["notchZone"] {
                if let zone = rawZone as? String, zone == "leftWing" || zone == "rightWing" {
                    item["notchZone"] = zone
                } else {
                    item.removeValue(forKey: "notchZone")
                }
            }
            for key in ["notchTall", "notchAlone"] where item[key] != nil && !(item[key] is Bool) { item.removeValue(forKey: key) }
            if type == "group", let children = item["items"] as? [[String:Any]] {
                item["items"] = filteredItems(children, archived: archived, depth: depth + 1)
            } else { item.removeValue(forKey:"items") }
            return item
        }
    }
    /// Whether any enabled saved layout includes this widget, submenus included.
    func savedLayoutsContain(_ type: String) -> Bool {
        func contains(_ items: [[String:Any]]) -> Bool {
            items.contains { $0["type"] as? String == type || contains($0["items"] as? [[String:Any]] ?? []) }
        }
        let profiles = workspace["profiles"] as? [String:[String:Any]] ?? [:]
        return profiles.contains { key, profile in
            (key == "default" || profile["enabled"] as? Bool != false) &&
            contains(profile["items"] as? [[String:Any]] ?? [])
        }
    }
    func selectedItems(bundle: String?) -> [BarItemDefinition]? {
        guard let profiles = workspace["profiles"] as? [String:[String:Any]] else {
            // Tagged as saved widgets are, so a city chosen on the notch has somewhere to go.
            return (try? JSONSerialization.data(withJSONObject:taggingWeather(StartingLayout.items, profile:"default")))?.barItemDefinitions()
        }
        let matching = bundle.flatMap { bundleIdentifier in
            profiles.first {
                $0.key != "default" &&
                ($0.value["bundleId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == bundleIdentifier &&
                $0.value["enabled"] as? Bool != false
            }
        }
        activeProfile = matching?.key ?? "default"
        let matchingProfile = matching?.value
        let selectedProfile = matchingProfile ?? profiles["default"]
        // Page layouts stay in the file for older versions, but never become active.
        guard let items = selectedProfile?["items"] as? [[String:Any]],
              let data = try? JSONSerialization.data(withJSONObject:taggingWeather(safeItems(items), profile:activeProfile)) else { return nil }
        return data.barItemDefinitions()
    }

    static func thumbnailPNG(at url: URL, maxPixelSize: Int = 512) -> Data? {
        guard maxPixelSize > 0,
              let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform:true
              ] as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
    }
}
