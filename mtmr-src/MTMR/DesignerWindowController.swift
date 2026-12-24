//
//  DesignerWindowController.swift
//  MTMR
//
//  MTMR Designer — native window embedding the web-based Touch Bar designer.
//  Uses bundled web files when available (production), falls back to localhost (development).
//

import Cocoa
import WebKit

class DesignerWindowController: NSObject, NSWindowDelegate, WKUIDelegate, WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, url.scheme == AppSchemeHandler.scheme, url.host == "app", url.port == nil {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated, let url = action.request.url, url.scheme == "https" {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }
    static let shared = DesignerWindowController()
    static let launcher: DesignerWindowController = { let controller = DesignerWindowController(); controller.compact = true; return controller }()
    var compact = false

    private var window: NSWindow?
    private var webView: WKWebView?
    private weak var dragPanel: StudioSimulator?
    private var releaseMonitor: Any?
    private var releaseTarget: [String:Any]?
    private var dragID: String?
    private var studioTabActive = false

    /// Returns the path to bundled web app files, or nil if the bundle is incomplete.
    private var bundledWebAppURL: URL? {
        guard let resourcePath = Bundle.main.resourcePath else { return nil }
        let webAppPath = (resourcePath as NSString).appendingPathComponent("WebApp")
        let indexPath = (webAppPath as NSString).appendingPathComponent("index.html")
        if FileManager.default.fileExists(atPath: indexPath) {
            return URL(fileURLWithPath: webAppPath)
        }
        return nil
    }

    /// Whether the app has bundled web files (production build).
    var isBundled: Bool {
        return bundledWebAppURL != nil
    }

    func showWindow() {
        // If window exists, just bring it forward
        if let window = window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Create WKWebView with preferences
        let config = WKWebViewConfiguration()
        if !compact {
            config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "brimNotch")
        }
        if compact {
            config.userContentController.addUserScript(WKUserScript(source:"document.documentElement.classList.add('compact-launcher');",injectionTime:.atDocumentEnd,forMainFrameOnly:true))
        }
#if DEBUG
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
#endif

        // Register custom scheme handler for bundled mode
        if let webRoot = bundledWebAppURL {
            let handler = AppSchemeHandler(webRoot: webRoot)
            config.setURLSchemeHandler(handler, forURLScheme: AppSchemeHandler.scheme)
            NSLog("MTMR 2026: Using bundled web app from %@", webRoot.path)
        } else {
            let alert = NSAlert()
            alert.messageText = "Studio’s editor is missing"
            alert.informativeText = "Reinstall the app or rebuild it with build-local.sh."
            alert.runModal()
            return
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.uiDelegate = self
        webView.navigationDelegate = self
        self.webView = webView

        // Create window
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: compact ? 700 : 1280, height: compact ? 480 : 820),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = compact ? "Launcher" : "Brim"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: compact ? 500 : 900, height: compact ? 300 : 600)
        window.delegate = self
        window.contentView = webView
        window.center()
        window.setFrameAutosaveName(compact ? "StudioLauncher" : "MTMRDesignerWindow")

        // Dark title bar to match the designer UI
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(red: 0.063, green: 0.063, blue: 0.075, alpha: 1.0) // #101013

        self.window = window

        // Load the designer from the app bundle
        if bundledWebAppURL != nil {
            let url = URL(string: "\(AppSchemeHandler.scheme)://app/index.html")!
            webView.load(URLRequest(url: url))

        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // HTML file inputs need an explicit host panel in the embedded editor.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = !parameters.allowsDirectories
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
        if let window = webView.window { panel.beginSheetModal(for:window, completionHandler:complete) }
        else { panel.begin(completionHandler:complete) }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = "Brim"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle:"Continue").keyEquivalent = ""
        alert.addButton(withTitle:"Cancel").keyEquivalent = "\r"
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            completionHandler(response == .alertFirstButtonReturn)
        }
        if let window = webView.window { alert.beginSheetModal(for:window, completionHandler:complete) }
        else { complete(alert.runModal()) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = "Brim"
        alert.informativeText = message
        alert.addButton(withTitle:"OK")
        if let window = webView.window { alert.beginSheetModal(for:window) { _ in completionHandler() } }
        else { alert.runModal(); completionHandler() }
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        if !compact { syncStudioNotchHold() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if !compact {
            cancelNotchEditing()
            TouchBarController.shared.editorNotch?.setStudioKeepOpen(false)
        }
    }

    func windowWillClose(_ notification: Notification) {
        if !compact {
            studioTabActive = false
            cancelNotchEditing()
            TouchBarController.shared.editorNotch?.setStudioKeepOpen(false)
            TouchBarController.shared.showPalette(.saved)
            webView?.configuration.userContentController.removeScriptMessageHandler(forName: "brimNotch", contentWorld: .page)
        }
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        window?.delegate = nil
        window?.contentView = nil
        window = nil
        webView = nil
    }
}

extension DesignerWindowController: WKScriptMessageHandlerWithReply {
    private func cancelNotchEditing() {
        clearWidgetDrag()
        TouchBarController.shared.endEditorPreview()
    }

    private func clearWidgetDrag() {
        if let monitor = releaseMonitor { NSEvent.removeMonitor(monitor) }
        releaseMonitor = nil
        _ = dragPanel?.finishEditorDrag(cancelled: true)
        dragPanel = nil
        releaseTarget = nil
        dragID = nil
    }

