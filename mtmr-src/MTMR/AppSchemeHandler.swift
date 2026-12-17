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

class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "mtmr-app"

    private let webRoot: URL
    private let store: StudioStore
    private var panels: [ObjectIdentifier: NSSavePanel] = [:]
    private let maxBodyBytes = 10 * 1024 * 1024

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
        if path == "/api/touchbar" {
            if taskMethod(urlSchemeTask) == "POST" {
                guard let data = urlSchemeTask.request.httpBody ?? readStreamBody(urlSchemeTask.request.httpBodyStream),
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
                guard let data = urlSchemeTask.request.httpBody ?? readStreamBody(urlSchemeTask.request.httpBodyStream),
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
                guard let data = urlSchemeTask.request.httpBody ?? readStreamBody(urlSchemeTask.request.httpBodyStream),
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
        if path == "/api/studio" {
            do {
                if taskMethod(urlSchemeTask) == "POST" {
                    guard let data = urlSchemeTask.request.httpBody ?? readStreamBody(urlSchemeTask.request.httpBodyStream), let request = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw URLError(.badServerResponse) }
                    let workspace = request["workspace"] as? [String:Any] ?? request
                    try store.save(workspace,allowReplacingUnreadable:request["replaceUnreadable"] as? Bool == true)
                }
                let controller=TouchBarController.shared
                let query=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
                let statusOnly=query.contains { $0.name == "statusOnly" && $0.value == "1" }
                var response: [String: Any] = ["success": true,"workspaceLoadError":store.workspaceLoadError.map { $0 as Any } ?? NSNull(),"activeProfile":store.activeProfile,"enabled":AppSettings.touchBarEnabled,"keepControlStrip":AppSettings.showControlStripState]
                if StudioWorkspaceResponsePolicy.includesWorkspace(method:taskMethod(urlSchemeTask),statusOnly:statusOnly) {
                    response["workspace"] = store.apiWorkspace
                }
                response["layoutCapacity"] = controller.studioLayoutCapacity.map { $0 as Any } ?? NSNull()
                response["studioGroupPath"] = controller.studioGroupPath
                response["nativeBarApps"] = nativeBarAppRows()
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
                guard let data = urlSchemeTask.request.httpBody ?? readStreamBody(urlSchemeTask.request.httpBodyStream),
                      let object = try JSONSerialization.jsonObject(with:data) as? [String:Any],
                      object["version"] as? Int == 1, object["profiles"] is [String:Any] else { throw URLError(.badServerResponse) }
                try StudioStore.validateLayoutLimits(object)
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "Touch Bar Studio.json"
                panel.allowedContentTypes = [.json]
                present(panel, for: urlSchemeTask) { url in
                    try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys]).write(to:url,options:.atomic)
                    return ["success":true]
                }
            } catch { respondJSON(urlSchemeTask,dict:["success":false,"error":error.localizedDescription],statusCode:400) }
            return
        }
        let query = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
        func value(_ name: String) -> String { query.first { $0.name == name }?.value ?? "" }
        if path == "/api/profile-icon" {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:value("bundleId")) else { respondJSON(urlSchemeTask,dict:["success":false]); return }
            let icon = NSWorkspace.shared.icon(forFile:url.path)
            icon.size = NSSize(width:32,height:32)
            guard let tiff = icon.tiffRepresentation, let bitmap = NSBitmapImageRep(data:tiff), let png = bitmap.representation(using:.png,properties:[:]) else { respondJSON(urlSchemeTask,dict:["success":false]); return }
            respondJSON(urlSchemeTask,dict:["success":true,"iconData":"data:image/png;base64," + png.base64EncodedString()]); return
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
        if path == "/api/choose", taskMethod(urlSchemeTask) == "POST", ["image","app"].contains(value("kind")) {
            let panel = NSOpenPanel()
            let app = value("kind") == "app"
            panel.allowedContentTypes = app ? [.applicationBundle] : [.image]
            if app { panel.directoryURL = URL(fileURLWithPath:"/Applications") }
            present(panel, for:urlSchemeTask) { url in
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

    private func present(_ panel: NSSavePanel, for task: WKURLSchemeTask, result: @escaping (URL) throws -> [String:Any]) {
        let id = ObjectIdentifier(task)
        panels[id] = panel
        panel.begin { [weak self, weak panel] response in
            guard let self, let panel, self.panels.removeValue(forKey:id) === panel else { return }
            guard response == .OK, let url = panel.url else {
                self.respondJSON(task,dict:["success":true,"cancelled":true])
                return
            }
            do { self.respondJSON(task,dict:try result(url)) }
            catch { self.respondJSON(task,dict:["success":false,"error":error.localizedDescription],statusCode:400) }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        panels.removeValue(forKey:ObjectIdentifier(task))?.cancel(nil)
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

    private func readStreamBody(_ stream: InputStream?) -> Data? {
        guard let stream = stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while true {
            let read = stream.read(buffer, maxLength: bufferSize)
            guard read >= 0, data.count + read <= maxBodyBytes else { return nil }
            if read > 0 { data.append(buffer, count: read) }
            else { break }
        }
        return data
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
