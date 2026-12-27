//
//  AppSchemeHandler.swift
//  MTMR
//
//  Serves the bundled MTMR Designer web app and handles API calls natively
//  via a custom WKURLSchemeHandler, eliminating the need for an Express server.
//

import Cocoa
import WebKit
import UniformTypeIdentifiers

enum StudioWorkspaceResponsePolicy {
    static func includesWorkspace(method: String, statusOnly: Bool) -> Bool {
        method != "GET" || !statusOnly
    }
}

/// A notch sent from Brim's website by a brim://notch link. Any site can open one, so nothing
/// here reads it: the page does, and nothing changes until the person says so.
enum WebsiteNotch {
    static let limit = 64 * 1024
    /// The newest link the page hasn't taken yet.
    private(set) static var pending: [String: Any]?

    static func receive(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "brim", url.host?.lowercased() == "notch" else { return false }
        let link = url.absoluteString
        pending = link.utf8.count > limit ? ["tooLong": true] : ["link": link]
        return true
    }

    /// Handed over once.
    static func take() -> [String: Any] {
        defer { pending = nil }
        return pending ?? [:]
    }
}

class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "mtmr-app"
    /// Every option /api/simulator takes. The editor sends nothing else.
    static let simulatorKeys: Set<String> = ["enabled", "mode", "notchStyle", "notchLook", "glassAmount", "trigger", "hotkey", "hideAfterTap", "hideInFullScreen"]

    private final class ShortcutOperation {
        private let lock = NSLock()
        private var cancelled = false
        private var timedOut = false
        private var process: Process?

        func start(_ process: Process) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !cancelled, !timedOut else { return false }
            self.process = process
            return true
        }

        func cancel(timedOut: Bool = false) {
            lock.lock()
            if timedOut { self.timedOut = true } else { self.cancelled = true }
            let running = process
            lock.unlock()
            if let running, running.isRunning {
                running.terminate()
            }
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        var didTimeOut: Bool {
            lock.lock()
            defer { lock.unlock() }
            return timedOut
        }
    }

    private let webRoot: URL
    private let store: StudioStore
    private var panels: [ObjectIdentifier: NSSavePanel] = [:]
    private var activeShortcutTaskID: ObjectIdentifier?
    private var shortcutOperations: [ObjectIdentifier: ShortcutOperation] = [:]
    private var shortcutTimeouts: [ObjectIdentifier: DispatchWorkItem] = [:]
    private var activeShortcutSheet: (id: ObjectIdentifier, parent: NSWindow, sheet: NSWindow)?
    /// Weather questions still out, each with how to drop it.
    private var weatherTasks: [ObjectIdentifier: () -> Void] = [:]
    private let maxBodyBytes = 10 * 1024 * 1024
    private let maxSmallBodyBytes = 64 * 1024

    init(webRoot: URL, store: StudioStore = .shared) {
        self.webRoot = webRoot.resolvingSymlinksInPath().standardizedFileURL
        self.store = store
        super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.scheme == Self.scheme, url.host == "app", url.port == nil else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }

        guard (urlSchemeTask.request.httpBody?.count ?? 0) <= maxBodyBytes else {
            respondJSON(urlSchemeTask,dict:["success":false,"error":"Request exceeds 10 MB."],statusCode:413)
            return
        }
        let path = url.path
        if path == "/api/choose-shortcut" {
            guard taskMethod(urlSchemeTask) == "POST" else {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Method not allowed."], statusCode: 405)
                return
            }
            let bodyCheck = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
            if bodyCheck.tooLarge {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                return
            }
            chooseShortcut(for: urlSchemeTask, in: webView)
            return
        }
        if path == "/api/session-test" || path == "/api/session-shortcuts" {
            guard taskMethod(urlSchemeTask) == "POST" else {
                respondJSON(urlSchemeTask,dict:["success":false,"error":"Method not allowed."],statusCode:405)
                return
            }
            let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
            if bodyResult.tooLarge {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                return
            }
            if path == "/api/session-shortcuts" {
                guard let destination = URL(string: "shortcuts://") else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Could not open Shortcuts."], statusCode: 500)
                    return
                }
                let opened = NSWorkspace.shared.open(destination)
                respondJSON(urlSchemeTask,dict:["success":opened])
                return
            }
            guard let data = bodyResult.data,
                  let raw = try? JSONSerialization.jsonObject(with:data),
                  let session = LaunchSession.parse(raw) else {
                respondJSON(urlSchemeTask,dict:["success":false,"error":"Invalid session destinations."],statusCode:400)
                return
            }
            respondJSON(urlSchemeTask,dict:["success":true])
            DispatchQueue.main.async { session.launch(review:true) }
            return
        }
        if path == "/api/website-notch" {
            guard taskMethod(urlSchemeTask) == "POST" else {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Method not allowed."], statusCode: 405)
                return
            }
            respondJSON(urlSchemeTask, dict: WebsiteNotch.take().merging(["success": true]) { $1 })
            return
        }
        if path == "/api/control-strip-settings" {
            guard taskMethod(urlSchemeTask) == "POST", let destination = URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else { respondJSON(urlSchemeTask,dict:["success":false],statusCode:400); return }
            let opened = NSWorkspace.shared.open(destination)
            respondJSON(urlSchemeTask,dict:["success":opened,"error":opened ? "" : "Could not open Keyboard settings."])
            return
        }
        if path == "/api/keyboard-permission" {
            let opened = taskMethod(urlSchemeTask) != "POST" || StudioPermissions.openSettings()
            var response: [String: Any] = ["success": opened]
            StudioPermissions.statusFields.forEach { response[$0.key] = $0.value }
            respondJSON(urlSchemeTask,dict:response)
            return
        }
        if path == "/api/simulator" {
            guard taskMethod(urlSchemeTask) == "POST" else {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Method not allowed."], statusCode: 405)
                return
            }
            let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
            if bodyResult.tooLarge {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                return
            }
            guard let data = bodyResult.data,
                  let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else {
                respondJSON(urlSchemeTask,dict:["success":false,"error":"Expected a JSON object."],statusCode:400)
                return
            }
            if let unknown = json.keys.first(where: { !Self.simulatorKeys.contains($0) }) {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Unsupported simulator option: \(unknown)."], statusCode: 400)
                return
            }

            var parsedEnabled: Bool?
            if let raw = json["enabled"] {
                guard let b = raw as? Bool else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected enabled to be a boolean."], statusCode: 400)
                    return
                }
                parsedEnabled = b
            }
            var parsedMode: String?
            if let raw = json["mode"] {
                guard let m = raw as? String, ["notch", "bottom"].contains(m) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected mode to be notch or bottom."], statusCode: 400)
                    return
                }
                parsedMode = m
            }
            var parsedStyle: String?
            if let raw = json["notchStyle"] {
                guard let s = raw as? String, ["auto", "notch", "pill"].contains(s) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected notchStyle to be auto, notch, or pill."], statusCode: 400)
                    return
                }
                parsedStyle = s
            }
            var parsedLook: NotchLook?
            if let raw = json["notchLook"] {
                guard let name = raw as? String, let look = NotchLook(rawValue: name) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected notchLook to be dials, blocks, classic, or glass."], statusCode: 400)
                    return
                }
                parsedLook = look
            }
            var parsedGlass: (valid: Bool, value: Double?)?
            if let raw = json["glassAmount"] {
                let parsed = NotchGlass.amount(from: raw)
                guard parsed.valid else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected glassAmount to be a number from 0 to 1, or null."], statusCode: 400)
                    return
                }
                parsedGlass = parsed
            }
            var parsedTrigger: String?
            if let raw = json["trigger"] {
                guard let t = raw as? String, ["hover", "click", "hotkey"].contains(t) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected trigger to be hover, click, or hotkey."], statusCode: 400)
                    return
                }
                parsedTrigger = t
            }
            var parsedHotkey: String?
            if let raw = json["hotkey"] {
                guard let h = raw as? String, ["optionShiftT", "optionSpace", "controlSpace", "commandShiftB", "off"].contains(h) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected a valid simulator hotkey preset."], statusCode: 400)
                    return
                }
                parsedHotkey = h
            }
            var parsedHideAfterTap: Bool?
            if let raw = json["hideAfterTap"] {
                guard let b = raw as? Bool else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected hideAfterTap to be a boolean."], statusCode: 400)
                    return
                }
                parsedHideAfterTap = b
            }
            var parsedHideInFullScreen: Bool?
            if let raw = json["hideInFullScreen"] {
                guard let b = raw as? Bool else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected hideInFullScreen to be a boolean."], statusCode: 400)
                    return
                }
                parsedHideInFullScreen = b
            }

            let configChanged = parsedMode != nil || parsedStyle != nil || parsedLook != nil || parsedTrigger != nil || parsedHotkey != nil || parsedHideAfterTap != nil || parsedHideInFullScreen != nil
            guard parsedEnabled != nil || configChanged || parsedGlass != nil else {
                respondJSON(urlSchemeTask,dict:["success":false,"error":"Expected an enabled boolean or simulator setting."],statusCode:400)
                return
            }

            let modeChangedToNotch = (parsedMode == "notch" && AppSettings.simulatorMode != "notch")
            if let parsedMode { AppSettings.simulatorMode = parsedMode }
            if let parsedStyle { AppSettings.simulatorNotchStyle = parsedStyle }
            let lookChanged = parsedLook != nil && parsedLook != NotchLook.saved
            if let parsedLook { AppSettings.notchLook = parsedLook.rawValue }
            if let parsedTrigger { AppSettings.simulatorTrigger = parsedTrigger }
            if let parsedHotkey { AppSettings.simulatorHotkey = parsedHotkey }
            if let parsedHideAfterTap { AppSettings.simulatorHideAfterTap = parsedHideAfterTap }
            if let parsedHideInFullScreen { AppSettings.simulatorHideInFullScreen = parsedHideInFullScreen }
            // Applied to what is on screen: this comes many times a second while the slider moves.
            if let parsedGlass {
                AppSettings.glassAmount = parsedGlass.value
                NotchGlass.applyAmount()
            }

            let controller = TouchBarController.shared
            let wasEnabled = AppSettings.simulatorEnabled
            if let parsedEnabled {
                controller.setSimulator(parsedEnabled)
            }
            if configChanged && AppSettings.simulatorEnabled && (parsedEnabled == nil || wasEnabled == parsedEnabled) {
                controller.applySimulatorPreferences(animateReveal: modeChangedToNotch)
                if lookChanged { controller.showLook() }
            }
            respondJSON(urlSchemeTask, dict: [
                "success": true,
                "simulator": AppSettings.simulatorEnabled,
                "simulatorMode": AppSettings.simulatorMode,
                "simulatorNotchStyle": AppSettings.simulatorNotchStyle,
                "notchLook": NotchLook.saved.rawValue,
                "glassAmount": AppSettings.glassAmount.map { $0 as Any } ?? NSNull(),
                "systemGlassAmount": NotchGlass.systemAmount,
                "accentColor": NotchGlass.accentHex,
                "simulatorTrigger": AppSettings.simulatorTrigger,
                "simulatorHotkey": AppSettings.simulatorHotkey,
                "simulatorHideAfterTap": AppSettings.simulatorHideAfterTap,
                "simulatorHideInFullScreen": AppSettings.simulatorHideInFullScreen,
                "enabled": AppSettings.touchBarEnabled,
                "simulatorRenderer": controller.simulatorRenderer.map { $0 as Any } ?? NSNull(),
                "layoutCapacity": controller.studioLayoutCapacity.map { $0 as Any } ?? NSNull()
            ])
            return
        }
        if path == "/api/touchbar" {
            if taskMethod(urlSchemeTask) == "POST" {
                let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
                if bodyResult.tooLarge {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                    return
                }
                guard let data = bodyResult.data,
                      let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let enabled = json["enabled"] as? Bool else {
                    respondJSON(urlSchemeTask,dict:["success":false,"error":"Expected an enabled boolean."],statusCode:400)
                    return
                }
                TouchBarController.shared.setEnabled(enabled)
            }
            respondJSON(urlSchemeTask,dict:["success":true,"enabled":AppSettings.touchBarEnabled])
            return
        }
        if path == "/api/control-strip" {
            if taskMethod(urlSchemeTask) == "POST" {
                let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
                if bodyResult.tooLarge {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                    return
                }
                guard let data = bodyResult.data,
                      let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let enabled = json["enabled"] as? Bool else {
                    respondJSON(urlSchemeTask,dict:["success":false,"error":"Expected an enabled boolean."],statusCode:400)
                    return
                }
                do {
                    try store.setKeepControlStrip(enabled)
                    TouchBarController.shared.resetControlStrip()
                    (NSApp.delegate as? AppDelegate)?.createMenu()
                } catch {
                    respondJSON(urlSchemeTask,dict:["success":false,"error":error.localizedDescription],statusCode:400)
                    return
                }
            }
            respondJSON(urlSchemeTask,dict:["success":true,"keepControlStrip":AppSettings.showControlStripState])
            return
        }
        if path == "/api/native-bar-apps" {
            if taskMethod(urlSchemeTask) == "POST" {
                let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
                if bodyResult.tooLarge {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                    return
                }
                guard let data = bodyResult.data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let action = json["action"] as? String,
                      let rawBundleId = json["bundleId"] as? String else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected action and bundleId."], statusCode: 400)
                    return
                }
                let bundleId = rawBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !bundleId.isEmpty, ["add", "remove"].contains(action) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected a valid bundleId and action (add or remove)."], statusCode: 400)
                    return
                }
                var list = TouchBarController.shared.blacklistAppIdentifiers
                if action == "add" {
                    if !list.contains(bundleId) { list.append(bundleId) }
                } else {
                    list.removeAll { $0 == bundleId }
                }
                TouchBarController.shared.blacklistAppIdentifiers = list
                AppSettings.blacklistedAppIds = list
                TouchBarController.shared.updateActiveApp()
                (NSApp.delegate as? AppDelegate)?.updateIsBlockedApp()
            }
            respondJSON(urlSchemeTask, dict: ["success": true, "nativeBarApps": nativeBarAppRows()])
            return
        }
        if path == "/api/first-layout" {
            guard taskMethod(urlSchemeTask) == "POST", let data = readRequestBody(urlSchemeTask.request, limit: maxBodyBytes).data,
                  let device = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["device"] as? String,
                  ["notch", "touchbar"].contains(device) else {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected a device."], statusCode: 400)
                return
            }
            StartingLayout.choose(touchBar: device == "touchbar")
            var response: [String: Any] = ["success": true]
            if let items = Self.startingItems(store: store) {
                response["startingItems"] = items
                TouchBarController.shared.resetStudioNavigation()
                TouchBarController.shared.reloadStandardConfig()
            }
            respondJSON(urlSchemeTask, dict: response)
            return
        }
        if path == "/api/studio" {
            do {
                if taskMethod(urlSchemeTask) == "POST" {
                    let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxBodyBytes)
                    if bodyResult.tooLarge {
                        respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 10 MB."], statusCode: 413)
                        return
                    }
                    guard let data = bodyResult.data, let request = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw URLError(.badServerResponse) }
                    // A city set on the notch since the editor last looked stays set.
                    let workspace = store.keepingWeatherCities(in: request["workspace"] as? [String:Any] ?? request,
                                                               seen: request["nativeRevision"] as? Int ?? 0)
                    try store.save(workspace,allowReplacingUnreadable:request["replaceUnreadable"] as? Bool == true)
                }
                let controller=TouchBarController.shared
                let query=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
                let statusOnly=query.contains { $0.name == "statusOnly" && $0.value == "1" }
                var response: [String: Any] = ["success": true,"workspaceLoadError":store.workspaceLoadError.map { $0 as Any } ?? NSNull(),"activeProfile":store.activeProfile,"enabled":AppSettings.touchBarEnabled,"keepControlStrip":AppSettings.showControlStripState]
                if StudioWorkspaceResponsePolicy.includesWorkspace(method:taskMethod(urlSchemeTask),statusOnly:statusOnly) {
                    response["workspace"] = store.apiWorkspace
                    response["firstLook"] = Self.firstLook(store: store)
                    if let items = Self.startingItems(store: store) { response["startingItems"] = items }
                }
                response["simulator"] = AppSettings.simulatorEnabled
                response["simulatorMode"] = AppSettings.simulatorMode
                response["simulatorNotchStyle"] = AppSettings.simulatorNotchStyle
                response["notchLook"] = NotchLook.saved.rawValue
                response["glassAmount"] = AppSettings.glassAmount.map { $0 as Any } ?? NSNull()
                response["systemGlassAmount"] = NotchGlass.systemAmount
                response["accentColor"] = NotchGlass.accentHex
                response["simulatorTrigger"] = AppSettings.simulatorTrigger
                response["simulatorHotkey"] = AppSettings.simulatorHotkey
                response["simulatorHideAfterTap"] = AppSettings.simulatorHideAfterTap
                response["simulatorHideInFullScreen"] = AppSettings.simulatorHideInFullScreen
                response["simulatorRenderer"] = controller.simulatorRenderer.map { $0 as Any } ?? NSNull()
                response["layoutCapacity"] = controller.studioLayoutCapacity.map { $0 as Any } ?? NSNull()
                response["studioGroupPath"] = controller.studioGroupPath
                response["nativeBarApps"] = nativeBarAppRows()
                response["nativeRevision"] = store.weatherCityEdits.count
                response["weatherCities"] = store.weatherCityEdits.map(\.json)
                var monitorRows: [[String:Any]] = []
                if AppSettings.touchBarEnabled, controller.studioLayoutCapacity != nil {
                    monitorRows = controller.itemDefinitions.compactMap { identifier, definition in
                    guard let studioId = definition.studioId,
                          case let .systemMonitor(metrics) = definition.type,
                          case .autoFitContent(true)? = definition.additionalParameters[.autoFitContent],
                          case let .studioPreviewSignature(signature)? = definition.additionalParameters[.studioPreviewSignature],
                          let monitor = controller.items[identifier] as? SystemMonitorBarItem else { return nil }
                    return ["studioId":studioId,
                            "metrics":metrics,
                            "title":monitor.title,
                            "naturalWidth":monitor.studioNaturalContentWidth,
                            "frameWidth":monitor.view.frame.width,
                            "signature":signature]
                    }
                }
                response["systemMonitorPreviews"] = monitorRows
                StudioPermissions.statusFields.forEach { response[$0.key] = $0.value }
                respondJSON(urlSchemeTask,dict:response)
            } catch { respondJSON(urlSchemeTask,dict:["success":false,"error":error.localizedDescription],statusCode:400) }
            return
        }
        if path == "/api/export-workspace", taskMethod(urlSchemeTask) == "POST" {
            do {
                let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxBodyBytes)
                if bodyResult.tooLarge {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 10 MB."], statusCode: 413)
                    return
                }
                guard let data = bodyResult.data,
                      let object = try JSONSerialization.jsonObject(with:data) as? [String:Any],
                      object["version"] as? Int == 1, object["profiles"] is [String:Any] else { throw URLError(.badServerResponse) }
                try StudioStore.validateLayoutLimits(object)
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "Brim.json"
                panel.allowedContentTypes = [.json]
                present(panel, for: urlSchemeTask, in: webView) { url in
                    try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys]).write(to:url,options:.atomic)
                    return ["success":true]
                }
            } catch { respondJSON(urlSchemeTask,dict:["success":false,"error":error.localizedDescription],statusCode:400) }
            return
        }
        let query = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
        func value(_ name: String) -> String { query.first { $0.name == name }?.value ?? "" }
        if path == "/api/weather-cities" {
            guard taskMethod(urlSchemeTask) == "GET",
                  let text = OpenMeteoWeatherBarItem.validCity(value("q")), text.count >= 2 else {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected a city name."], statusCode: 400)
                return
            }
            answerWeather(urlSchemeTask) { answer in
                OpenMeteoWeatherBarItem.suggestions(text) { places in
                    answer(["success": true, "places": (places ?? []).map { ["title": $0.title, "city": $0.savedName] }])
                }
            }
            return
        }
        if path == "/api/weather-location" {
            let location = WeatherPlaceRequest.shared
            func status() -> [String: Any] {
                ["success": true, "access": "\(location.access)", "place": location.place.map { $0 as Any } ?? NSNull()]
            }
            if taskMethod(urlSchemeTask) == "POST" {
                let bodyResult = readRequestBody(urlSchemeTask.request, limit: maxSmallBodyBytes)
                if bodyResult.tooLarge {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Request exceeds 64 KB."], statusCode: 413)
                    return
                }
                guard let data = bodyResult.data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let action = json["action"] as? String, ["use", "settings"].contains(action) else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Expected an action (use or settings)."], statusCode: 400)
                    return
                }
                if action == "use" {
                    answerWeather(urlSchemeTask) { answer in
                        location.use { answer(status()) }
                        return {}
                    }
                    return
                }
                OpenMeteoWeatherBarItem.environment.openLocationSettings()
            }
            respondJSON(urlSchemeTask, dict: status())
            return
        }
        if path == "/api/profile-icon" {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:value("bundleId")) else { respondJSON(urlSchemeTask,dict:["success":false]); return }
            let icon = NSWorkspace.shared.icon(forFile:url.path)
            icon.size = NSSize(width:32,height:32)
            guard let tiff = icon.tiffRepresentation, let bitmap = NSBitmapImageRep(data:tiff), let png = bitmap.representation(using:.png,properties:[:]) else { respondJSON(urlSchemeTask,dict:["success":false]); return }
            respondJSON(urlSchemeTask,dict:["success":true,"name":url.deletingPathExtension().lastPathComponent,"iconData":"data:image/png;base64," + png.base64EncodedString()]); return
        }
        if path == "/api/dock-preview" {
            let bundle=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let definitions = store.selectedItems(bundle:bundle) ?? []
            let dockDefinition = definitions.first { if case .dock = $0.type { return true }; return false }
            var filterPattern: String?
            if let dockDefinition, case let .dock(autoResize: _, filter: filter) = dockDefinition.type { filterPattern = filter }
            if let requestedFilter = query.first(where: { $0.name == "filter" }) {
                let value = requestedFilter.value ?? ""
                if value.isEmpty {
                    filterPattern = nil
                } else if StudioStore.safeRegex(value) != nil {
                    filterPattern = value
                } else {
                    respondJSON(urlSchemeTask, dict: ["success": false, "error": "Invalid dock filter pattern."], statusCode: 400)
                    return
                }
            }
            respondJSON(urlSchemeTask, dict: DockPreviewSnapshotCache.shared.response(filterPattern: filterPattern, sinceRevision: value("sinceRevision")))
            return
        }
        if path == "/api/installed-apps" {
            guard taskMethod(urlSchemeTask) == "GET" else {
                respondJSON(urlSchemeTask, dict: ["success": false, "error": "Method not allowed."], statusCode: 405)
                return
            }
            respondJSON(urlSchemeTask, dict: ["success": true, "apps": installedAppRows()])
            return
        }
        if path == "/api/choose", taskMethod(urlSchemeTask) == "POST", ["image","app"].contains(value("kind")) {
            let panel = NSOpenPanel()
            let app = value("kind") == "app"
            panel.allowedContentTypes = app ? [.applicationBundle] : [.image]
            if app { panel.directoryURL = URL(fileURLWithPath:"/Applications") }
            present(panel, for:urlSchemeTask, in: webView) { url in
                if app, let id = Bundle(url:url)?.bundleIdentifier {
                    return ["success":true,"bundleId":id,"name":url.deletingPathExtension().lastPathComponent]
                }
                if !app, let png = StudioStore.thumbnailPNG(at:url) {
                    return ["success":true,"image":"data:image/png;base64," + png.base64EncodedString()]
                }
                throw CocoaError(.fileReadCorruptFile)
            }
            return
        }
        if path.hasPrefix("/api/") {
            respondJSON(urlSchemeTask,dict:["success":false,"error":"Unknown route or method."],statusCode:404)
        } else {
            serveStaticFile(urlSchemeTask,path:path)
        }
    }

    /// Answers once the reply is in, unless the page stopped waiting. `ask` returns how to cancel.
    private func answerWeather(_ task: WKURLSchemeTask, _ ask: (@escaping ([String: Any]) -> Void) -> (() -> Void)) {
        let id = ObjectIdentifier(task)
        weatherTasks[id] = {}
        let cancel = ask { [weak self] reply in
            guard let self, self.weatherTasks.removeValue(forKey: id) != nil else { return }
            self.respondJSON(task, dict: reply)
        }
        if weatherTasks[id] != nil { weatherTasks[id] = cancel }
    }

    private func present(_ panel: NSSavePanel, for task: WKURLSchemeTask, in webView: WKWebView, result: @escaping (URL) throws -> [String:Any]) {
        let id = ObjectIdentifier(task)
        panels[id] = panel
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self, weak panel] response in
            guard let self, let panel, self.panels.removeValue(forKey:id) === panel else { return }
            guard response == .OK, let url = panel.url else {
                self.respondJSON(task,dict:["success":true,"cancelled":true])
                return
            }
            do { self.respondJSON(task,dict:try result(url)) }
            catch { self.respondJSON(task,dict:["success":false,"error":error.localizedDescription],statusCode:400) }
        }
        NSApp.activate(ignoringOtherApps: true)
        if let window = webView.window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    private func installedAppRows() -> [[String: String]] {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            homeApps
        ]
        let selfBundle = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var rows: [[String: String]] = []

        func scan(_ directory: URL, depth: Int) {
            guard depth <= 1,
                  let entries = try? fm.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                    options: [.skipsHiddenFiles]
                  ) else { return }
            for entry in entries {
                if entry.pathExtension.lowercased() == "app" {
                    guard let bundle = Bundle(url: entry),
                          let bundleId = bundle.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !bundleId.isEmpty,
                          bundleId != selfBundle,
                          bundleId.utf8.count <= 255,
                          bundleId.range(of: "\\A[A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)*\\z", options: .regularExpression) != nil,
                          seen.insert(bundleId).inserted else { continue }
                    let name = entry.deletingPathExtension().lastPathComponent
                    rows.append(["bundleId": bundleId, "name": name])
                } else if depth == 0 {
                    let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                    if values?.isDirectory == true, values?.isPackage != true {
                        scan(entry, depth: depth + 1)
                    }
                }
            }
        }

        for root in roots { scan(root, depth: 0) }
        return rows.sorted {
            $0["name", default: ""].localizedStandardCompare($1["name", default: ""]) == .orderedAscending
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        weatherTasks.removeValue(forKey: id)?()
        shortcutTimeouts.removeValue(forKey: id)?.cancel()
        shortcutOperations.removeValue(forKey: id)?.cancel()
        if let sheet = activeShortcutSheet, sheet.id == id {
            activeShortcutSheet = nil
            sheet.parent.endSheet(sheet.sheet, returnCode: .cancel)
        }
        if activeShortcutTaskID == id {
            activeShortcutTaskID = nil
        }
        panels.removeValue(forKey: id)?.cancel(nil)
    }

    // Keep the full shortcut library native. Only the chosen name reaches the editor.
    private func chooseShortcut(for task: WKURLSchemeTask, in webView: WKWebView) {
        guard activeShortcutTaskID == nil else {
            respondJSON(task, dict: ["success": false, "error": "Shortcut picker is already open."], statusCode: 409)
            return
        }
        let id = ObjectIdentifier(task)
        let operation = ShortcutOperation()
        activeShortcutTaskID = id
        shortcutOperations[id] = operation

        let timeout = DispatchWorkItem { [weak self, weak operation] in
            guard let self, let operation, self.shortcutOperations[id] === operation else { return }
            operation.cancel(timedOut: true)
        }
        shortcutTimeouts[id] = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: timeout)

        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak webView] in
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice

            var compatible: [String] = []
            var skippedCount = 0
            var truncated = false
            if operation.start(process) {
                let maxOutputBytes = 262_144
                do {
                    try process.run()
                    if operation.isCancelled || operation.didTimeOut {
                        if process.isRunning { process.terminate() }
                    }
                    try? output.fileHandleForWriting.close()
                    let reader = output.fileHandleForReading
                    var data = Data()
                    while !operation.isCancelled && !operation.didTimeOut && data.count < maxOutputBytes {
                        guard let chunk = try reader.read(upToCount: min(8192, maxOutputBytes - data.count)),
                              !chunk.isEmpty else {
                            break
                        }
                        data.append(chunk)
                    }
                    if data.count >= maxOutputBytes {
                        if let extra = try? reader.read(upToCount: 1), !extra.isEmpty {
                            truncated = true
                            if process.isRunning { process.terminate() }
                        }
                    }
                    try? reader.close()
                    process.waitUntilExit()
                    if !operation.isCancelled && !operation.didTimeOut && (process.terminationStatus == 0 || truncated) {
                        var rawNames = String(decoding: data, as: UTF8.self)
                            .split(whereSeparator: { $0.isNewline })
                            .map(String.init)
                        if truncated, let lastByte = data.last, lastByte != 0x0A && lastByte != 0x0D, !rawNames.isEmpty {
                            rawNames.removeLast()
                        }
                        var seen = Set<String>()
                        for name in rawNames {
                            if !name.isEmpty && LaunchSession.isValidShortcut(name) {
                                if seen.insert(name).inserted {
                                    compatible.append(name)
                                }
                            } else {
                                skippedCount += 1
                            }
                        }
                        compatible.sort { $0.localizedStandardCompare($1) == .orderedAscending }
                    }
                } catch {
                    try? output.fileHandleForWriting.close()
                    try? output.fileHandleForReading.close()
                }
            }

            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self else { return }
                self.shortcutTimeouts.removeValue(forKey: id)?.cancel()
                guard self.shortcutOperations.removeValue(forKey: id) === operation,
                      self.activeShortcutTaskID == id,
                      !operation.isCancelled else { return }
                if operation.didTimeOut {
                    self.activeShortcutTaskID = nil
                    self.respondJSON(task, dict: ["success": false, "error": "Listing shortcuts timed out. Try again or enter the shortcut name manually."], statusCode: 504)
                    return
                }
                guard !compatible.isEmpty else {
                    self.activeShortcutTaskID = nil
                    let message = skippedCount > 0
                        ? "Found shortcuts, but none have supported names (avoid leading hyphens, control characters, or names over 100 characters)."
                        : "No shortcuts found. Open Shortcuts to create one or enter its name."
                    self.respondJSON(task, dict: ["success": false, "error": message])
                    return
                }
                let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 28))
                picker.addItems(withTitles: compatible)
                let alert = NSAlert()
                alert.messageText = "Choose an Apple Shortcut"
                var info = "It will run alongside your apps and websites."
                if skippedCount > 0 {
                    info += " \(skippedCount) shortcut(s) with unsupported names were hidden."
                }
                if truncated {
                    info += " Only the first portion of the shortcut list was loaded."
                }
                alert.informativeText = info
                alert.accessoryView = picker
                alert.addButton(withTitle: "Choose")
                alert.addButton(withTitle: "Cancel")

                let finish: (NSApplication.ModalResponse) -> Void = { [weak self] result in
                    guard let self else { return }
                    if self.activeShortcutSheet?.id == id { self.activeShortcutSheet = nil }
                    guard self.activeShortcutTaskID == id else { return }
                    self.activeShortcutTaskID = nil
                    if result == .alertFirstButtonReturn, let name = picker.titleOfSelectedItem {
                        self.respondJSON(task, dict: ["success": true, "name": name])
                    } else {
                        self.respondJSON(task, dict: ["success": true, "cancelled": true])
                    }
                }

                NSApp.activate(ignoringOtherApps: true)
                if let window = webView?.window {
                    self.activeShortcutSheet = (id: id, parent: window, sheet: alert.window)
                    alert.beginSheetModal(for: window, completionHandler: finish)
                } else {
                    finish(alert.runModal())
                }
            }
        }
    }

    /// What the notch shows someone new who has saved nothing, so that Studio shows the same.
    static func startingItems(store: StudioStore) -> [[String: Any]]? {
        guard StartingLayout.isNewUser, store.workspace["profiles"] == nil, store.workspaceLoadError == nil else { return nil }
        return StartingLayout.items
    }

    /// For first launch: whether this Mac has run Brim before, and the look someone new starts on.
    static func firstLook(store: StudioStore) -> [String: Any] {
        let saved = AppSettings.savedNotchLook.flatMap(NotchLook.init(rawValue:))
        let usedBefore = StartingLayout.saved == .updating || saved != nil || AppSettings.hasSavedSimulatorChoice || FileManager.default.fileExists(atPath: store.file.path)
        return ["usedBefore": usedBefore, "look": (saved ?? AppSettings.newUserNotchLook).rawValue]
    }

    private func nativeBarAppRows() -> [[String: String]] {
        TouchBarController.shared.blacklistAppIdentifiers.map { bundleId in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
            let name = url?.deletingPathExtension().lastPathComponent ?? bundleId
            return ["bundleId": bundleId, "name": name]
        }.sorted { $0["name", default: ""].localizedCaseInsensitiveCompare($1["name", default: ""]) == .orderedAscending }
    }

    private func taskMethod(_ task: WKURLSchemeTask) -> String { task.request.httpMethod ?? "GET" }

    // MARK: - Static File Serving

    private func serveStaticFile(_ task: WKURLSchemeTask, path: String) {
        var filePath = path
        if filePath == "/" || filePath.isEmpty { filePath = "/index.html" }

        // Remove leading slash for path construction
        let relativePath = String(filePath.dropFirst())
        let fileURL = webRoot.appendingPathComponent(relativePath).resolvingSymlinksInPath().standardizedFileURL
        guard fileURL.path.hasPrefix(webRoot.standardizedFileURL.path + "/") else { respond(task,data:Data(),mimeType:"text/plain",statusCode:403); return }

        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            respond(task, data: "Not Found".data(using: .utf8)!, mimeType: "text/plain", statusCode: 404)
            return
        }

        let mimeType = mimeTypeForExtension(fileURL.pathExtension)
        respond(task, data: data, mimeType: mimeType, statusCode: 200)
    }

    private func respond(_ task: WKURLSchemeTask, data: Data, mimeType: String, statusCode: Int) {
        let url = task.request.url ?? URL(string: "\(AppSchemeHandler.scheme)://app/")!
        let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": mimeType,
            "Content-Length": "\(data.count)",
            "X-Content-Type-Options": "nosniff",
            "Content-Security-Policy": "default-src 'self' mtmr-app://app; img-src 'self' mtmr-app://app data:; style-src 'self' mtmr-app://app 'unsafe-inline'; object-src 'none'; base-uri 'none'; frame-src 'none'; form-action 'none'",
        ])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func respondJSON(_ task: WKURLSchemeTask, dict: [String: Any], statusCode: Int = 200) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else {
            let fallback = "{\"success\":false,\"error\":\"JSON serialization failed\"}".data(using: .utf8)!
            respond(task, data: fallback, mimeType: "application/json", statusCode: 500)
            return
        }
        respond(task, data: data, mimeType: "application/json", statusCode: statusCode)
    }

    private func readRequestBody(_ request: URLRequest, limit: Int) -> (data: Data?, tooLarge: Bool) {
        if let body = request.httpBody {
            return body.count <= limit ? (body, false) : (nil, true)
        }
        guard let stream = request.httpBodyStream else { return (nil, false) }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while true {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read < 0 { return (nil, false) }
            if data.count + read > limit { return (nil, true) }
            if read > 0 { data.append(buffer, count: read) }
            else { break }
        }
        return (data, false)
    }

    // MARK: - MIME Types

    private func mimeTypeForExtension(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html":  return "text/html"
        case "css":   return "text/css"
        case "js":    return "application/javascript"
        case "json":  return "application/json"
        case "png":   return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif":   return "image/gif"
        case "svg":   return "image/svg+xml"
        case "ico":   return "image/x-icon"
        case "woff":  return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf":   return "font/ttf"
        case "map":   return "application/json"
        default:      return "application/octet-stream"
        }
    }
}