    private func syncStudioNotchHold() {
        guard studioTabActive, window?.isKeyWindow == true,
              let panel = TouchBarController.shared.editorNotch else {
            TouchBarController.shared.editorNotch?.onStudioNotchEvent = nil
            TouchBarController.shared.editorNotch?.onDirectAction = nil
            TouchBarController.shared.editorNotch?.setStudioKeepOpen(false)
            return
        }
        panel.onStudioNotchEvent = { [weak self] payload in
            self?.dispatchStudioNotchEvent(payload)
        }
        panel.onDirectAction = { [weak self] action, studioId, zone in
            var payload: [String: Any] = ["action": action, "studioId": studioId]
            if let zone { payload["zone"] = zone }
            self?.dispatchDirectAction(payload)
        }
        panel.setStudioKeepOpen(true, screen: window?.screen)
        ensureWindowClearsNotch(panel)
    }

    private func dispatchStudioNotchEvent(_ payload: [String: Any]) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        if let window, !window.isKeyWindow {
            window.makeKeyAndOrderFront(nil)
        }
        webView.evaluateJavaScript("window.__brimNotchEvent && window.__brimNotchEvent(\(json));", completionHandler: nil)
    }

    private func dispatchDirectAction(_ payload: [String: Any]) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        if let window, !window.isKeyWindow {
            window.makeKeyAndOrderFront(nil)
        }
        webView.evaluateJavaScript("window.__brimNotchDirectAction?.(\(json));", completionHandler: nil)
    }

    private func ensureWindowClearsNotch(_ panel: StudioSimulator) {
        guard let win = window, let screen = win.screen, !win.styleMask.contains(.fullScreen) else { return }
        let safeTopY = panel.expandedNotchBottomY(for: screen) - 10
        var frame = win.frame
        guard frame.maxY > safeTopY else { return }
        let visibleMinY = screen.visibleFrame.minY
        let maxHeight = max(win.minSize.height, safeTopY - visibleMinY)
        if frame.height > maxHeight {
            frame.size.height = maxHeight
        }
        frame.origin.y = max(visibleMinY, safeTopY - frame.height)
        win.setFrame(frame, display: true, animate: true)
    }

    func userContentController(_ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.webView === webView, message.frameInfo.isMainFrame,
              let url = message.frameInfo.request.url, url.scheme == AppSchemeHandler.scheme,
              url.host == "app", let body = message.body as? [String:Any],
              let action = body["action"] as? String else { replyHandler(nil, "Invalid source"); return }
        let controller = TouchBarController.shared
        let id = body["id"] as? String
        switch action {
        case "studioActive":
            studioTabActive = body["active"] as? Bool == true
            if !studioTabActive {
                TouchBarController.shared.endEditorPreview()
            }
            syncStudioNotchHold()
            replyHandler(true, nil)
        case "selectHighlight":
            controller.editorNotch?.highlightStudioSelection(body["studioId"] as? String)
            replyHandler(true, nil)
        case "palette":
            guard let id, let palette = NotchPalette.all.first(where: { $0.id == id }) else {
                replyHandler(false, nil); return
            }
            controller.showPalette(palette)
            if body["reveal"] as? Bool == true, window?.isKeyWindow == true,
               let panel = controller.editorNotch, panel.isVisible, !panel.isNotchOpen {
                panel.revealEditorPreview(animated: true)
            }
            replyHandler(true, nil)
        case "begin":
            clearWidgetDrag()
            guard let id, window?.isKeyWindow == true, NSEvent.pressedMouseButtons & 1 != 0,
                  let panel = controller.editorNotch else { replyHandler(false,nil); return }
            dragID = id
            dragPanel = panel
            panel.beginEditorDrag(lanes: body["lanes"] as? [[Double]] ?? [])
            // Capture the actual release before WebKit dispatches pointerup.
            releaseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                guard let self else { return event }
                self.releaseTarget = self.dragPanel?.finishEditorDrag(release: event)
                if let monitor = self.releaseMonitor { NSEvent.removeMonitor(monitor) }
                self.releaseMonitor = nil
                return event
            }
            replyHandler(true,nil)
        case "finish":
            let target = id != nil && id == dragID ? releaseTarget : nil
            if id == dragID { clearWidgetDrag() }
            replyHandler(target ?? [:], nil)
        case "cancel":
            if id == dragID { clearWidgetDrag() }
            replyHandler(true,nil)
        case "preview":
            guard window?.isKeyWindow == true, let items = body["items"] as? [[String:Any]] else {
                replyHandler(false,nil); return
            }
            let persistent = body["persistent"] as? Bool == true
            let shown = controller.previewEditorLayout(items, persistent: persistent)
            if shown, let selectedId = body["selectedId"] as? String {
                controller.editorNotch?.highlightStudioSelection(selectedId)
            } else if shown, body.keys.contains("selectedId") {
                controller.editorNotch?.highlightStudioSelection(nil)
            }
            let overflow = controller.editorNotch?.overflowingWings ?? []
            replyHandler(["shown":shown, "overflow":overflow] as [String:Any], nil)
        default: replyHandler(false,nil)
        }
    }
}
