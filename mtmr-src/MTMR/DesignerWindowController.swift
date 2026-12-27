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
    private var waitsToClearNotch = false
    private var releaseTarget: [String: Any]?
    private var dragID: String?
    private var studioTabActive = false
    private var activityObservers: [NSObjectProtocol] = []
    /// A look and palette being tried before they are kept. Never saved, and only on the notch while Studio holds it.
    private var trial: (look: NotchLook?, palette: NotchPalette?) = (nil, nil)

    /// Edits in Studio that have not been applied. Reported by the editor.
    private(set) var hasUnsavedChanges = false { didSet { window?.isDocumentEdited = hasUnsavedChanges } }
    private(set) var canSave = false
    private var isConfirming = false
    var isKeyWindow: Bool { window?.isKeyWindow == true }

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

    /// WebKit puts a page to sleep once it has been out of sight for eight minutes. A sleeping page
    /// can't answer when asked for a frame, and the screen's timer then runs until the window returns.
    static func webConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        if #available(macOS 14.0, *) { config.preferences.inactiveSchedulingPolicy = WKPreferences.InactiveSchedulingPolicy.none }
        return config
    }

    /// `tab` is one of the editor's own tab names.
    func showWindow(tab: String? = nil) {
        // If window exists, just bring it forward
        if let window = window {
            if let tab { webView?.evaluateJavaScript("window.__brimShowTab?.('\(tab)')", completionHandler: nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Create WKWebView with preferences
        let config = Self.webConfiguration()
        if !compact {
            config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "brimNotch")
        }
        if compact {
            config.userContentController.addUserScript(WKUserScript(source:"document.documentElement.classList.add('compact-launcher');",injectionTime:.atDocumentEnd,forMainFrameOnly:true))
        }
        else {
            config.userContentController.addUserScript(WKUserScript(source: "document.documentElement.classList.add('native-window');", injectionTime: .atDocumentStart, forMainFrameOnly: true))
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
            alert.messageText = "Studio can’t open"
            alert.informativeText = "Part of Brim is missing. Reinstall Brim to fix this."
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
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = compact ? "Launcher" : "Brim"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: compact ? 500 : 900, height: compact ? 300 : 600)
        window.delegate = self
        window.contentView = webView
        window.center()
        watchForOtherApps()
        window.setFrameAutosaveName(compact ? "StudioLauncher" : "MTMRDesignerWindow")

        // The editor's header doubles as the title bar. An empty toolbar gives
        // the window controls the height to sit centered in it.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "StudioHeader")
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.backgroundColor = NotchPalette.current.paletteRim

        self.window = window

        // Load the designer from the app bundle
        if bundledWebAppURL != nil {
            let url = URL(string: "\(AppSchemeHandler.scheme)://app/index.html\(tab.map { "#\($0)" } ?? "")")!
            webView.load(URLRequest(url: url))

        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A link from the website arrived. The page asks for it, so no link text goes into a script.
    func showWebsiteNotch() {
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        showWindow()
        webView?.evaluateJavaScript("window.__brimWebsiteNotch?.()", completionHandler: nil)
    }

    /// The page starting over has forgotten what it was trying.
    func webView(_: WKWebView, didStartProvisionalNavigation _: WKNavigation!) {
        guard !compact else { return }
        cancelNotchEditing()
        trial = (nil, nil)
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

    // MARK: - Saving

    func save() {
        webView?.evaluateJavaScript("void window.__brimSave?.()", completionHandler: nil)
    }

    func undo(redo: Bool) {
        webView?.evaluateJavaScript("window.__brimUndo?.(\(redo))", completionHandler: nil)
    }

    /// Asks what to do with unsaved edits. Calls back with true when it is fine to go on.
    func confirmDiscardingChanges(completion: @escaping (Bool) -> Void) {
        guard hasUnsavedChanges, let window, let webView else { return completion(true) }
        guard !isConfirming, window.attachedSheet == nil else { return completion(false) }
        isConfirming = true
        if window.isMiniaturized { window.deminiaturize(nil) }
        let finish: (Bool) -> Void = { [weak self] proceed in
            self?.isConfirming = false
            if proceed { self?.hasUnsavedChanges = false }
            completion(proceed)
        }
        let alert = NSAlert()
        alert.messageText = "Do you want to apply the changes to your layout?"
        alert.informativeText = "Your changes will be lost if you don’t apply them."
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        let discard = alert.addButton(withTitle: "Don’t Apply")
        discard.hasDestructiveAction = true
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn:
                webView.callAsyncJavaScript("return await window.__brimSave()", in: nil, in: .page) { result in
                    if case let .success(value) = result { finish(value as? Bool == true) } else { finish(false) }
                }
            case .alertThirdButtonReturn: finish(true)
            default: finish(false)
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard hasUnsavedChanges else { return true }
        confirmDiscardingChanges { if $0 { sender.close() } }
        return false
    }

    // Without this, full screen keeps an empty toolbar strip above the header.
    func window(_: NSWindow, willUseFullScreenPresentationOptions _: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions {
        [.fullScreen, .autoHideMenuBar, .autoHideToolbar]
    }

    func windowDidEnterFullScreen(_: Notification) { setFullScreenLayout(true) }
    func windowWillExitFullScreen(_: Notification) { setFullScreenLayout(false) }

    private func setFullScreenLayout(_ fullScreen: Bool) {
        webView?.evaluateJavaScript("document.documentElement.classList.toggle('native-fullscreen', \(fullScreen))", completionHandler: nil)
        updateNotchRoom(isFullScreen: fullScreen)
    }

    /// The window cannot move down out of the notch's way in full screen, so its contents do.
    /// They stay there on every page, so the navigation holds still.
    private func updateNotchRoom(isFullScreen: Bool? = nil) {
        guard let window, !compact else { return }
        var room: CGFloat = 0
        if isFullScreen ?? window.styleMask.contains(.fullScreen), let screen = window.screen,
           let panel = TouchBarController.shared.editorNotch {
            room = Self.notchRoom(windowTop: window.frame.maxY, notchBottom: panel.expandedNotchBottomY(for: screen))
        }
        webView?.evaluateJavaScript("(root => { root.style.setProperty('--notch-room', '\(Int(room))px'); root.classList.toggle('has-notch-room', \(room > 0)); })(document.documentElement)", completionHandler: nil)
    }

    static func notchRoom(windowTop: CGFloat, notchBottom: CGFloat) -> CGFloat {
        windowTop > notchBottom ? ceil(windowTop - notchBottom + 10) : 0
    }

    private var displayObserver: NSObjectProtocol?

    /// The web view can't see Reduce Transparency, so the page is told.
    private func showTransparencyPreference() {
        let reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        webView?.evaluateJavaScript("document.documentElement.classList.toggle('reduce-transparency', \(reduces))", completionHandler: nil)
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) {
        showTransparencyPreference()
        if displayObserver == nil {
            displayObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.showTransparencyPreference()
            }
        }
        if window?.styleMask.contains(.fullScreen) == true { setFullScreenLayout(true) }
    }

    /// The header reports clicks on its empty areas, since web content covers the title bar.
    private func handleTitleBarClick(isDouble: Bool) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        if isDouble {
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window.performMiniaturize(nil)
            case "None": break
            default: window.performZoom(nil)
            }
            return
        }
        guard NSEvent.pressedMouseButtons & 1 != 0, let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: window.mouseLocationOutsideOfEventStream, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ) else { return }
        window.performDrag(with: event)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if !compact { syncStudioNotchHold() }
    }

    /// The notch being edited is the one on Studio's own screen.
    func windowDidChangeScreen(_: Notification) {
        guard NSEvent.pressedMouseButtons & 1 == 0 else {
            // Still being dragged over there.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.window != nil else { return }
                self.windowDidChangeScreen(Notification(name: NSWindow.didChangeScreenNotification))
            }
            return
        }
        syncStudioNotchHold()
    }

    func windowDidMove(_: Notification) { clearNotchSoon() }
    func windowDidResize(_: Notification) { clearNotchSoon() }

    /// Moved up over the notch, or zoomed: come back down once the mouse lets go.
    private func clearNotchSoon() {
        guard !compact, !waitsToClearNotch, TouchBarController.shared.editorNotch?.heldOpenForStudio == true else { return }
        waitsToClearNotch = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.waitsToClearNotch = false
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return self.clearNotchSoon() }
            if let panel = TouchBarController.shared.editorNotch, panel.heldOpenForStudio { self.ensureWindowClearsNotch(panel) }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !compact else { return }
        clearWidgetDrag()
        // Another app, or only a file picker of Brim's own? That is known once this has settled.
        DispatchQueue.main.async { [weak self] in self?.releaseNotchUnlessInFront() }
    }
    func windowDidMiniaturize(_: Notification) { releaseNotchUnlessInFront() }

    /// Brim is the app in use, even while a file picker or an alert has the keyboard.
    private var isInFront: Bool {
        guard let window else { return false }
        return window.isKeyWindow || (NSApp.isActive && window.isVisible && !window.isMiniaturized)
    }

    private func releaseNotchUnlessInFront() {
        guard !compact, window != nil, !isInFront else { return }
        cancelNotchEditing()
        TouchBarController.shared.editorNotch?.setStudioKeepOpen(false)
    }

    private func watchForOtherApps() {
        guard !compact, activityObservers.isEmpty else { return }
        activityObservers = [
            NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.releaseNotchUnlessInFront() },
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self, self.window != nil, self.studioTabActive else { return }
                self.syncStudioNotchHold()
            },
        ]
    }

    func windowWillClose(_ notification: Notification) {
        hasUnsavedChanges = false
        canSave = false
        if !compact {
            studioTabActive = false
            cancelNotchEditing()
            TouchBarController.shared.editorNotch?.setStudioKeepOpen(false)
            TouchBarController.shared.showPalette(.saved)
            trial = (nil, nil)
            webView?.configuration.userContentController.removeScriptMessageHandler(forName: "brimNotch", contentWorld: .page)
        }
        if let displayObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(displayObserver)
            self.displayObserver = nil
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
    func tryNotch(look: NotchLook?, palette: NotchPalette?) {
        if trial.palette != nil && palette == nil { TouchBarController.shared.showPalette(.saved) }
        trial = (look, palette)
        showTrial(studioTabActive && isInFront && TouchBarController.shared.editorNotch != nil)
    }

    /// The trial goes on the notch while Studio holds it, and comes off when it doesn't.
    func showTrial(_ holding: Bool) {
        let controller = TouchBarController.shared
        if let palette = trial.palette { controller.showPalette(holding ? palette : .saved) }
        let look = holding ? trial.look : nil
        guard NotchLook.trial != look else { return }
        NotchLook.trial = look
        controller.showLook(reveal: holding)
    }

    private func cancelNotchEditing() {
        showTrial(false)
        clearWidgetDrag()
        TouchBarController.shared.endEditorPreview()
    }

    private func clearWidgetDrag() {
        if let monitor = releaseMonitor { NSEvent.removeMonitor(monitor) }
        releaseMonitor = nil
        dragPanel?.cancelCarry()
        dragPanel = nil
        releaseTarget = nil
        dragID = nil
    }

    /// Studio can ask for the notch just before it is turned on, so take hold again once it is there.
    func notchAvailabilityChanged() {
        guard window != nil, !compact else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            if self.studioTabActive { self.syncStudioNotchHold() } else { self.updateNotchRoom() }
        }
    }

    private func syncStudioNotchHold() {
        updateNotchRoom()
        guard studioTabActive, isInFront,
              let panel = TouchBarController.shared.editorNotch else {
            TouchBarController.shared.editorNotch?.onStudioNotchEvent = nil
            TouchBarController.shared.editorNotch?.setStudioKeepOpen(false)
            showTrial(false)
            return
        }
        panel.onStudioNotchEvent = { [weak self] payload in
            self?.dispatchStudioNotchEvent(payload)
        }
        panel.setStudioKeepOpen(true, screen: window?.screen)
        showTrial(true)
        webView?.evaluateJavaScript("window.__brimNotchResync?.()", completionHandler: nil)
        ensureWindowClearsNotch(panel)
    }

    private func dispatchStudioNotchEvent(_ event: [String: Any]) {
        var payload = event
        payload["x"] = windowX(of: event["studioId"] as? String)
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        if let window, !window.isKeyWindow {
            window.makeKeyAndOrderFront(nil)
        }
        webView.evaluateJavaScript("window.__brimNotchEvent && window.__brimNotchEvent(\(json));", completionHandler: nil)
    }

    /// Where a tile on the notch is, across Studio's window, so its settings can sit under it.
    private func windowX(of studioId: String?) -> Any {
        guard let window, let studioId, let center = TouchBarController.shared.editorNotch?.tileCenter(studioId) else { return NSNull() }
        return Double(window.convertPoint(fromScreen: center).x)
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
        guard frame != win.frame else { return }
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
        case "unsaved":
            hasUnsavedChanges = body["edited"] as? Bool == true
            canSave = body["canSave"] as? Bool == true
            replyHandler(true, nil)
        case "titleBar":
            handleTitleBarClick(isDouble: body["double"] as? Bool == true)
            replyHandler(true, nil)
        case "trial":
            tryNotch(look: (body["look"] as? String).flatMap(NotchLook.init(rawValue:)),
                     palette: NotchPalette.all.first { $0.id == body["palette"] as? String })
            replyHandler(true, nil)
        case "selectHighlight":
            controller.editorNotch?.highlightStudioSelection(body["studioId"] as? String)
            replyHandler(["x": windowX(of: body["studioId"] as? String)], nil)
        case "palette":
            guard let id, let palette = NotchPalette.all.first(where: { $0.id == id }) else {
                replyHandler(false, nil); return
            }
            controller.showPalette(palette)
            window?.backgroundColor = palette.paletteRim
            if body["reveal"] as? Bool == true, window?.isKeyWindow == true,
               let panel = controller.editorNotch, panel.isVisible, !panel.isNotchOpen {
                panel.revealEditorPreview(animated: true)
            }
            replyHandler(true, nil)
        case "begin":
            clearWidgetDrag()
            guard let id, window?.isKeyWindow == true, NSEvent.pressedMouseButtons & 1 != 0,
                  let panel = controller.editorNotch else { replyHandler(false,nil); return }
            guard panel.pickUp(id: (body["item"] as? [String: Any])?["studioId"] as? String ?? id, item: body["item"] as? [String: Any] ?? [:],
                               name: body["name"] as? String ?? "", symbol: body["symbol"] as? String ?? "",
                               home: body["home"] as? [String: Any], groups: Set(body["groups"] as? [String] ?? [])) else {
                replyHandler(false, nil); return
            }
            dragID = id
            dragPanel = panel
            // Capture the actual release before WebKit dispatches pointerup.
            releaseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                guard let self else { return event }
                self.releaseTarget = self.dragPanel?.putDown(release: event) == nil ? nil : self.dragPanel?.droppedPayload
                if let monitor = self.releaseMonitor { NSEvent.removeMonitor(monitor) }
                self.releaseMonitor = nil
                return event
            }
            replyHandler(true,nil)
        case "finish":
            let target = id != nil && id == dragID ? releaseTarget : nil
            if id == dragID { clearWidgetDrag() }
            var reply = target ?? [:]
            if target != nil { reply["dropped"] = true }
            replyHandler(reply, nil)
        case "cancel":
            if id == dragID { clearWidgetDrag() }
            replyHandler(true,nil)
        case "preview":
            guard isInFront, let items = body["items"] as? [[String:Any]] else {
                replyHandler(false,nil); return
            }
            let persistent = body["persistent"] as? Bool == true
            controller.editorNotch?.isLookOnly = body["lookOnly"] as? Bool == true
            let shown = controller.previewEditorLayout(items, persistent: persistent, isGroup: body["isGroup"] as? Bool == true,
                                                       groupPlace: body["groupPlace"] as? [Int] ?? [], defaults: Set(body["defaults"] as? [String] ?? []),
                                                       stills: body["stills"] as? Bool == true)
            updateNotchRoom()
            if shown, let selectedId = body["selectedId"] as? String {
                controller.editorNotch?.highlightStudioSelection(selectedId)
            } else if shown, body.keys.contains("selectedId") {
                controller.editorNotch?.highlightStudioSelection(nil)
            }
            let overflow = controller.editorNotch?.overflowingWings ?? []
            var reply: [String: Any] = ["shown": shown, "overflow": overflow, "sides": controller.editorNotch?.hasSides != false,
                                        "excess": Double(controller.editorNotch?.excessWidth ?? 0), "x": windowX(of: body["selectedId"] as? String)]
            // Which widgets are half height and which share a place, so Studio can leave those pairs alone.
            if shown, let columns = controller.editorNotch?.columns { reply.merge(columns) { $1 } }
            replyHandler(reply, nil)
        default: replyHandler(false,nil)
        }
    }
}
