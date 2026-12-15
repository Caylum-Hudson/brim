import Cocoa
import ImageIO

final class StudioStore {
    static let shared = StudioStore()
    let directory: URL
    var file: URL { directory.appendingPathComponent("workspace.json") }
    var workspace: [String: Any] = [:]
    private(set) var workspaceLoadError: String?
    var activeProfile = "default"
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
            workspace = json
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
        if let isValid, Self.isWorkspace(isValid) {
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
        try Self.validateUniqueProfileBundleIdentifiers(profiles)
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
        workspaceToSave["settings"] = settings
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let encoded = try JSONSerialization.data(withJSONObject:workspaceToSave,options:[.prettyPrinted,.sortedKeys])
        try Self.preserveWorkspaceBeforeReplacement(file:file,directory:directory)
        try encoded.write(to:file,options:.atomic)
        workspace = workspaceToSave
        workspaceLoadError = nil
        AppSettings.showControlStripState = keepControlStrip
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

    static func safeRegex(_ pattern: String) -> NSRegularExpression? {
        guard !pattern.isEmpty, pattern.count <= 128 else { return nil }
        // Reject nested quantifiers such as (a+)+, (a*)*, (a|aa)+ that trigger backtracking ReDoS.
        if pattern.range(of: #"\([^)]*[+*?][^)]*\)[+*?{]"#, options: .regularExpression) != nil { return nil }
        return try? NSRegularExpression(pattern: pattern)
    }

    private static let controlTypes: Set<String> = [
        "volume","mute","volumeDown","volumeUp","previous","play","next","brightness","brightnessDown",
        "brightnessUp","illuminationDown","illuminationUp","timeButton","pomodoro","battery","systemMonitor",
        "inputsource","dock","staticButton","group","escape","delete","exitTouchbar","cpu","ramUsage",
        "gpuUsage","cpuTemperature","boardTemperature","weather","yandexWeather","currency","upnext",
        "music","nightShift","darkMode","dnd","network","close"
    ]
    private static let controlKeys: Set<String> = [
        "type","title","width","align","bordered","background","matchAppId","studioId","studioPreviewSignature",
        "studioPosition","studioGap","autoFitContent","image","actions","action","longAction","keycode","longKeycode",
        "modifiers","longModifiers","url","longUrl","items","formatTemplate","locale","timeZone","workTime",
        "restTime","metrics","autoResize","filter","refreshInterval","units","api_key","icon_type","from","to",
        "maxToShow","flip","full","disableMarquee"
    ]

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
        items.compactMap { original in
            let target = (original["matchAppId"] as? String ?? "").lowercased()
            guard let type = original["type"] as? String, Self.controlTypes.contains(type) || (archived && archivedControl(type)),
                  archived || (!target.contains("davinciresolve") && !target.contains("lightroom")) else { return nil }
            var item = original.filter { Self.controlKeys.contains($0.key) ||
                (archived && ["parameter","channel","sensitivity","step","binding"].contains($0.key)) }
            for (key, link) in [("action","url"),("longAction","longUrl")] {
                let validURL = Self.allowedURL(item[link] as? String ?? "") != nil
                if !validURL { item.removeValue(forKey:link) }
                if let action = item[key] as? String,
                   !["hidKey","keyPress","none"].contains(action) && !(action == "openUrl" && validURL) {
                    item.removeValue(forKey:key)
                }
            }
            if let actions = item["actions"] as? [[String:Any]] {
                item["actions"] = actions.compactMap { action -> [String:Any]? in
                    guard let name = action["action"] as? String,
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
            if type == "group", let children = item["items"] as? [[String:Any]] {
                item["items"] = safeItems(children, archived:archived)
            } else { item.removeValue(forKey:"items") }
            return item
        }
    }
    func selectedItems(bundle: String?) -> [BarItemDefinition]? {
        guard let profiles = workspace["profiles"] as? [String:[String:Any]] else {
            let starter: [[String:Any]] = [
                ["type":"timeButton","formatTemplate":"HH:mm","align":"left"],
                ["type":"previous"],["type":"play"],["type":"next"],
                ["type":"brightness","align":"right","width":40],
                ["type":"volume","align":"right","width":40]
            ]
            return (try? JSONSerialization.data(withJSONObject:starter))?.barItemDefinitions()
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
              let data = try? JSONSerialization.data(withJSONObject:safeItems(items)) else { return nil }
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
