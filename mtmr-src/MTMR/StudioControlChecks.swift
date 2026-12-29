import Cocoa
import ApplicationServices
import CoreLocation
import EventKit
import ImageIO
import PDFKit
import WebKit

struct ResolvePageCheckboxSnapshot {
    let role: String
    let label: String
    let selected: Bool
}

enum ResolvePageDetection {
    static let labels: [String: String] = [
        "media":"Media", "photo":"Photo", "cut":"Cut", "edit":"Edit",
        "fusion":"Fusion", "color":"Color", "fairlight":"Fairlight", "deliver":"Deliver"
    ]

    static func selectedPage(in snapshots: [ResolvePageCheckboxSnapshot]) -> String? {
        let recognized = snapshots.filter { snapshot in
            snapshot.role == "AXCheckBox" && labels.values.contains(snapshot.label)
        }
        guard recognized.count >= 3 else { return nil }
        let selected = recognized.filter(\.selected)
        guard selected.count == 1 else { return nil }
        return labels.first { $0.value == selected[0].label }?.key
    }

    static func shouldResetManualOverride(previousProcess: pid_t?, currentProcess: pid_t) -> Bool {
        previousProcess != nil && previousProcess != currentProcess
    }

    static func detect(processIdentifier: pid_t) -> (page: String?, status: String) {
        guard AXIsProcessTrusted() else { return (nil,"accessibility-required") }
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application,0.01)
        guard let mainWindow = axElement(application,kAXMainWindowAttribute),
              let focusedWindow = axElement(application,kAXFocusedWindowAttribute),
              CFEqual(mainWindow,focusedWindow),
              axString(mainWindow,kAXRoleAttribute) == kAXWindowRole,
              axString(mainWindow,kAXSubroleAttribute) == kAXStandardWindowSubrole,
              let children = axArray(mainWindow,kAXChildrenAttribute) else {
            return (nil,"window-unavailable")
        }
        let snapshots = children.prefix(64).compactMap { child -> ResolvePageCheckboxSnapshot? in
            guard axString(child,kAXRoleAttribute) == kAXCheckBoxRole,
                  let label = axString(child,kAXDescriptionAttribute) ?? axString(child,kAXTitleAttribute),
                  labels.values.contains(label),
                  let value = axValue(child,kAXValueAttribute) as? NSNumber else { return nil }
            return ResolvePageCheckboxSnapshot(role:kAXCheckBoxRole,label:label,selected:value.boolValue)
        }
        guard snapshots.filter({ $0.role == kAXCheckBoxRole }).count >= 3 else { return (nil,"page-unknown") }
        guard let page = selectedPage(in:snapshots) else { return (nil,"page-ambiguous") }
        return (page,"detected")
    }

    private static func axValue(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,attribute as CFString,&value) == .success else { return nil }
        return value
    }
    private static func axElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = axValue(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }
    private static func axArray(_ element: AXUIElement, _ attribute: String) -> [AXUIElement]? {
        axValue(element,attribute) as? [AXUIElement]
    }
    private static func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        axValue(element,attribute) as? String
    }
}

enum StudioFocusRefreshPolicy {
    static func signature(profileIdentifier: String, items: [[String: Any]], bundleIdentifier: String?, blacklisted: Bool = false, selectionContext: String? = nil) -> String? {
        let visibleItems = filterVisibleItems(items, bundleIdentifier: bundleIdentifier)
        guard let data = try? JSONSerialization.data(withJSONObject: visibleItems, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return profileIdentifier + "\nblacklisted:\(blacklisted)\ncontext:\(selectionContext ?? "")\n" + json
    }

    private static func filterVisibleItems(_ items: [[String: Any]], bundleIdentifier: String?) -> [[String: Any]] {
        items.compactMap { source in
            if let pattern = source["matchAppId"] as? String {
                guard let bundleIdentifier else { return nil }
                guard let regex = StudioStore.safeRegex(pattern) else { return nil }
                let range = NSRange(location: 0, length: bundleIdentifier.utf16.count)
                guard regex.firstMatch(in: bundleIdentifier, range: range) != nil else { return nil }
            }

            var item = source
            if let children = source["items"] as? [[String: Any]] {
                item["items"] = filterVisibleItems(children, bundleIdentifier: bundleIdentifier)
            }
            return item
        }
    }

    static func shouldRefresh(previous: String?, next: String?) -> Bool {
        guard let previous, let next else { return true }
        return previous != next
    }
}

/// Read-only runtime checks: decode defaults and render local status controls without sending actions.
#if STUDIO_SELF_TEST
enum StudioControlChecks {
    // Supply only a deterministic release point. WebKit still handles the
    // pointer sequence, draft, inspector and preview serialization.
    private final class EditorDropCheck: NSObject, WKScriptMessageHandlerWithReply {
        var dragID: String?
        var validPreview = false
        var paletteRequests: [String] = []
        let store: StudioStore

        init(store: StudioStore) { self.store = store }

        func userContentController(_ controller: WKUserContentController,
            didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
            guard let body = message.body as? [String:Any] else { replyHandler(false,nil); return }
            switch body["action"] as? String {
            case "studioActive":
                replyHandler(true, nil)
            case "selectHighlight":
                replyHandler(["x": NSNull()], nil)
            case "palette":
                guard let id = body["id"] as? String, body["reveal"] as? Bool == true,
                      NotchPalette.all.contains(where: { $0.id == id }) else { replyHandler(false,nil); return }
                paletteRequests.append(id)
                replyHandler(true,nil)
            case "begin":
                // Study joins the other things that open apps, in the middle.
                guard let home = body["home"] as? [String: Any], home["zone"] as? String == "bar",
                      let item = body["item"] as? [String: Any], item["studioId"] is String, store.validates([item]) else {
                    replyHandler(false,nil); return
                }
                dragID = body["id"] as? String
                replyHandler(true,nil)
            case "finish" where dragID != nil && dragID == body["id"] as? String:
                dragID = nil
                replyHandler(["dropped": true],nil)
            case "preview":
                let items = body["items"] as? [[String:Any]] ?? []
                validPreview = store.validates(items) && items.contains {
                    $0["notchZone"] == nil && $0["title"] as? String == "Study"
                }
                replyHandler(["shown": true, "overflow": [String](), "excess": 0, "x": 420] as [String: Any],nil)
            default: replyHandler(false,nil)
            }
        }
    }

    static func runEditorCheck() {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let root = Bundle.main.resourceURL!.appendingPathComponent("WebApp")
        let isolatedDir = FileManager.default.temporaryDirectory.appendingPathComponent("Brim-editor-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: isolatedDir) }
        let isolatedStore = StudioStore(directory: isolatedDir)
        let dropCheck = EditorDropCheck(store: isolatedStore)
        configuration.userContentController.addScriptMessageHandler(dropCheck,contentWorld:.page,name:"brimNotch")
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        defer { AppSettings.clearSessionOverrides() }
        configuration.setURLSchemeHandler(AppSchemeHandler(webRoot:root, store: isolatedStore), forURLScheme:AppSchemeHandler.scheme)
        let web = WKWebView(frame:NSRect(x:0,y:0,width:1100,height:760),configuration:configuration)
        web.load(URLRequest(url:URL(string:"mtmr-app://app/index.html")!))
        let deadline = Date().addingTimeInterval(20)
        var ready = false
        var pending = false
        while !ready && Date() < deadline {
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            if pending || web.isLoading { continue }
            pending = true
            web.callAsyncJavaScript("""
                if (!document.querySelector('.studio-shell') || !document.querySelector('.welcome')) return false;
                const result = await fetch('/api/studio?statusOnly=1');
                const status = await result.json();
                const removed = await fetch('/api/open');
                const badSimMethod = await fetch('/api/simulator');
                const badShortcutMethod = await fetch('/api/choose-shortcut');
                const appsRes = await fetch('/api/installed-apps');
                const appsPayload = await appsRes.json();
                const badAppsMethod = await fetch('/api/installed-apps', { method: 'POST' });
                return result.ok && status.success && !status.workspace && Array.isArray(status.nativeBarApps) &&
                    Object.prototype.hasOwnProperty.call(status, 'simulatorRenderer') &&
                    appsRes.ok && appsPayload.success && Array.isArray(appsPayload.apps) && appsPayload.apps.length > 0 &&
                    removed.status === 404 && badSimMethod.status === 405 && badShortcutMethod.status === 405 &&
                    badAppsMethod.status === 405;
                """, arguments:[:], in:nil, in:.page) { result in
                pending = false
                ready = (try? result.get() as? Bool) == true
                if case let .failure(error) = result { print(error.localizedDescription) }
            }
        }
        precondition(ready, "Bundled editor or read-only Studio bridge did not load")
        let savedLook = UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.notchLook")
        defer {
            if let savedLook { UserDefaults.standard.set(savedLook, forKey: "nz.caylum.touchbarstudio.notchLook") }
            else { UserDefaults.standard.removeObject(forKey: "nz.caylum.touchbarstudio.notchLook") }
        }
        // Exercise React's real controls in the isolated editor without starting a session.
        var sessionResult: Bool?
        web.callAsyncJavaScript("""
            const wait = () => new Promise(resolve => setTimeout(resolve, 80));
            const deviceBtns = document.querySelectorAll('.welcome .device-card');
            if (deviceBtns.length !== 2) return false;
            document.querySelector('.welcome button.primary').click();
            await wait();
            // This store has never seen Brim, so a look comes next.
            if (!document.querySelector('.welcome-looks')) return false;
            document.querySelector('.welcome button.primary').click();
            await wait();
            if (document.querySelector('.welcome')) return false;
            const tabs = document.querySelectorAll('.studio-header nav button');
            tabs[3].click();
            await wait();
            for (const [i,id] of ['tide','iris','daybreak'].entries()) {
                const swatch = document.querySelectorAll('.theme-presets button')[i];
                swatch.click();
                await wait();
                if (swatch.getAttribute('aria-pressed') !== 'true' ||
                    document.querySelector('.studio-shell').dataset.palette !== id ||
                    document.querySelectorAll('.theme-presets [aria-pressed="true"]').length !== 1 ||
                    getComputedStyle(tabs[0].parentElement).borderWidth !== '0px') return false;
            }
            // Verify Touch Bar mode shows the bottom Touch Bar preview and hides Notch wings & File shelf;
            // Notch mode shows no notch of its own: the real one is the editor.
            if (document.querySelectorAll('.settings-device-grid button').length !== 2) return false;
            document.querySelectorAll('.settings-device-grid button')[1].click();
            await wait();
            tabs[0].click();
            await wait();
            if (document.querySelector('.notch-guide') || document.querySelector('[aria-label="Add File Shelf"]') || !document.querySelector('.touchbar-frame')) return false;
            tabs[3].click();
            await wait();
            document.querySelectorAll('.settings-device-grid button')[0].click();
            await wait();
            await wait();
            tabs[0].click();
            await wait();
            if (!document.querySelector('.notch-guide') || !document.querySelector('[aria-label="Add File Shelf"]') || document.querySelector('.touchbar-frame') || document.querySelector('.notch-preview-container')) return false;
            const key = document.querySelector('[aria-label="Add Study Mode"]').closest('article').querySelector('.widget-face');
            const rect = key.getBoundingClientRect();
            function pointer(type, x, y) {
                key.dispatchEvent(new PointerEvent(type, {pointerId:1, pointerType:'mouse', isPrimary:true,
                    bubbles:true, button:0, buttons:type==='pointerup'?0:1, clientX:x, clientY:y}));
            }
            pointer('pointerdown',rect.x+20,rect.y+16);
            pointer('pointermove',rect.x+20,rect.y-20);
            await wait();
            pointer('pointermove',640,-70);
            await wait();
            pointer('pointerup',640,-70);
            for (let i = 0; i < 20 && !document.querySelector('.session-editor'); i++) await wait();
            if (!document.querySelector('.notch-guide [data-tile-id]')) return false;
            const editor = document.querySelector('.session-editor');
            if (!editor || !editor.querySelector('.session-test').disabled) return false;
            const addAppBtn = Array.from(editor.querySelectorAll('button')).find(b => b.textContent.trim() === '+ Add app');
            if (!addAppBtn) return false;
            addAppBtn.click();
            await wait();
            const firstOption = editor.querySelector('.session-app-option');
            if (!firstOption) return false;
            firstOption.click();
            await wait();
            const field = editor.querySelector('textarea');
            Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field,'https://example.org');
            field.dispatchEvent(new Event('input',{bubbles:true}));
            await wait();
            const items = JSON.parse(localStorage.getItem('touchbar-studio-profiles')).default.items;
            const study = items.find(item => item.actions?.[0]?.action === 'launchSession');
            return !editor.querySelector('.session-test').disabled &&
                Array.isArray(study?.actions[0].session.apps) && study.actions[0].session.apps.length === 1 &&
                study?.actions[0].session.websites[0] === 'https://example.org' &&
                !!document.querySelector('[aria-label="Add Work Mode"]');
            """, arguments:[:], in:nil, in:.page) { result in
                sessionResult = (try? result.get() as? Bool) == true
                if case let .failure(error) = result { print(error.localizedDescription) }
            }
        let sessionDeadline = Date().addingTimeInterval(10)
        while sessionResult == nil && Date() < sessionDeadline {
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        }
        precondition(dropCheck.paletteRequests == ["tide", "iris", "daybreak"], "Palette preview requests did not match the editor")
        print("PASS: WebKit selects all three palettes and sends the matching notch preview requests.")
        precondition(sessionResult == true, "Could not configure a Study session")
        // The look picker, clicked for real: the choice must hold after the Mac answers and after a reload.
        func script(_ source: String) -> Bool {
            var answer: Bool?
            web.callAsyncJavaScript("""
                const wait = (ms = 80) => new Promise(resolve => setTimeout(resolve, ms));
                const until = async check => { for (let i = 0; i < 60; i++) { if (check()) return true; await wait(); } return false; };
                const tab = async () => { document.querySelectorAll('.studio-header nav button')[3].click(); return until(() => document.querySelector('[aria-label="Look"]')); };
                const look = name => Array.from(document.querySelectorAll('[aria-label="Look"] button')).find(button => button.textContent.includes(name));
                const pressed = name => look(name)?.getAttribute('aria-pressed') === 'true';
                if (!await until(() => document.querySelector('.studio-header nav button')) || !await tab()) return false;
                """ + source, arguments: [:], in: nil, in: .page) { result in
                answer = (try? result.get() as? Bool) == true
                if case let .failure(error) = result { print(error.localizedDescription) }
            }
            let limit = Date().addingTimeInterval(20)
            while answer == nil && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
            return answer == true
        }
        precondition(script("""
            for (const [name, id] of [['Color Blocks', 'blocks'], ['Dials', 'dials'], ['Classic', 'classic']]) {
                if (!await until(() => look(name) && !look(name).disabled)) return false;
                look(name).click();
                await wait(900);
                const status = await (await fetch('/api/studio?statusOnly=1')).json();
                window.dispatchEvent(new Event('focus'));
                await wait(400);
                if (!pressed(name) || status.notchLook !== id) return false;
            }
            return true;
            """), "A clicked look must stay chosen")
        web.reload()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        precondition(script("return await until(() => pressed('Classic'));"), "The chosen look must survive a reload")
        print("PASS: clicking Color Blocks, Dials and Classic in Settings keeps each chosen, after the Mac answers and after a reload.")
        precondition(dropCheck.validPreview, "Dropped Study key must produce a valid native preview")
        print("PASS: WebKit hands Study to a simulated notch, which snaps it into the middle, validates the native preview, opens settings and edits its links.")
        print("PASS: bundled editor renders in WebKit, status fetch succeeds, removed routes return 404.")
        runFirstLookChecks()
    }

    private final class FirstLookBridge: NSObject, WKScriptMessageHandlerWithReply {
        var holds: [Bool] = []
        /// Whether Studio last said it has changes waiting for Apply.
        var edited = false
        /// Each look and palette the notch was asked to try, and whether each preview had still widgets.
        var trials: [[String]] = []
        var stills: [Bool] = []
        func userContentController(_ controller: WKUserContentController,
            didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
            let body = message.body as? [String: Any]
            if body?["action"] as? String == "unsaved" { edited = body?["edited"] as? Bool == true }
            if body?["action"] as? String == "studioActive" { holds.append(body?["active"] as? Bool == true) }
            if body?["action"] as? String == "trial" { trials.append(["look", "palette"].map { body?[$0] as? String ?? "" }) }
            if body?["action"] as? String == "preview" { stills.append(body?["stills"] as? Bool == true) }
            replyHandler(body?["action"] as? String == "selectHighlight" ? ["x": NSNull()] as Any : true as Any, nil)
        }
    }

    /// A page shows where the keyboard is only in a key window, which a hidden one never becomes.
    private final class KeyedWindow: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    /// One Mac opening Brim: its own saved layout and editor storage. Reloading stands in for quitting.
    private final class FirstLookMac {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Brim-firstlook-selftest-\(UUID().uuidString)")
        let bridge = FirstLookBridge()
        let store: StudioStore
        let web: WKWebView
        let window: NSWindow

        init(storage: [String: String] = [:], savedLayout: Bool = false, workspace: [String: Any]? = nil) {
            AppSettings.enableSimulatorForSessionOnly()
            AppSettings.setSimulatorModeForSessionOnly("notch")
            if savedLayout || workspace != nil {
                try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try! JSONSerialization.data(withJSONObject: workspace ?? ["version": 1, "profiles": ["default": ["items": [[String: Any]]()]]])
                    .write(to: directory.appendingPathComponent("workspace.json"))
            }
            store = StudioStore(directory: directory)
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "brimNotch")
            let seed = String(data: try! JSONSerialization.data(withJSONObject: storage), encoding: .utf8)!
            configuration.userContentController.addUserScript(WKUserScript(source:
                "if (!sessionStorage.getItem('seeded')) { sessionStorage.setItem('seeded', '1'); for (const [key, value] of Object.entries(\(seed))) localStorage.setItem(key, value); }",
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
            let root = Bundle.main.resourceURL!.appendingPathComponent("WebApp")
            configuration.setURLSchemeHandler(AppSchemeHandler(webRoot: root, store: store), forURLScheme: AppSchemeHandler.scheme)
            web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 820), configuration: configuration)
            window = KeyedWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = web
            web.load(URLRequest(url: URL(string: "mtmr-app://app/index.html")!))
            loaded()
        }

        /// A script sent while the page is still loading is thrown away with the old page.
        private func loaded() {
            let limit = Date().addingTimeInterval(20)
            repeat { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) } while web.isLoading && Date() < limit
        }

        deinit {
            window.close()
            try? FileManager.default.removeItem(at: directory)
        }

        func reload() {
            web.reload()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            loaded()
        }

        func run(_ source: String) -> Bool {
            var answer: Bool?
            web.callAsyncJavaScript("""
                const wait = (ms = 80) => new Promise(resolve => setTimeout(resolve, ms));
                const until = async check => { for (let i = 0; i < 100; i++) { if (check()) return true; await wait(); } return false; };
                const dialog = () => document.querySelector('dialog.welcome');
                const next = () => dialog().querySelector('button.primary').click();
                const radios = () => Array.from(document.querySelectorAll('.welcome-looks input'));
                const checked = () => radios().filter(radio => radio.checked).map(radio => radio.value).join();
                const marker = () => localStorage.getItem('studio-first-look');
                const look = async () => (await (await fetch('/api/studio?statusOnly=1')).json()).notchLook;
                if (!await until(() => document.querySelector('.studio-shell'))) return false;
                """ + source, arguments: [:], in: nil, in: .page) { result in
                answer = (try? result.get() as? Bool) == true
                if case let .failure(error) = result { print((error as NSError).userInfo); fflush(stdout) }
            }
            let limit = Date().addingTimeInterval(20)
            while answer == nil && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            return answer == true
        }
    }

    /// First launch's second question. New users choose a notch look; nobody else's changes.
    private static func runFirstLookChecks() {
        let lookKey = "nz.caylum.touchbarstudio.notchLook"
        let simulatorKey = "nz.caylum.touchbarstudio.simulator"
        let defaults = UserDefaults.standard
        let before = [lookKey, simulatorKey].map { ($0, defaults.object(forKey: $0)) }
        let hasLiquidGlass = AppSettings.hasLiquidGlass
        defer {
            AppSettings.hasLiquidGlass = hasLiquidGlass
            for (key, value) in before { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
        }
        // Each case starts as a Mac where nothing has been chosen.
        func fresh(glass: Bool = true, saved: String? = nil) {
            defaults.removeObject(forKey: lookKey)
            defaults.removeObject(forKey: simulatorKey)
            if let saved { defaults.set(saved, forKey: lookKey) }
            AppSettings.hasLiquidGlass = glass
        }
        var savedLook: String? { defaults.string(forKey: lookKey) }

        // What the Mac tells the editor.
        fresh()
        let empty = StudioStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("Brim-none-\(UUID().uuidString)"))
        func answer() -> (Bool, String) {
            let value = AppSchemeHandler.firstLook(store: empty)
            return (value["usedBefore"] as! Bool, value["look"] as! String)
        }
        precondition(answer() == (false, "glass"), "A new Mac on macOS 26 starts on Glass")
        fresh(glass: false)
        precondition(answer() == (false, "dials"), "An older Mac starts on Dials")
        fresh(saved: "classic")
        precondition(answer() == (true, "classic"), "A saved look means Brim was used")
        fresh()
        defaults.set(false, forKey: simulatorKey)
        precondition(answer().0, "A notch switched by hand means Brim was used")

        // Someone new, on macOS 26 and on an older Mac.
        for (glass, start) in [(true, "glass"), (false, "dials")] {
            fresh(glass: glass)
            let mac = FirstLookMac()
            precondition(mac.run("return await until(() => dialog() && marker() === 'ask');"), "Someone new is asked which Mac they have")
            precondition(savedLook == nil && !mac.bridge.holds.contains(true), "Nothing is saved or held open before the look step")
            precondition(mac.run("""
                next();
                if (!await until(() => radios().length === 4)) return false;
                await wait(600);
                const group = document.querySelector('[role="radiogroup"]');
                return checked() === '\(start)' && document.activeElement.value === '\(start)' && await look() === '\(start)' &&
                    group.getAttribute('aria-label') === 'Look' &&
                    radios().map(radio => radio.labels[0].textContent).join() === 'Glass,Dials,Color Blocks,Classic' &&
                    !dialog().querySelector('.scene, .mini-notch, img') &&
                    dialog().textContent.includes('You can change this later in Settings → Notch → Look.');
                """), "The look step starts on \(start)")
            precondition(savedLook == start, "The look a new user starts on is saved, not left to the default")
            precondition(mac.bridge.holds.last == true, "The real notch is held open for the step")
            guard glass else { continue }
            for id in ["dials", "blocks", "classic", "glass", "blocks"] {
                precondition(mac.run("""
                    document.querySelector('.welcome-looks input[value="\(id)"]').click();
                    await wait(500);
                    return checked() === '\(id)' && await look() === '\(id)';
                    """), "Picking \(id) changes the notch")
                precondition(savedLook == id)
            }
            precondition(mac.run("""
                next();
                await wait(900);
                return !dialog() && marker() === 'done' && localStorage.getItem('studio-welcome-seen') === '1' && await look() === 'blocks';
                """), "Continue keeps the pick and ends first launch")
            mac.reload()
            precondition(mac.run("await wait(1200); return !dialog() && marker() === 'done';") && savedLook == "blocks", "First launch is not repeated")

            // Restoring a backup afterwards leaves the look alone.
            precondition(mac.run("""
                document.querySelectorAll('.studio-header nav button')[3].click();
                if (!await until(() => document.querySelector('input[type=file]'))) return false;
                window.confirm = () => true;
                const files = new DataTransfer();
                files.items.add(new File([JSON.stringify({version: 1, profiles: {default: {name: 'Default', items: []}}, settings: {motion: 'off'}})], 'Brim.json'));
                const input = document.querySelector('input[type=file]');
                input.files = files.files;
                input.dispatchEvent(new Event('change', {bubbles: true}));
                if (!await until(() => document.querySelector('.studio-feedback')?.textContent.includes('Backup imported'))) return false;
                await wait(600);
                return !dialog() && await look() === 'blocks';
                """), "A restored backup leaves the look alone")
            precondition(savedLook == "blocks")
        }
        print("PASS: someone new starts on Glass, or Dials on an older Mac, saved and shown on the held notch; each look picks, and a restored backup leaves it alone.")

        // Every way out of the step keeps what is selected.
        for (name, leave) in [("Continue", "next();"),
                              ("Escape", "dialog().dispatchEvent(new Event('cancel', {cancelable: true}));"),
                              ("Return", "document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key: 'Enter', bubbles: true}));")] {
            for pick in [nil, "classic"] as [String?] {
                fresh()
                let mac = FirstLookMac()
                precondition(mac.run("if (!await until(() => dialog())) return false; next(); if (!await until(() => radios().length)) return false; await wait(500); "
                    + (pick.map { "document.querySelector('.welcome-looks input[value=\"\($0)\"]').click(); await wait(500); " } ?? "")
                    + leave + " await wait(700); return !dialog() && marker() === 'done';"), "\(name) ends the step")
                precondition(savedLook == pick ?? "glass", "\(name) keeps \(pick ?? "the look it started on")")
            }
        }
        // Leaving the first question skips the step, and still saves a new user's look.
        fresh()
        do {
            let mac = FirstLookMac()
            precondition(mac.run("if (!await until(() => dialog())) return false; dialog().dispatchEvent(new Event('cancel', {cancelable: true})); await wait(900); return !dialog() && marker() === 'done' && await look() === 'glass';"))
            precondition(savedLook == "glass")
        }
        print("PASS: Continue, Return and Escape all keep the selected look.")

        // The arrow keys themselves, handed to this hidden window's web view.
        fresh()
        do {
            let mac = FirstLookMac()
            precondition(mac.run("if (!await until(() => dialog())) return false; next(); return await until(() => checked() === 'glass' && document.activeElement.value === 'glass');"))
            mac.window.makeFirstResponder(mac.web)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: mac.window)
            func press(_ code: UInt16, _ characters: Int) {
                let text = String(UnicodeScalar(characters)!)
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.numericPad, .function], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: mac.window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
                    if type == .keyDown { mac.web.keyDown(with: event) } else { mac.web.keyUp(with: event) }
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            }
            press(124, NSRightArrowFunctionKey)
            precondition(mac.run("return checked() === 'dials' && document.activeElement.value === 'dials';") && savedLook == "dials", "Right arrow picks the next look")
            precondition(mac.run("return getComputedStyle(document.activeElement).outlineStyle === 'solid';"), "The arrows' focus is visible")
            press(125, NSDownArrowFunctionKey)
            precondition(mac.run("return checked() === 'blocks';") && savedLook == "blocks", "Down arrow picks the next look")
            press(123, NSLeftArrowFunctionKey)
            precondition(mac.run("return checked() === 'dials';") && savedLook == "dials", "Left arrow picks the one before")
            press(36, 13)
            precondition(mac.run("return await until(() => !dialog());") && savedLook == "dials", "Return goes on")
        }
        print("PASS: arrow keys move between the looks as one radio group, and Return goes on.")

        // Quitting halfway: still new, with the pick kept.
        fresh()
        do {
            let mac = FirstLookMac()
            precondition(mac.run("return await until(() => dialog());"))
            mac.reload()
            precondition(mac.run("if (!await until(() => dialog())) return false; next(); if (!await until(() => radios().length)) return false; await wait(500); document.querySelector('.welcome-looks input[value=\"classic\"]').click(); await wait(600); return marker() === 'ask';"), "Still new after quitting at the first question")
            mac.reload()
            precondition(mac.run("if (!await until(() => dialog())) return false; next(); if (!await until(() => radios().length)) return false; await wait(500); return checked() === 'classic' && marker() === 'ask';"), "Still new after quitting at the look step")
            precondition(savedLook == "classic")
        }
        print("PASS: quitting at either question keeps someone new, with their pick.")

        // Updating: with editor storage, or only the Mac's own record; with and without a saved look.
        for (name, storage, savedLayout, saved) in [
            ("finished welcome", ["studio-welcome-seen": "1", "studio-settings": "{}"], false, nil),
            ("finished welcome, saved look", ["studio-welcome-seen": "1", "studio-settings": "{}"], false, "blocks"),
            ("never finished welcome", ["studio-settings": "{}"], false, nil),
            ("only a saved layout", [:], true, nil),
            ("only a saved look", [:], false, "classic"),
        ] as [(String, [String: String], Bool, String?)] {
            fresh(saved: saved)
            let mac = FirstLookMac(storage: storage, savedLayout: savedLayout)
            precondition(mac.run("""
                await wait(1500);
                if (dialog()) { next(); await wait(600); }
                return !dialog() && radios().length === 0 && marker() === 'no' && await look() === '\(saved ?? "dials")';
                """), "\(name): no look step")
            precondition(savedLook == saved, "\(name): the look is not touched")
        }
        print("PASS: anyone updating keeps their look, saved or not, and never sees the step.")

        // Touch Bar only: no step, and Glass is still what the notch starts on if it is turned on later.
        fresh()
        do {
            let mac = FirstLookMac()
            precondition(mac.run("""
                if (!await until(() => dialog())) return false;
                document.querySelectorAll('.welcome .device-card')[1].click();
                await wait();
                next();
                await wait(900);
                return !dialog() && marker() === 'done' && await look() === 'glass';
                """), "A Touch Bar Mac skips the look step")
            precondition(savedLook == "glass")
        }
        print("PASS: a Touch Bar Mac skips the look step.")
        runStartingLayoutWindowChecks(fresh: { fresh() })
        fresh()
        runWebsiteNotchChecks()
        runWebsiteNotchWindowChecks(fresh: { fresh() })
    }

    /// The website's notch in the real page: asked about, turned down, used and undone.
    private static func runWebsiteNotchWindowChecks(fresh: () -> Void) {
        func link(_ items: [[String: Any]]) -> URL {
            let data = try! JSONSerialization.data(withJSONObject: ["version": 1,
                "profiles": ["default": ["id": "default", "name": "Default", "enabled": true, "items": items]],
                "settings": ["palette": "iris", "notchLook": "blocks"]])
            let layout = data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return URL(string: "brim://notch?v=1&layout=\(layout)")!
        }
        let sent = link([["type": "battery"], ["type": "upnext"]])
        let hostile = link([["type": "battery"], ["type": "upnext"], ["type": "quickShortcut", "shortcut": "Erase"]])
        let asked = """
            const question = () => dialog()?.querySelector('.welcome-question');
            const button = words => Array.from(document.querySelectorAll('button')).find(b => b.textContent === words);
            const tell = async () => { window.__brimWebsiteNotch(); return until(question); };
            const tab = name => Array.from(document.querySelectorAll('.studio-header nav button')).find(b => b.textContent === name);
            const palette = () => document.querySelector('.studio-shell').dataset.palette;

            """
        func saved(_ mac: FirstLookMac, _ file: String = "workspace.json") -> [String: Any]? {
            (try? Data(contentsOf: mac.directory.appendingPathComponent(file))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
        func types(_ workspace: [String: Any]?, _ id: String = "default") -> [String] {
            (((workspace?["profiles"] as? [String: [String: Any]])?[id]?["items"]) as? [[String: Any]])?.compactMap { $0["type"] as? String } ?? []
        }
        func setting(_ workspace: [String: Any]?, _ key: String) -> String? { (workspace?["settings"] as? [String: Any])?[key] as? String }
        var savedLook: String? { UserDefaults.standard.string(forKey: "nz.caylum.touchbarstudio.notchLook") }

        // First launch, with the link there before the page is.
        fresh()
        do {
            _ = WebsiteNotch.receive(sent)
            let mac = FirstLookMac()
            precondition(mac.run(asked + """
                if (!await until(question)) return false;
                await wait(700);
                return document.querySelectorAll('dialog').length === 1 && document.activeElement.id === 'welcome-heading' &&
                    question().textContent.includes('Your notch is showing it now.') && !question().textContent.includes('replaces') &&
                    !localStorage.getItem('studio-welcome-seen') && marker() === 'ask';
                """), "A link at first launch is a step of the welcome")
            precondition(WebsiteNotch.pending == nil && savedLook == nil && saved(mac) == nil && mac.bridge.holds.last == true, "Nothing is saved while asking")
            precondition(mac.bridge.trials.last == ["blocks", "iris"] && mac.bridge.stills.last == true, "The notch tries its look and palette, with still widgets")
            precondition(mac.run(asked + """
                button('Not Now').click();
                await wait(700);
                return !question() && dialog().querySelectorAll('.device-card').length === 2 && !localStorage.getItem('studio-welcome-seen');
                """), "Not Now goes back to the welcome")
            precondition(mac.bridge.trials.last == ["", ""] && mac.bridge.stills.last == false && savedLook == nil && saved(mac) == nil)
            mac.window.setContentSize(NSSize(width: 900, height: 600))
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            precondition(mac.run("""
                const link = dialog().querySelector('a.welcome-website');
                link.focus();
                return link.textContent === 'Use my website notch' && link.href === 'https://caylum-hudson.github.io/brim/#bring' &&
                    link.tabIndex === 0 && document.activeElement === link && link.getBoundingClientRect().bottom <= window.innerHeight;
                """), "The website button is under Continue, on screen and reachable")
            _ = WebsiteNotch.receive(URL(string: "brim://notch?v=1&layout=broken!")!)
            precondition(mac.run(asked + """
                window.__brimWebsiteNotch();
                return await until(() => dialog().querySelector('[role=alert]')?.textContent.startsWith('This notch link doesn’t work.')) && !question();
                """), "A broken link says so inside the welcome")
            _ = WebsiteNotch.receive(sent)
            precondition(mac.run(asked + """
                if (!await tell()) return false;
                await wait(300);
                button('Use It').click();
                if (!await until(() => !dialog())) return false;
                await wait(900);
                return marker() === 'done' && localStorage.getItem('studio-welcome-seen') === '1' && !button('Undo') &&
                    document.querySelector('.studio-shell').dataset.tab === 'Studio' && palette() === 'iris' && await look() === 'blocks';
                """), "Use It ends first launch")
            precondition(savedLook == "blocks" && types(saved(mac)) == ["battery", "upnext"])
            precondition(setting(saved(mac), "palette") == "iris" && setting(saved(mac), "notchLook") == nil)
            precondition(mac.bridge.trials.last == ["", ""] && mac.bridge.stills.last == false)
        }
        print("PASS: a website notch at first launch is asked about inside the welcome; Not Now saves nothing and Use It saves it and ends the welcome.")

        // Already set up, with a change waiting for Apply.
        fresh()
        UserDefaults.standard.set("classic", forKey: "nz.caylum.touchbarstudio.notchLook")
        do {
            let old: [String: Any] = ["version": 1, "profiles": [
                "default": ["id": "default", "name": "Default", "items": [["type": "sleep"]]],
                "finder": ["id": "finder", "name": "Finder", "bundleId": "com.apple.finder", "enabled": true, "items": [["type": "battery"]]]],
                "settings": ["palette": "tide", "notchLook": "glass"]]
            let mac = FirstLookMac(storage: ["studio-welcome-seen": "1", "studio-settings": "{}"], workspace: old)
            precondition(setting(mac.store.workspace, "notchLook") == nil, "A look an older import left with the layout is ignored")
            precondition(mac.run(asked + """
                if (!await until(() => tab('Settings'))) return false;
                await wait(900);
                tab('Settings').click();
                if (!await until(() => document.querySelectorAll('.theme-presets button').length === 3)) return false;
                document.querySelectorAll('.theme-presets button')[2].click();
                await wait(400);
                return palette() === 'daybreak' && !!button('Apply');
                """))
            _ = WebsiteNotch.receive(hostile)
            precondition(mac.run(asked + """
                if (!await tell()) return false;
                await wait(700);
                return await window.__brimSave() === false && question().textContent.includes('This replaces your current layout. Changes waiting for Apply are replaced too.') &&
                    question().textContent.includes('1 button was left out because a website can’t add it.');
                """), "The question says what is replaced and left out")
            precondition(mac.run(asked + """
                button('Not Now').click();
                await wait(700);
                return !dialog() && palette() === 'daybreak' && document.querySelector('.studio-shell').dataset.tab === 'Settings' &&
                    !!button('Apply') && await look() === 'classic';
                """), "Not Now leaves the edit, tab and look as they were")
            precondition(types(saved(mac)) == ["sleep"] && saved(mac, "workspace.previous.json") == nil && savedLook == "classic")
            _ = WebsiteNotch.receive(sent)
            precondition(mac.run(asked + """
                if (!await tell()) return false;
                await wait(300);
                return !question().textContent.includes('left out');
                """))
            precondition(mac.run(asked + """
                button('Use It').click();
                if (!await until(() => !dialog())) return false;
                await wait(7000);
                return document.querySelector('.studio-shell').dataset.tab === 'Studio' && palette() === 'iris' && !!button('Saved') &&
                    await look() === 'blocks' && !!button('Undo') &&
                    document.querySelector('.studio-feedback')?.textContent.startsWith('Your website notch is in use.');
                """), "Use It saves, goes to Studio and offers an Undo that stays")
            precondition(types(saved(mac)) == ["battery", "upnext"] && types(saved(mac), "finder") == ["battery"] && savedLook == "blocks")
            precondition(types(saved(mac, "workspace.previous.json")) == ["sleep"], "The backup holds the old layout")
            precondition(mac.run(asked + """
                button('Undo').click();
                await wait(1200);
                return !button('Undo') && palette() === 'daybreak' && !!button('Apply') && await look() === 'classic';
                """), "Undo puts back the layout, palette, look and the edit not yet applied")
            precondition(types(saved(mac)) == ["sleep"] && setting(saved(mac), "palette") == "tide" && savedLook == "classic")

            // A backup's look is held until Apply.
            precondition(mac.run(asked + """
                tab('Settings').click();
                if (!await until(() => document.querySelector('input[type=file]'))) return false;
                window.confirm = () => true;
                const files = new DataTransfer();
                files.items.add(new File([JSON.stringify({version: 1, profiles: {default: {name: 'Default', items: []}}, settings: {notchLook: 'dials'}})], 'Brim.json'));
                const input = document.querySelector('input[type=file]');
                input.files = files.files;
                input.dispatchEvent(new Event('change', {bubbles: true}));
                await wait(900);
                return !!button('Apply') && await look() === 'classic';
                """))
            precondition(mac.bridge.trials.last == ["dials", ""] && savedLook == "classic", "An imported look is only tried")
            precondition(mac.run(asked + """
                button('Apply').click();
                await wait(1500);
                return await look() === 'dials';
                """))
            precondition(savedLook == "dials" && mac.bridge.trials.last == ["", ""] && setting(saved(mac), "notchLook") == nil)
        }
        print("PASS: with a layout saved, Not Now changes nothing, Use It keeps the other layouts with an Undo, and a backup's look waits for Apply.")
    }

    /// The window shows someone new the layout the notch starts on, and follows their answer.
    private static func runStartingLayoutWindowChecks(fresh: () -> Void) {
        let defaults = UserDefaults.standard
        let hasTouchBar = StartingLayout.hasTouchBar
        defer {
            StartingLayout.hasTouchBar = hasTouchBar
            defaults.removeObject(forKey: StartingLayout.key)
        }
        StartingLayout.hasTouchBar = false
        func begin(_ state: StartingLayout) {
            fresh()
            defaults.set(state.rawValue, forKey: StartingLayout.key)
        }
        func types(_ items: [[String: Any]]) -> String { items.map { $0["type"] as! String }.joined(separator: ",") }
        let everyday = types(StartingLayout.everyday!), builtIn = types(StartingLayout.builtIn)
        precondition(everyday == "music,upnext,pomodoro,weather,darkMode,notchMirror,notchFileShelf,notchKeepAwake,notchClipboard", everyday)
        func shows(_ mac: FirstLookMac, _ expected: String) -> Bool {
            mac.run("""
                return await until(() => (JSON.parse(localStorage.getItem('touchbar-studio-profiles'))?.default?.items ?? [])
                    .map(item => item.type).join() === '\(expected)');
                """)
        }
        func answer(_ mac: FirstLookMac, touchBar: Bool) {
            precondition(mac.run("""
                if (!await until(() => dialog())) return false;
                document.querySelectorAll('.welcome .device-card')[\(touchBar ? 1 : 0)].click();
                await wait();
                next();
                await wait(900);
                if (radios().length) { next(); await wait(900); }
                return !dialog();
                """))
        }

        for touchBar in [false, true] {
            begin(.new)
            let mac = FirstLookMac()
            precondition(shows(mac, everyday), "Before any answer Studio shows what the notch does")
            answer(mac, touchBar: touchBar)
            let expected = touchBar ? builtIn : everyday
            precondition(StartingLayout.saved == (touchBar ? .touchBar : .notch))
            precondition(shows(mac, expected), "Studio follows the answer: \(touchBar ? "Touch Bar" : "notch")")
            precondition(types(StartingLayout.items) == expected)
            precondition(mac.run("await wait(600); return true;") && !mac.bridge.edited, "Nothing is waiting for Apply as an edit")
            precondition(!FileManager.default.fileExists(atPath: mac.store.file.path), "The starting layout is not saved for them")
            mac.reload()
            precondition(mac.run("await wait(1200); return !dialog();") && shows(mac, expected) && !mac.bridge.edited, "And the same after reopening")
        }

        // A new Touch Bar Mac, before and after saying so.
        begin(.new)
        StartingLayout.hasTouchBar = true
        let touchBarMac = FirstLookMac()
        precondition(shows(touchBarMac, builtIn) && types(StartingLayout.items) == builtIn)
        StartingLayout.hasTouchBar = false

        // Quitting at the first question, then answering.
        begin(.new)
        let halfway = FirstLookMac()
        precondition(halfway.run("return await until(() => dialog());"))
        halfway.reload()
        precondition(shows(halfway, everyday) && StartingLayout.saved == .new)
        answer(halfway, touchBar: false)
        precondition(StartingLayout.saved == .notch && shows(halfway, everyday))

        // Updating without a saved layout: nothing is replaced, whatever the welcome is told.
        begin(.updating)
        let old = FirstLookMac(storage: ["studio-settings": "{}"])
        precondition(shows(old, builtIn), "The editor's own built-in layout, as before")
        answer(old, touchBar: false)
        precondition(StartingLayout.saved == .updating && shows(old, builtIn) && types(StartingLayout.items) == builtIn)
        print("PASS: Studio shows someone new the layout on the notch, follows their Mac, and leaves updaters as they were.")
    }

    /// A brim://notch link: what is taken in, and what trying it on the notch must not do.
    private static func runWebsiteNotchChecks() {
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        func receive(_ link: String) -> Bool { WebsiteNotch.receive(URL(string: link)!) }
        _ = WebsiteNotch.take()
        for other in ["https://notch?v=1", "brim://other?v=1", "brim:notch", "file:///notch", "brimstone://notch"] {
            precondition(!receive(other) && WebsiteNotch.pending == nil, other)
        }
        precondition(receive("brim://notch?v=1&layout=one") && receive("brim://notch?v=1&layout=two"))
        precondition(WebsiteNotch.take()["link"] as? String == "brim://notch?v=1&layout=two", "The newest link wins")
        precondition(WebsiteNotch.take().isEmpty, "A link is handed over once")
        precondition(receive("brim://notch?v=1&layout=" + String(repeating: "A", count: WebsiteNotch.limit)))
        let long = WebsiteNotch.take()
        precondition(long["tooLong"] as? Bool == true && long["link"] == nil, "A long link is only remembered as too long")

        // The temporary look: drawn everywhere, saved nowhere.
        let defaults = UserDefaults.standard
        let domain = { NSDictionary(dictionary: defaults.persistentDomain(forName: Bundle.main.bundleIdentifier!) ?? [:]) }
        let palette = NotchPalette.current
        let studio = DesignerWindowController.shared
        var before = domain()
        studio.tryNotch(look: .blocks, palette: NotchPalette.all[1])
        precondition(NotchLook.trial == nil && NotchPalette.current.id == palette.id, "Nothing is tried while Studio doesn't hold the notch")
        studio.showTrial(true)
        precondition(NotchLook.current == .blocks && NotchLook.saved != .blocks && NotchPalette.current.id == NotchPalette.all[1].id)
        studio.showTrial(false)
        precondition(NotchLook.current == NotchLook.saved && NotchPalette.current.id == NotchPalette.saved.id)
        studio.tryNotch(look: nil, palette: nil)
        studio.showTrial(true)
        precondition(NotchLook.trial == nil && domain() == before, "Trying a look writes no preference")

        // A website's notch is only looked at.
        let controller = TouchBarController.shared
        let types = ["upnext", "weather", "currency", "music", "pomodoro", "notchMirror", "notchClipboard", "notchKeepAwake",
                     "notchMeetingMode", "notchAppVolume", "notchFileShelf", "notchRunawayAlert", "micMute", "audioOutput",
                     "quickShortcut", "dock", "brightness", "windowSnap", "yandexWeather", "notchMiniMedia"]
        let layout: [[String: Any]] = (types + ["battery", "timeButton"]).map { ["type": $0] }
        let workspace = NSDictionary(dictionary: StudioStore.shared.workspace)
        let file = try? Data(contentsOf: StudioStore.shared.file)
        before = domain()
        precondition(controller.previewEditorLayout(layout, persistent: true, stills: true))
        for (identifier, item) in controller.items {
            guard let definition = controller.itemDefinitions[identifier] else { continue }
            switch definition.type {
            case .battery: precondition(item is BatteryBarItem)
            case .timeButton: precondition(item is TimeTouchBarItem)
            default:
                precondition(Swift.type(of: item) == CustomButtonTouchBarItem.self, "A live widget was made: \(item)")
                let still = item as! CustomButtonTouchBarItem
                precondition(!still.notchReadout.name.isEmpty && (!still.notchReadout.symbol.isEmpty || still.image != nil), "A still tile needs a name and picture: \(definition.type) \(still.notchReadout)")
            }
        }
        precondition(controller.items.count >= layout.count)
        precondition(NSDictionary(dictionary: StudioStore.shared.workspace) == workspace && (try? Data(contentsOf: StudioStore.shared.file)) == file)
        precondition(domain() == before, "Trying widgets writes nothing")
        controller.endEditorPreview()
        print("PASS: brim://notch links are filtered and capped, the newest is handed over once, and trying one saves and starts nothing.")
    }

    static func runWidgetLifecycleChecks() {
        runPomodoroCoordinatorChecks()
        let baselineSubscribers = Dictionary(uniqueKeysWithValues: [SystemMetrics.Monitor.cpu,.ram,.gpu,.cpuTemperature].map { ($0,SystemMetrics.monitorSubscriberCount(for:$0)) })
        let baselineSampling = SystemMetrics.isSampling
        precondition(SystemMetrics.cpuPercent(previous:[2,5,8,1],current:[4,7,12,1]) == 50)
        precondition(SystemMetrics.cpuPercent(previous:[UInt32.max,0,0,0],current:[0,0,0,0]) == 100)
        precondition(SystemMetrics.cpuPercent(previous:[1,2,3,4],current:[1,2,3,4]) == nil)
        precondition(SystemMetrics.cpuPercent(previous:[1,2,3],current:[2,3,4]) == nil)
        for iteration in 0..<20 {
            precondition(objectReleasesAfterScope { TimeTouchBarItem(identifier:.init("lifecycle.time.\(iteration)"),formatTemplate:"HH:mm") })
            precondition(objectReleasesAfterScope { DarkModeBarItem(identifier:.init("lifecycle.darkmode.\(iteration)")) })
            precondition(objectReleasesAfterScope { NightShiftBarItem(identifier:.init("lifecycle.nightshift.\(iteration)")) })
            precondition(objectReleasesAfterScope { DnDBarItem(identifier:.init("lifecycle.dnd.\(iteration)")) })
            precondition(objectReleasesAfterScope { VolumeViewController(identifier:.init("lifecycle.volume.\(iteration)")) })
            precondition(objectReleasesAfterScope {
                let item=PomodoroBarItem(identifier:.init("lifecycle.pomodoro.\(iteration)"),workTime:1500,restTime:300)
                item.startTimerForLifecycleCheck()
                return item
            })
            precondition(batteryContextReleasesAfterStop())
            precondition(objectReleasesAfterScope { NetworkBarItem(identifier:.init("lifecycle.network.\(iteration)"),units:"B/s") })
            precondition(objectReleasesAfterScope { SystemMonitorBarItem(identifier:.init("lifecycle.systemMonitor.\(iteration)"),metrics:[]) })
        }
        do {
            let gpuOnly = SystemMonitorBarItem(identifier:.init("lifecycle.systemMonitor.gpuOnly"),metrics:["gpu"])
            precondition(SystemMetrics.monitorSubscriberCount == baselineSubscribers.values.reduce(0,+)+1 && SystemMetrics.monitorSubscriberCount(for:.gpu) == (baselineSubscribers[.gpu] ?? 0)+1)
            precondition(SystemMetrics.monitorSubscriberCount(for:.cpu) == baselineSubscribers[.cpu] && SystemMetrics.monitorSubscriberCount(for:.ram) == baselineSubscribers[.ram] && SystemMetrics.monitorSubscriberCount(for:.cpuTemperature) == baselineSubscribers[.cpuTemperature],
                         "A GPU-only selection must not subscribe other readers")
            _ = gpuOnly
        }
        precondition(SystemMetrics.monitorSubscriberCount == baselineSubscribers.values.reduce(0,+) && SystemMetrics.isSampling == baselineSampling,
                     "Stopping the selected reading restores the sampler to its prior subscribers")
        let iconOnly = SystemMonitorBarItem(identifier:.init("lifecycle.systemMonitor.iconOnly"),metrics:[])
        precondition(iconOnly.image != nil && iconOnly.title.isEmpty)
        precondition(SystemMetrics.monitorSubscriberCount == baselineSubscribers.values.reduce(0,+) && SystemMetrics.isSampling == baselineSampling,
                     "An empty selection remains an icon without changing shared sampling")
        print("PASS: 20 read-only widget lifecycle cycles release timers, audio listeners, battery callback contexts, and owned network monitors.")
    }

    /// A click either works or says why not. Stand-ins take the place of every prompt, alert, launch and switch.
    static func runClickFeedbackChecks() {
        _ = NSApplication.shared
        var alerts: [ProblemAlert] = [], opened: [String] = []
        let presenter = ProblemAlert.presenter, openURL = StudioPermissions.openURL
        ProblemAlert.presenter = { alerts.append($0) }
        StudioPermissions.openURL = { opened.append($0.absoluteString) }
        defer { ProblemAlert.presenter = presenter; StudioPermissions.openURL = openURL }

        checkScreenshotFolderOpening()
        checkBlockedKeyPresses()
        checkUpNextWithoutEvents()
        checkRemindersAccess()
        checkMusicPausing()
        checkSafeModeDesktop()
        precondition(alerts.isEmpty && opened.isEmpty, "Meeting Mode and Up Next never put up an alert or open anything")

        func tap(_ item: CustomButtonTouchBarItem) { item.actions.first { $0.trigger == .singleTap }?.closure?() }
        func titles(_ alert: ProblemAlert) -> [String] { alert.buttons.map(\.title) }

        // App button.
        let openApplication = AppLauncherTouchBarItem.openApplication
        defer { AppLauncherTouchBarItem.openApplication = openApplication }
        var launches = 0
        AppLauncherTouchBarItem.openApplication = { _, completion in
            launches += 1
            DispatchQueue.global().async { completion(CocoaError(.fileNoSuchFile)) }
        }
        tap(AppLauncherTouchBarItem(identifier: .init("check.app.none"), bundleIdentifier: "", showLabel: false))
        tap(AppLauncherTouchBarItem(identifier: .init("check.app.missing"), bundleIdentifier: "nz.caylum.brim.not-installed", showLabel: false))
        precondition(alerts.map(\.title) == ["No App Chosen", "App Not Found"] && launches == 0, "An App button with no app must say so")
        precondition(alerts.allSatisfy { $0.message.contains("Brim’s settings") && titles($0) == ["Open Brim Studio", "OK"] })
        alerts = []
        tap(AppLauncherTouchBarItem(identifier: .init("check.app.broken"), bundleIdentifier: "com.apple.finder", showLabel: false))
        spin { !alerts.isEmpty }
        precondition(launches == 1 && alerts.map(\.title) == ["Couldn’t Open App"], "A failed launch must be reported")

        // Dock widget and App Block.
        let pins = AppSettings.dockPersistentAppIds, openFile = AppScrubberTouchBarItem.openFile
        defer { AppSettings.dockPersistentAppIds = pins; AppScrubberTouchBarItem.openFile = openFile }
        let gone = "nz.caylum.brim.not-installed"
        AppSettings.dockPersistentAppIds = [gone]
        let dock = AppScrubberTouchBarItem(identifier: .init("check.dock"))
        let block = AppScrubberTouchBarItem(identifier: .init("check.dock.block"), explicitApps: [gone])
        func click(_ widget: AppScrubberTouchBarItem, _ app: String) {
            alerts = []
            tap(widget.createAppButton(for: DockItem(bundleIdentifier: app, icon: NSImage())))
        }
        click(dock, gone)
        precondition(alerts.map(\.title) == ["App Not Found"] && launches == 1, "A removed app in the Dock widget must say so")
        precondition(alerts[0].message.contains("Press and hold") && titles(alerts[0]) == ["OK"], "A pinned icon can be removed there")
        click(dock, gone + ".unpinned")
        precondition(alerts[0].title == "App Not Found" && !alerts[0].message.contains("Press and hold"), "Pressing an unpinned icon would pin it")
        click(block, gone)
        precondition(alerts[0].title == "App Not Found" && alerts[0].message.contains("App Block") && titles(alerts[0]) == ["Open Brim Studio", "OK"])
        precondition(!alerts[0].message.contains("Choose an app"), "This icon can't be given another app")
        click(dock, "com.apple.finder")
        spin { !alerts.isEmpty }
        precondition(launches == 2 && alerts[0].title == "Couldn’t Open App" && titles(alerts[0]) == ["OK"], "A failed Dock launch must be reported")
        AppLauncherTouchBarItem.openApplication = { _, completion in launches += 1; completion(nil) }
        click(dock, "com.apple.finder")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        precondition(launches == 3 && alerts.isEmpty, "A launch that works says nothing")

        let files = temporaryDirectory("dockfile")
        defer { try? FileManager.default.removeItem(at: files) }
        let note = files.appendingPathComponent("note.txt")
        try! "check".write(to: note, atomically: true, encoding: .utf8)
        var openedFiles: [URL] = [], opens = false
        AppScrubberTouchBarItem.openFile = { openedFiles.append($0); return opens }
        click(dock, files.appendingPathComponent("moved.txt").absoluteString)
        precondition(alerts.map(\.title) == ["File Not Found"] && openedFiles.isEmpty, "A missing file must be reported")
        precondition(alerts[0].message.contains("moved.txt"))
        click(dock, note.absoluteString)
        precondition(alerts.map(\.title) == ["Couldn’t Open File"] && openedFiles.count == 1, "A file that won't open must be reported")
        opens = true
        click(dock, note.absoluteString)
        precondition(alerts.isEmpty && openedFiles.count == 2)
        alerts = []

        // Dark Mode.
        let switchAppearance = DarkModeBarItem.switchAppearance
        defer { DarkModeBarItem.switchAppearance = switchAppearance }
        let darkMode = DarkModeBarItem(identifier: .init("check.darkmode.click"))
        for (error, buttons) in [(-1743, ["Open Settings", "Cancel"]), (-600, ["OK"])] {
            alerts = []
            DarkModeBarItem.switchAppearance = { _ in error }
            tap(darkMode)
            spin { !alerts.isEmpty }
            precondition(titles(alerts[0]) == buttons, "A blocked and a failed switch need different buttons")
            alerts[0].buttons[0].action?()
        }
        precondition(opened == ["x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"])
        alerts = []; opened = []
        var switched = false
        DarkModeBarItem.switchAppearance = { _ in DispatchQueue.main.async { switched = true }; return nil }
        tap(darkMode)
        spin { switched }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        precondition(alerts.isEmpty, "A switch that works says nothing")

        // Shortcut.
        let tool = QuickShortcutBarItem.shortcutsTool
        let approval = QuickShortcutBarItem.approvalKey(for: "Brim check")
        UserDefaults.standard.set(true, forKey: approval)
        defer { QuickShortcutBarItem.shortcutsTool = tool; UserDefaults.standard.removeObject(forKey: approval) }
        tap(QuickShortcutBarItem(identifier: .init("check.shortcut.empty"), shortcut: ""))
        precondition(alerts.count == 1 && alerts[0].message.contains("Choose a shortcut") && titles(alerts[0]) == ["OK"])
        for path in ["/usr/bin/false", "/nonexistent/shortcuts"] {
            alerts = []; opened = []
            QuickShortcutBarItem.shortcutsTool = URL(fileURLWithPath: path)
            tap(QuickShortcutBarItem(identifier: .init("check.shortcut.fails"), shortcut: "Brim check"))
            spin { !alerts.isEmpty }
            precondition(titles(alerts[0]) == ["Open Shortcuts", "OK"], "A failed run offers Shortcuts")
            alerts[0].buttons[0].action?()
            precondition(opened == ["shortcuts://"])
        }

        // Meeting Mode.
        opened = []
        let meeting = NotchMeetingModeBarItem.auditPopover() as! MeetingModePopoverViewController
        _ = meeting.view
        let settings = meeting.view.subviews.compactMap { $0 as? NotchShowMoreButton }.first { $0.title == "Open Settings" }!
        precondition(settings.isHidden, "The button shows only with the hint")
        meeting.view.layoutSubtreeIfNeeded()
        let before = meeting.preferredContentSize.height
        meeting.showCalendarDeniedHint()
        meeting.view.setFrameSize(meeting.preferredContentSize)
        meeting.view.layoutSubtreeIfNeeded()
        precondition(!settings.isHidden && settings.canBecomeKeyView && settings.accessibilityLabel()?.isEmpty == false)
        precondition(meeting.preferredContentSize.height >= before + NotchPopoverStyle.compactButtonHeight
                     && settings.frame.height == NotchPopoverStyle.compactButtonHeight, "The pop-up must grow for the button")
        settings.performClick(nil)
        precondition(opened == ["x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"])
        meeting.update(hardware: .init(isMicRunning: false, isMicMuted: false, isCameraRunning: false), safeMode: false,
                       calendarAuthorized: true, meetings: [], autoPauseMedia: false, micHotkeyEnabled: false)
        precondition(settings.isHidden, "Access granted hides the button with the hint")

        // The music hint and the Safe Mode problem, alone and together.
        let music = NotchPopoverChecks.descendants(meeting.view).compactMap { $0 as? NotchShowMoreButton }
            .first { $0.accessibilityLabel() == "Open Automation privacy settings" }!
        func meetingHeight(autoPause: Bool = true, blocked: [String] = [], problem: String? = nil) -> CGFloat {
            meeting.update(hardware: .init(isMicRunning: false, isMicMuted: false, isCameraRunning: false), safeMode: false,
                           calendarAuthorized: true, meetings: [], autoPauseMedia: autoPause, micHotkeyEnabled: false,
                           safeModeProblem: problem, blockedApps: blocked)
            meeting.view.setFrameSize(meeting.preferredContentSize)
            meeting.view.layoutSubtreeIfNeeded()
            return meeting.preferredContentSize.height
        }
        func words() -> [String] {
            NotchPopoverChecks.descendants(meeting.view).compactMap { ($0 as? NSTextField)?.isHiddenOrHasHiddenAncestor == false ? ($0 as? NSTextField)?.stringValue : nil }
        }
        let plain = meetingHeight()
        precondition(music.isHiddenOrHasHiddenAncestor)
        let hinted = meetingHeight(blocked: ["Spotify", "Music"])
        precondition(!music.isHidden && music.canBecomeKeyView && hinted > plain + NotchPopoverStyle.compactButtonHeight)
        precondition(words().contains { $0.hasPrefix("Brim isn’t allowed to pause Spotify or Music.") })
        opened = []
        music.performClick(nil)
        precondition(opened == ["x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"])
        opened = []
        precondition(meetingHeight(autoPause: false, blocked: ["Spotify"]) == plain && music.isHidden, "No hint with auto-pause off")
        precondition(meetingHeight(problem: ScreenShareSafeModeController.hideProblem) == plain
                     && words().contains(ScreenShareSafeModeController.hideProblem), "One line fits the card")
        let failed = meetingHeight(problem: ScreenShareSafeModeController.restoreProblem)
        precondition(failed > plain && words().contains(ScreenShareSafeModeController.restoreProblem), "The pop-up must grow for two lines")
        precondition(meetingHeight(blocked: ["Spotify", "Music"], problem: ScreenShareSafeModeController.restoreProblem) == hinted + failed - plain)
        precondition(meetingHeight() == plain && !words().contains(ScreenShareSafeModeController.restoreProblem))

        // Dock filter: the same patterns as src/utils/appFilter.test.js, and an Apply message that names it.
        for pattern in ["Safari|Music", "(?i)safari", "(Photo)?shop", "[]a]", "a]", "a*?"] {
            precondition(StudioStore.safeRegex(pattern) != nil, pattern)
        }
        for pattern in ["(", "a)", "[a", "*Safari", "a**", "a{", "a}", "[z-a]", "(?<=a+)b", "(a+)+", "(?:Safari)?"] {
            precondition(StudioStore.safeRegex(pattern) == nil, pattern)
        }
        let directory = temporaryDirectory("dockfilter")
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            try StudioStore(directory: directory).save(["version": 1, "profiles": ["default": ["items": [
                ["type": "group", "title": "G", "items": [["type": "dock", "filter": "("]]]]]]])
            preconditionFailure("A Dock filter the Mac can't use must not be saved")
        } catch {
            precondition(error.localizedDescription.contains("Dock widget’s app filter"), error.localizedDescription)
        }
        print("PASS: blocked keys ask once; the App, Dock, Dark Mode, Shortcut, Up Next, Meeting and Dock filter problems all say what to do.")
    }

    private static func spin(_ done: () -> Bool) {
        let limit = Date().addingTimeInterval(5)
        while !done() && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        precondition(done(), "Timed out")
    }

    private static func checkScreenshotFolderOpening() {
        let folder = temporaryDirectory("screenshots")
        defer { try? FileManager.default.removeItem(at: folder) }
        try! Data("old".utf8).write(to: folder.appendingPathComponent("old.png"))
        // Stands in for macOS holding the open until its Desktop question is answered.
        let answer = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var opens = 0, descriptors: [Int32] = []
        var denied = false
        func makeShelf() -> NotchFileShelfView {
            let shelf = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 136, height: 30))
            shelf.screenshotFolder = { folder }
            shelf.openScreenshotFolder = { path in
                lock.lock(); opens += 1; lock.unlock()
                answer.wait()
                if denied { return -1 }
                let real = open(path, O_EVTONLY)
                let descriptor = fcntl(real, F_DUPFD, 200) // Out of reach, so "closed" can be read back.
                close(real)
                lock.lock(); descriptors.append(descriptor); lock.unlock()
                return descriptor
            }
            return shelf
        }
        func closed(_ index: Int) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return descriptors.count > index && fcntl(descriptors[index], F_GETFD) == -1
        }
        let shelf = makeShelf()
        shelf.startScreenshotWatcher()
        shelf.startScreenshotWatcher()
        let free = DispatchSemaphore(value: 0)
        shelf.debugRecentScanQueue.async { free.signal() }
        precondition(free.wait(timeout: .now() + 2) == .success, "Waiting for the folder must not hold up Recent Files")
        shelf.stopScreenshotWatcher()
        answer.signal()
        spin { closed(0) }
        precondition(opens == 1 && !shelf.debugIsWatchingScreenshots, "An unwanted folder is closed, not watched")

        shelf.startScreenshotWatcher()
        shelf.stopScreenshotWatcher()
        shelf.startScreenshotWatcher()
        answer.signal()
        spin { shelf.debugIsWatchingScreenshots }
        precondition(opens == 2, "Starting again while the folder is opening must not open it twice")
        precondition(shelf.debugKnownScreenshotNames == ["old.png"] && shelf.items.isEmpty, "Files already there are never added")
        shelf.stopScreenshotWatcher()
        spin { closed(1) }

        autoreleasepool {
            let temporary = makeShelf()
            temporary.startScreenshotWatcher()
        }
        answer.signal()
        spin { closed(2) }

        denied = true
        shelf.startScreenshotWatcher()
        answer.signal()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        precondition(opens == 4 && !shelf.debugIsWatchingScreenshots, "Without access Brim carries on quietly")
    }

    private static func checkBlockedKeyPresses() {
        let trusted = StudioPermissions.isAccessibilityTrusted, request = StudioPermissions.requestAccessibility
        let uptime = StudioPermissions.uptime
        defer {
            StudioPermissions.isAccessibilityTrusted = trusted
            StudioPermissions.requestAccessibility = request
            StudioPermissions.uptime = uptime
        }
        var allowed = false, now: TimeInterval = 100, asks = 0, sent = 0
        var finish: () -> Void = {}
        StudioPermissions.isAccessibilityTrusted = { allowed }
        StudioPermissions.uptime = { now }
        StudioPermissions.requestAccessibility = { done in asks += 1; finish = done }
        func press() { StudioPermissions.sendUserKey { sent += 1 } }
        // Nothing is posted: the stand-in says Brim isn't allowed.
        HIDPostAuxKey(NX_KEYTYPE_SOUND_UP)
        precondition(asks == 1, "A blocked media button must ask for access")
        GenericKeyPress(keyCode: 0).send()
        for _ in 0..<20 { press() }
        now = 115
        press()
        precondition(asks == 1 && sent == 0, "Presses must not stack requests while one is being made")
        finish()
        press()
        finish()
        now = 120
        press()
        precondition(asks == 2, "Ask at most once every ten seconds")
        now = 126
        press()
        finish()
        precondition(asks == 3)
        allowed = true
        now = 200
        press()
        precondition(sent == 1 && asks == 3, "An allowed press goes straight through")
    }

    private static func checkUpNextWithoutEvents() {
        precondition(UpNextCalenderSource.emptyState(for: .notDetermined) == .notAsked)
        precondition(UpNextCalenderSource.emptyState(for: .denied) == .accessOff)
        precondition(UpNextCalenderSource.emptyState(for: .restricted) == .accessOff)
        if #available(macOS 14, *) {
            precondition(UpNextCalenderSource.emptyState(for: .fullAccess) == .noEvents)
            precondition(UpNextCalenderSource.emptyState(for: .writeOnly) == .accessOff, "Write-only access can't read events")
        }
        let real = UpNextCalenderSource.authorizationStatus
        defer { UpNextCalenderSource.authorizationStatus = real }
        var status = EKAuthorizationStatus.notDetermined
        UpNextCalenderSource.authorizationStatus = { status }
        let item = UpNextScrubberTouchBarItem(identifier: .init("check.upnext"), interval: 60, from: 0, to: 12, maxToShow: 3, autoResize: false)
        func shown(_ title: String) -> Bool {
            guard let prompt = item.debugPrompt else { return false }
            // The default width, which the notch and the Touch Bar both use.
            precondition(prompt.view.fittingSize.width <= 175, "\(title) is too wide: \(prompt.view.fittingSize.width)")
            return prompt.title == " \(title) "
        }
        precondition(shown("Connect Calendar"))
        status = .denied
        item.debugRefresh()
        precondition(shown("Turn On Calendar"), "A refresh must notice the change")
        var opened: [String] = []
        let openURL = StudioPermissions.openURL
        StudioPermissions.openURL = { opened.append($0.absoluteString) }
        item.debugPrompt?.actions.first?.closure?()
        StudioPermissions.openURL = openURL
        precondition(opened == ["x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"])
        item.debugShowPrompt(.noEvents)
        precondition(shown("No upcoming events"))
    }

    private static func checkRemindersAccess() {
        let status = UpNextReminderSource.authorizationStatus, fetch = UpNextReminderSource.fetch
        let calendarStatus = UpNextCalenderSource.authorizationStatus
        defer {
            UpNextReminderSource.authorizationStatus = status
            UpNextReminderSource.fetch = fetch
            UpNextCalenderSource.authorizationStatus = calendarStatus
        }
        var granted = EKAuthorizationStatus.authorized
        if #available(macOS 14, *) { granted = .fullAccess }
        var access = EKAuthorizationStatus.notDetermined, fetches = 0
        UpNextCalenderSource.authorizationStatus = { .denied }
        UpNextReminderSource.authorizationStatus = { access }
        UpNextReminderSource.fetch = { _, _, _, done in
            fetches += 1
            done([UpNextEventModel(title: "Check task", startDate: Date().addingTimeInterval(600), sourceType: .reminders)])
        }
        let source = UpNextReminderSource()
        func count() -> Int { source.getUpcomingEvents(dateLowerBounds: Date(), dateUpperBounds: Date().addingTimeInterval(3600)).count }
        let item = UpNextScrubberTouchBarItem(identifier: .init("check.reminders"), interval: 60, from: 0, to: 12, maxToShow: 3, autoResize: false)
        func refresh() {
            source.refreshPermission()
            item.debugRefresh()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        for refused in [EKAuthorizationStatus.notDetermined, .denied, .restricted] {
            access = refused
            refresh()
            precondition(!source.hasPermission && count() == 0 && fetches == 0 && item.debugPrompt != nil, "No access, no reminders")
        }
        access = granted
        refresh()
        precondition(source.hasPermission && count() == 1 && item.debugPrompt == nil, "A refresh must notice access turned on")
        access = .denied
        let read = fetches
        refresh()
        precondition(!source.hasPermission && count() == 0 && fetches == read && item.debugPrompt != nil, "A refresh must notice access turned off")
        access = granted
        refresh()
        precondition(count() == 1 && item.debugPrompt == nil)
        print("PASS: Up Next notices Reminders access being turned on and off at its next refresh.")
    }

    private static func checkMusicPausing() {
        let pauser = MeetingMediaPauser.shared
        let running = MeetingMediaPauser.runningBundleIDs, script = MeetingMediaPauser.runScript, enabled = pauser.isEnabled
        defer {
            pauser.isEnabled = false
            pauser.isEnabled = enabled
            MeetingMediaPauser.runningBundleIDs = running
            MeetingMediaPauser.runScript = script
        }
        var players: Set<String> = ["com.spotify.client", "com.apple.Music"]
        var error: Int?, playing = false, scripts = 0
        MeetingMediaPauser.runningBundleIDs = { players }
        MeetingMediaPauser.runScript = { _ in
            DispatchQueue.main.async { scripts += 1 }
            return (playing && error == nil, error)
        }
        func wait(_ count: Int, _ action: () -> Void) {
            let target = scripts + count
            action()
            spin { scripts >= target }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        func pause(_ answer: Int?) { error = answer; wait(players.count) { pauser.pausePlayingMediaIfEnabled() } }
        pauser.isEnabled = false
        pauser.isEnabled = true
        pause(-600)
        precondition(pauser.blockedApps.isEmpty, "Other errors stay quiet")
        pause(-1743)
        precondition(pauser.blockedApps == ["Spotify", "Music"], "A refused player must be remembered")
        pause(-600)
        precondition(pauser.blockedApps == ["Spotify", "Music"], "Another error doesn't mean pausing works")
        players = ["com.spotify.client"]
        pause(nil)
        precondition(pauser.blockedApps == ["Music"], "Working again clears the hint for that app")
        pauser.isEnabled = false
        precondition(pauser.blockedApps.isEmpty, "Turning auto-pause off clears the hint")
        pauser.isEnabled = true
        playing = true
        pause(nil)
        error = -1743
        wait(1) { pauser.resumePausedMediaIfNeeded() }
        precondition(pauser.blockedApps == ["Spotify"], "A refused resume counts too")
        print("PASS: Meeting Mode remembers which player macOS blocks, and forgets once pausing works or auto-pause is off.")
    }

    private static func checkSafeModeDesktop() {
        let safe = ScreenShareSafeModeController.shared
        let run = ScreenShareSafeModeController.runTool, read = ScreenShareSafeModeController.isFinderDesktopVisible
        let defaults = UserDefaults.standard
        let keys = [ScreenShareSafeModeController.safeModeActiveKey, ScreenShareSafeModeController.savedCreateDesktopKey]
        defer {
            keys.forEach { defaults.removeObject(forKey: $0) }
            ScreenShareSafeModeController.runTool = run
            ScreenShareSafeModeController.isFinderDesktopVisible = read
        }
        // A pretend Finder: how many more writes and restarts work, and what its setting says.
        var visible = true, writes = 100, restartFailures = 0, commands = 0
        ScreenShareSafeModeController.isFinderDesktopVisible = { visible }
        ScreenShareSafeModeController.runTool = { tool, arguments in
            commands += 1
            if tool == "/usr/bin/defaults" {
                guard writes > 0 else { return false }
                writes -= 1
                visible = arguments.last == "true"
                return true
            }
            precondition(tool == "/usr/bin/killall" && arguments == ["Finder"])
            guard restartFailures > 0 else { return true }
            restartFailures -= 1
            return false
        }
        func reset() { visible = true; writes = 100; restartFailures = 0; commands = 0; keys.forEach { defaults.removeObject(forKey: $0) } }
        func saved() -> Bool? { defaults.object(forKey: keys[1]) as? Bool }
        func active() -> Bool { defaults.bool(forKey: keys[0]) }
        @discardableResult func toggle() -> Bool {
            var answer: Bool?
            safe.toggle { answer = $0 }
            spin { answer != nil }
            return answer!
        }
        if safe.isActive { toggle() }

        reset()
        precondition(toggle() && safe.isActive && safe.problem == nil && !visible && saved() == true && active())
        precondition(!toggle() && !safe.isActive && safe.problem == nil && visible && saved() == nil && !active())

        // Turning on fails: off again, with everything put back.
        reset()
        restartFailures = 1
        precondition(!toggle() && !safe.isActive && safe.problem == ScreenShareSafeModeController.hideProblem)
        precondition(visible && saved() == nil && !active(), "What was there must be restored")
        for failing in [{ writes = 0 }, { restartFailures = 2 }] {
            reset()
            failing()
            precondition(!toggle() && !safe.isActive && safe.problem == ScreenShareSafeModeController.hideProblem)
            precondition(visible && saved() == nil && !active(), "Icons that still show leave nothing to restore later")
        }
        // Stuck hidden: it stays on, so that Turn Off can try again.
        reset()
        writes = 1
        restartFailures = 1
        precondition(toggle() && safe.isActive && safe.problem == ScreenShareSafeModeController.restoreProblem && !visible && saved() == true)
        writes = 100
        precondition(!toggle() && safe.problem == nil && visible && saved() == nil)

        // Turning off fails: say so and keep the saved value.
        reset()
        toggle()
        restartFailures = 1
        precondition(toggle() && safe.isActive && safe.problem == ScreenShareSafeModeController.restoreProblem)
        precondition(saved() == true && active(), "The saved value must survive for another try")
        precondition(!toggle() && safe.problem == nil && visible && saved() == nil && !active())

        // A value left over from a failed restore isn't replaced by what Finder shows now.
        reset()
        defaults.set(true, forKey: keys[1])
        visible = false
        precondition(toggle() && saved() == true)
        precondition(!toggle() && visible)

        // Icons the user had already hidden are left alone.
        reset()
        visible = false
        precondition(toggle() && !toggle() && !visible && commands == 0 && saved() == nil)

        // Off again before the first change has finished.
        reset()
        var answers = 0
        safe.activate { _ in answers += 1 }
        safe.deactivate { _ in answers += 1 }
        spin { answers == 2 }
        precondition(!safe.isActive && safe.problem == nil && visible && saved() == nil && !active())

        // Quit and crash restore.
        reset()
        toggle()
        safe.restoreSynchronouslyIfNeeded()
        precondition(!safe.isActive && visible && saved() == nil && !active(), "Quitting must restore")
        reset()
        toggle()
        restartFailures = 2
        toggle()
        safe.restoreSynchronouslyIfNeeded()
        precondition(saved() == true && active(), "A restore that fails on quit is tried again at launch")
        ScreenShareSafeModeController.restoreCrashedSafeModeIfNeeded()
        spin { !active() }
        precondition(!safe.isActive && safe.problem == nil && visible && saved() == nil)
        reset()
        visible = false
        keys.forEach { defaults.set(true, forKey: $0) }
        restartFailures = 1
        ScreenShareSafeModeController.restoreCrashedSafeModeIfNeeded()
        spin { safe.problem != nil }
        precondition(safe.isActive && safe.problem == ScreenShareSafeModeController.restoreProblem && saved() == true && active())
        precondition(!toggle() && visible && saved() == nil && !active())
        print("PASS: Safe Mode reports icons it couldn't hide or bring back, and keeps the saved setting until a restore works.")
    }

    private static func runPomodoroCoordinatorChecks() {
        let suite = "MTMR.Pomodoro.Checks.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { preconditionFailure("Pomodoro checks need isolated defaults") }
        defaults.removePersistentDomain(forName: suite)
        var now = Date(timeIntervalSince1970: 30_000)
        var completions: [PomodoroTimerCoordinator.State.Phase] = []
        let coordinator = PomodoroTimerCoordinator(defaults: defaults, clock: { now }, drivesRunLoop: false, deliver: { completions.append($0) })

        coordinator.start(key: "profile.widget-a", phase: .work, duration: 10)
        coordinator.start(key: "profile.widget-b", phase: .rest, duration: 20)
        precondition(coordinator.stateIsActive(key: "profile.widget-a") && coordinator.stateIsActive(key: "profile.widget-b"))
        now = now.addingTimeInterval(10)
        coordinator.processDeadlines()
        precondition(!coordinator.stateIsActive(key: "profile.widget-a") && coordinator.stateIsActive(key: "profile.widget-b"))
        precondition(completions == [.work], "An absent widget must still complete once")
        coordinator.processDeadlines()
        precondition(completions == [.work], "Repeated deadline checks must not repeat notifications")

        // Seed persisted state and create a fresh coordinator to exercise launch restoration.
        let restoredKey = "other-profile.widget"
        let restoredState = PomodoroTimerCoordinator.State(phase: .rest, deadline: now.addingTimeInterval(5))
        defaults.set(try! JSONEncoder().encode(restoredState), forKey: "MTMR.Pomodoro.state.\(restoredKey)")
        let restored = PomodoroTimerCoordinator(defaults: defaults, clock: { now }, drivesRunLoop: false, deliver: { completions.append($0) })
        precondition(restored.stateIsActive(key: restoredKey), "Startup must load sessions even with no view attached")
        now = now.addingTimeInterval(6)
        restored.processDeadlines()
        restored.processDeadlines()
        precondition(completions == [.work, .rest], "A restored expired session must notify only once")

        let firstView = PomodoroBarItem(identifier: .init("check.pomodoro.first"), workTime: 10, restTime: 5, persistenceKey: "view-check")
        let secondView = PomodoroBarItem(identifier: .init("check.pomodoro.second"), workTime: 10, restTime: 5, persistenceKey: "view-check")
        let firstToken = restored.attach(firstView, key: "profile.views")
        let secondToken = restored.attach(secondView, key: "profile.views")
        weak var releasedView: PomodoroBarItem?
        autoreleasepool {
            let temporary = PomodoroBarItem(identifier: .init("check.pomodoro.temporary"), workTime: 10, restTime: 5, persistenceKey: "view-check-temporary")
            releasedView = temporary
            _ = restored.attach(temporary, key: "profile.views")
        }
        precondition(releasedView == nil, "Coordinator subscriptions must not retain their views")
        restored.start(key: "profile.views", phase: .work, duration: 10)
        precondition(firstView.title == secondView.title && firstView.title != "Focus", "All live views must reflect one shared session")
        restored.detach(key: "profile.views", subscriptionID: firstToken)
        restored.detach(key: "profile.views", subscriptionID: secondToken)
        restored.stop(key: "profile.views")
        restored.processDeadlines()
        precondition(!restored.stateIsActive(key: "profile.views"))

        defaults.removePersistentDomain(forName: suite)
        print("PASS: Pomodoro coordinator restores deadlines, completes hidden timers once, isolates timer keys, and updates multiple views.")
    }

    static func runStudioPolicyChecks() {
        LaunchSession.runDesktopChecks()
        precondition(StudioWorkspaceResponsePolicy.includesWorkspace(method:"GET",statusOnly:false))
        precondition(!StudioWorkspaceResponsePolicy.includesWorkspace(method:"GET",statusOnly:true))
        precondition(StudioWorkspaceResponsePolicy.includesWorkspace(method:"POST",statusOnly:true))
        let store = StudioStore.shared
        let session: [String:Any] = ["apps":["com.apple.Safari"],"websites":["https://learn.canterbury.ac.nz"],"shortcut":"Study time"]
        func sessionButton(_ settings: [String:Any]) -> [String:Any] {
            ["type":"staticButton","title":"Study","actions":[["trigger":"singleTap","action":"launchSession","session":settings]]]
        }
        precondition(store.validates([sessionButton(session)]))
        for invalid in [["apps":["/Applications/Test.app"]],["websites":["file:///tmp/a"]],
                        ["websites":["shortcuts://run-shortcut?name=X"]],["shortcut":"--help"],
                        ["websites":["https://user:password@example.org"]],
                        ["websites":["https://@example.org"]],
                        ["websites":["https://:@example.org"]],
                        ["websites":["https://example.org:0"]],
                        ["websites":["https://example.org:65536"]],
                        ["websites":["https://example.org:99999"]],
                        ["websites":["https://[invalid]"]],
                        ["websites":["https://example.org/\u{202E}exe"]],
                        ["websites":["https://example.org/\u{FEFF}a"]],
                        ["shortcut":"Study\u{202E}time"],
                        ["shortcut":"Study\u{2066}time"],
                        ["shortcut":"\u{FEFF}Study"],
                        ["shortcut":"Study\u{2028}time"],
                        ["shortcut":"Study\ntime"],
                        ["shortcut":String(repeating:"a",count:101)],
                        ["shortcut":String(repeating:"😀",count:101)],
                        ["apps":(1...13).map { "com.example.app\($0)" }],
                        ["websites":(1...21).map { "https://example.org/\($0)" }],
                        ["apps":["com.apple.Safari","com.apple.Safari"]],
                        ["websites":["https://example.org","https://example.org"]],
                        ["websites":["https://example.org/" + String(repeating:"a",count:2040)]],
                        ["extra":"x"]] as [[String:Any]] {
            precondition(!store.validates([sessionButton(session.merging(invalid) { _, replacement in replacement })]))
        }
        // Valid boundaries & IPv6 parity
        precondition(store.validates([sessionButton([
            "apps": (1...12).map { "com.example.app\($0)" },
            "websites": ["https://[::1]:8080", "https://example.org:65535"] + (3...20).map { "https://example.org/\($0)" },
            "shortcut": String(repeating: "😀", count: 100)
        ])]))
        // Legacy action piggybacking on a launchSession button must be rejected at both StudioStore and Decodable layers.
        for legacy in [
            ["action": "openUrl", "url": "https://evil.example"],
            ["longAction": "keyPress", "longKeycode": 0],
            ["url": "https://evil.example"],
            ["keycode": 0],
            ["modifiers": ["command"]]
        ] as [[String: Any]] {
            let piggybacked = sessionButton(session).merging(legacy) { _, next in next }
            precondition(!store.validates([piggybacked]), "Legacy action keys cannot piggyback on launchSession")
            let rawData = try! JSONSerialization.data(withJSONObject: [piggybacked])
            precondition(rawData.barItemDefinitions() == nil, "Decodable must reject legacy action keys on launchSession")
        }
        // Unknown keys in LaunchSession Decodable & non-JSON objects in LaunchSession.parse
        let extraKeyJSON = #"{"apps":["com.apple.Safari"],"websites":[],"shortcut":"","extra":true}"#.data(using: .utf8)!
        precondition((try? JSONDecoder().decode(LaunchSession.self, from: extraKeyJSON)) == nil)
        let nullDesktopJSON = #"{"apps":["com.apple.Safari"],"websites":[],"shortcut":"","newDesktop":null}"#.data(using: .utf8)!
        precondition((try? JSONDecoder().decode(LaunchSession.self, from: nullDesktopJSON)) == nil)
        precondition(LaunchSession.parse(["apps": [Date()], "websites": [], "shortcut": ""]) == nil)
        precondition(LaunchSession.parse(["apps":[],"websites":[],"shortcut":""]) == nil)
        let nilDesktop = LaunchSession(apps: ["com.apple.Safari"], websites: [], shortcut: "", newDesktop: nil)
        let falseDesktop = LaunchSession(apps: ["com.apple.Safari"], websites: [], shortcut: "", newDesktop: false)
        precondition(nilDesktop.approvalKey != nil && nilDesktop.approvalKey == falseDesktop.approvalKey,
                     "newDesktop: nil and newDesktop: false must share one approval key")
        print("PASS: session buttons decode and invalid/piggybacked/over-limit/duplicate/BiDi launch destinations are rejected without launching anything.")
        precondition(!store.validates([["type":"group","items":[["type":"staticButton","title":"X","action":"openUrl","url":"file:///tmp/test"]]]]))
        precondition(!store.validates([["type":"staticButton","title":"X","executablePath":"unused"]]))
        precondition(!store.validates([["type":"group","items":"invalid"]]))
        precondition(store.validates([["type":"staticButton","title":"X","action":"openUrl","url":"https://example.org"]]))
        precondition("\"title // kept\" /* gone */".stripComments().trim() == "\"title // kept\"")
        precondition("#fff0".hexColor != nil && "#gg1234".hexColor == nil)
        let deadline=Date(timeIntervalSince1970:10_000)
        precondition(PomodoroBarItem.remainingSeconds(deadline:deadline,now:Date(timeIntervalSince1970:9_997.2))==3)
        precondition(PomodoroBarItem.remainingSeconds(deadline:deadline,now:Date(timeIntervalSince1970:10_000))==0)
        // Cluster-preserving minimum-width & out-of-bounds protected icon clamp checks
        do {
            let narrowCluster: [StudioPositionedView.MinimumWidthEntry] = [
                .init(frame: NSRect(x: 0, y: 0, width: 24, height: 30), minimumWidth: 30, isProtectedIcon: true),
                .init(frame: NSRect(x: 26, y: 0, width: 24, height: 30), minimumWidth: 30, isProtectedIcon: true),
                .init(frame: NSRect(x: 52, y: 0, width: 24, height: 30), minimumWidth: 30, isProtectedIcon: true),
                .init(frame: NSRect(x: 82, y: 0, width: 160, height: 30), minimumWidth: 64, isProtectedIcon: false),
                .init(frame: NSRect(x: 777, y: 0, width: 84, height: 30), minimumWidth: 40, isProtectedIcon: false),
            ]
            guard let resolvedNarrow = StudioPositionedView.resolveClusterFrames(narrowCluster, availableWidth: 861) else {
                preconditionFailure("Narrow transport cluster must trigger resolution")
            }
            for idx in 0..<3 {
                precondition(resolvedNarrow[idx].width >= 30, "Transport button \(idx) must widen to >= 30pt")
            }
            precondition(resolvedNarrow[1].minX >= resolvedNarrow[0].maxX - 0.5 && resolvedNarrow[2].minX >= resolvedNarrow[1].maxX - 0.5,
                         "Widened transport buttons must not overlap")
            precondition(resolvedNarrow[4].minX == 777 && resolvedNarrow[4].maxX == 861,
                         "Right-aligned clock must remain anchored at the right edge")

            let rightOOBEntries: [StudioPositionedView.MinimumWidthEntry] = [
                .init(frame: NSRect(x: 12, y: 0, width: 80, height: 30), minimumWidth: 40, isProtectedIcon: false),
                .init(frame: NSRect(x: 845, y: 0, width: 30, height: 30), minimumWidth: 30, isProtectedIcon: true),
            ]
            guard let resolvedRightOOB = StudioPositionedView.resolveClusterFrames(rightOOBEntries, availableWidth: 861) else {
                preconditionFailure("Right-edge out-of-bounds protected icon must trigger clamp")
            }
            precondition(resolvedRightOOB[0].minX == 12 && resolvedRightOOB[0].width == 80,
                         "Unrelated alignment lane must remain undisturbed")
            precondition(resolvedRightOOB[1].width >= 30 && resolvedRightOOB[1].minX >= 0 && resolvedRightOOB[1].maxX <= 861,
                         "Right-edge protected icon must clamp cleanly inside [0, availableWidth]")

            let rightOOBWithFlex: [StudioPositionedView.MinimumWidthEntry] = [
                .init(frame: NSRect(x: 740, y: 0, width: 90, height: 30), minimumWidth: 40, isProtectedIcon: false),
                .init(frame: NSRect(x: 842, y: 0, width: 30, height: 30), minimumWidth: 30, isProtectedIcon: true),
            ]
            guard let resolvedFlex = StudioPositionedView.resolveClusterFrames(rightOOBWithFlex, availableWidth: 861) else {
                preconditionFailure("Right-edge out-of-bounds icon with flex neighbor must trigger clamp")
            }
            precondition(resolvedFlex[1].width >= 30 && resolvedFlex[1].maxX <= 861,
                         "Right-edge protected icon must reclaim from flex neighbor and clamp inside availableWidth")
            precondition(resolvedFlex[0].maxX <= resolvedFlex[1].minX,
                         "Flex neighbor must not overlap clamped right-edge protected icon")

            let leftOOBEntries: [StudioPositionedView.MinimumWidthEntry] = [
                .init(frame: NSRect(x: -12, y: 0, width: 30, height: 30), minimumWidth: 30, isProtectedIcon: true),
            ]
            guard let resolvedLeftOOB = StudioPositionedView.resolveClusterFrames(leftOOBEntries, availableWidth: 861) else {
                preconditionFailure("Left-edge out-of-bounds protected icon must trigger clamp")
            }
            precondition(resolvedLeftOOB[0].minX >= 0 && resolvedLeftOOB[0].maxX <= 861 && resolvedLeftOOB[0].width >= 30,
                         "Left-edge protected icon must clamp cleanly inside [0, availableWidth]")
        }

        // Mixer scene checks: partial scenes must restore unmatched ducked apps with persist: false before clearing duck state
        do {
            let mixer = AppAudioMixerEngine.shared
            let origRemember = mixer.rememberVolumes
            let origDucked = mixer.isDucked
            let origPreDuck = mixer.preDuckVolumes
            defer {
                mixer.rememberVolumes = origRemember
                mixer.setDuckState(active: origDucked, preDuckVolumes: origPreDuck)
            }
            mixer.rememberVolumes = true

            // Calls scene: Zoom kept (1.0), Spotify lowered (0.20), unmatched VLC restored from duck (0.40 -> 0.80, persist: false)
            let callsApps = [
                AudioAppEntry(pid: 101, name: "Zoom", bundleID: "us.zoom.xos", icon: nil, supportsVolumeSlider: true, volume: 0.45, isMuted: false, audioProcessObjectIDs: []),
                AudioAppEntry(pid: 102, name: "Spotify", bundleID: "com.spotify.client", icon: nil, supportsVolumeSlider: true, volume: 0.30, isMuted: false, audioProcessObjectIDs: []),
                AudioAppEntry(pid: 103, name: "VLC", bundleID: "org.videolan.vlc", icon: nil, supportsVolumeSlider: true, volume: 0.40, isMuted: false, audioProcessObjectIDs: []),
            ]
            mixer.setDuckState(active: true, preDuckVolumes: [
                AppAudioMixerEngine.appKey(for: callsApps[0]): 0.90,
                AppAudioMixerEngine.appKey(for: callsApps[1]): 0.60,
                AppAudioMixerEngine.appKey(for: callsApps[2]): 0.80,
            ])
            var callsApplied: [String: (volume: Float, persist: Bool)] = [:]
            let callsHandled = mixer.applyScene("Calls", apps: callsApps) { idx, volume, persist in
                precondition(mixer.isDucked, "Duck state must remain active until all scene/restore writes finish")
                callsApplied[callsApps[idx].bundleID] = (volume, persist)
            }
            precondition(callsHandled)
            precondition(!mixer.isDucked && mixer.preDuckVolumes.isEmpty, "Calls scene must clear duck state after restore")
            precondition(callsApplied["us.zoom.xos"]?.volume == 1.0 && callsApplied["us.zoom.xos"]?.persist == true)
            precondition(callsApplied["com.spotify.client"]?.volume == 0.20 && callsApplied["com.spotify.client"]?.persist == true)
            precondition(callsApplied["org.videolan.vlc"]?.volume == 0.80 && callsApplied["org.videolan.vlc"]?.persist == false,
                         "Unmatched VLC must restore to 0.80 with persist: false after Calls scene while ducked")

            // Focus scene: Slack quieted (0.25), Spotify set (0.70), unmatched Finder/CustomApp restored from duck (0.40 -> 0.80, persist: false)
            let focusApps = [
                AudioAppEntry(pid: 201, name: "Slack", bundleID: "com.tinyspeck.slackmacgap", icon: nil, supportsVolumeSlider: true, volume: 0.25, isMuted: false, audioProcessObjectIDs: []),
                AudioAppEntry(pid: 202, name: "Spotify", bundleID: "com.spotify.client", icon: nil, supportsVolumeSlider: true, volume: 0.30, isMuted: false, audioProcessObjectIDs: []),
                AudioAppEntry(pid: 203, name: "IINA", bundleID: "com.colliderli.iina", icon: nil, supportsVolumeSlider: true, volume: 0.40, isMuted: false, audioProcessObjectIDs: []),
            ]
            mixer.setDuckState(active: true, preDuckVolumes: [
                AppAudioMixerEngine.appKey(for: focusApps[0]): 0.50,
                AppAudioMixerEngine.appKey(for: focusApps[1]): 0.60,
                AppAudioMixerEngine.appKey(for: focusApps[2]): 0.80,
            ])
            var focusApplied: [String: (volume: Float, persist: Bool)] = [:]
            let focusHandled = mixer.applyScene("Focus", apps: focusApps) { idx, volume, persist in
                precondition(mixer.isDucked, "Duck state must remain active until all scene/restore writes finish")
                focusApplied[focusApps[idx].bundleID] = (volume, persist)
            }
            precondition(focusHandled)
            precondition(!mixer.isDucked && mixer.preDuckVolumes.isEmpty, "Focus scene must clear duck state after restore")
            precondition(focusApplied["com.tinyspeck.slackmacgap"]?.volume == 0.25 && focusApplied["com.tinyspeck.slackmacgap"]?.persist == true)
            precondition(focusApplied["com.spotify.client"]?.volume == 0.70 && focusApplied["com.spotify.client"]?.persist == true)
            precondition(focusApplied["com.colliderli.iina"]?.volume == 0.80 && focusApplied["com.colliderli.iina"]?.persist == false,
                         "Unmatched app must restore to 0.80 with persist: false after Focus scene while ducked")

            // Deterministic delayed-write race regression test:
            // Lower all (0.80 -> 0.40) starts and is paused mid-flight AFTER being popped from pendingVolumes.
            // While 0.40 is still in-flight, Calls scene restores unmatched VLC back to 0.80 (persist: false).
            let savedVolumesKey = "nz.caylum.brim.mixerSavedVolumes"
            let origSavedVolumes = UserDefaults.standard.dictionary(forKey: savedVolumesKey)
            let origWriter = mixer.scriptableVolumeWriter
            let vlc = AudioAppEntry(
                pid: 303,
                name: "VLC",
                bundleID: "org.videolan.vlc",
                icon: nil,
                supportsVolumeSlider: true,
                volume: 0.80,
                isMuted: false,
                audioProcessObjectIDs: []
            )
            let vlcKey = AppAudioMixerEngine.appKey(for: vlc)
            let duckTarget = Int((Float(0.40) * 256).rounded())
            let restoreTarget = Int((Float(0.80) * 256).rounded())
            defer {
                mixer.scriptableVolumeWriter = origWriter
                mixer.resetWriteQueueForTesting(bundleID: vlc.bundleID, cachedVolume: nil)
                if let origSavedVolumes {
                    UserDefaults.standard.set(origSavedVolumes, forKey: savedVolumesKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: savedVolumesKey)
                }
            }

            func runDelayedDuckRestoreRace(duckPersist: Bool, duckWriteResult: Bool, label: String) {
                mixer.rememberVolumes = true
                mixer.saveVolume(0.80, for: vlc.bundleID)
                mixer.resetWriteQueueForTesting(bundleID: vlc.bundleID, cachedVolume: 0.80)

                let writeLock = NSLock()
                var recordedWrites: [(bundleID: String, scaled: Int)] = []
                let duckWriteInFlight = DispatchSemaphore(value: 0)
                let releaseDuckWrite = DispatchSemaphore(value: 0)
                var pausedOnce = false

                mixer.scriptableVolumeWriter = { bundleID, scaled in
                    var shouldPause = false
                    writeLock.lock()
                    recordedWrites.append((bundleID, scaled))
                    if bundleID == vlc.bundleID && scaled == duckTarget && !pausedOnce {
                        pausedOnce = true
                        shouldPause = true
                    }
                    writeLock.unlock()
                    if shouldPause {
                        duckWriteInFlight.signal()
                        _ = releaseDuckWrite.wait(timeout: .now() + 5.0)
                        return duckWriteResult
                    }
                    return true
                }

                // 1. Start Lower all (0.80 -> 0.40) and wait until 0.40 is mid-flight (popped from pendingVolumes).
                mixer.setDuckState(active: true, preDuckVolumes: [vlcKey: 0.80])
                mixer.setAppVolume(vlc, volume: 0.40, persist: duckPersist)
                precondition(duckWriteInFlight.wait(timeout: .now() + 5.0) == .success,
                             "\(label): duck write did not begin in time")
                precondition(mixer.hasInFlightWrite(for: vlc.bundleID),
                             "\(label): duck write must be tracked in inFlightWriteKeys while paused")
                precondition(!mixer.hasPendingWrite(for: vlc.bundleID),
                             "\(label): duck write must already be popped from pendingVolumes")

                // 2. While 0.40 is still in-flight, pick Calls scene which restores unmatched VLC to 0.80 (persist: false).
                var restoreRequest: (volume: Float, persist: Bool)?
                let handled = mixer.applyScene("Calls", apps: [vlc]) { idx, volume, persist in
                    precondition(mixer.isDucked, "\(label): duck state must stay active while enqueuing scene writes")
                    restoreRequest = (volume, persist)
                    mixer.setAppVolume([vlc][idx], volume: volume, persist: persist)
                }
                precondition(handled, "\(label): Calls scene must succeed")
                precondition(restoreRequest?.volume == 0.80 && restoreRequest?.persist == false,
                             "\(label): Calls scene must request VLC restore to 0.80 with persist: false")
                precondition(mixer.hasPendingWrite(for: vlc.bundleID),
                             "\(label): restoration write (0.80, persist: false) must NOT be discarded by cache deduplication")
                precondition(!mixer.isDucked && mixer.preDuckVolumes.isEmpty,
                             "\(label): duck state must be cleared after superseding restoration is enqueued")

                // 3. Release the delayed 0.40 write and let the queue drain completely.
                releaseDuckWrite.signal()
                precondition(mixer.waitForWriteDrain(for: vlc.bundleID, timeout: 5.0),
                             "\(label): write queue did not drain in time")

                writeLock.lock()
                let finalWrites = recordedWrites
                writeLock.unlock()

                precondition(finalWrites.map(\.scaled) == [duckTarget, restoreTarget],
                             "\(label): expected [duck, restore] writes ([\(duckTarget), \(restoreTarget)]), got \(finalWrites.map(\.scaled))")
                precondition(mixer.cachedScaledVolume(for: vlc.bundleID) == restoreTarget,
                             "\(label): cached VLC volume must be 0.80 (\(restoreTarget)), not stale 0.40")
                precondition(mixer.savedVolume(for: vlc.bundleID) == 0.80,
                             "\(label): persisted Remember levels volume for VLC must remain 0.80, not be overwritten with 0.40")
                precondition(!mixer.isDucked && mixer.preDuckVolumes.isEmpty,
                             "\(label): final duck state must be cleared")
            }

            runDelayedDuckRestoreRace(duckPersist: false, duckWriteResult: true, label: "duck-race-ok")
            runDelayedDuckRestoreRace(duckPersist: true, duckWriteResult: false, label: "duck-race-superseded-fail")

            for duringWrite in [false, true] {
                mixer.resetWriteQueueForTesting(bundleID: vlc.bundleID, cachedVolume: 0.80)
                let paused = DispatchSemaphore(value: 0)
                let resume = DispatchSemaphore(value: 0)
                let finished = DispatchSemaphore(value: 0)
                let lock = NSLock()
                var writes = [Int]()
                func pause() {
                    paused.signal()
                    precondition(resume.wait(timeout: .now() + 5) == .success)
                }
                mixer.testRetryBoundary = { if !duringWrite { pause() } }
                mixer.testRetryFinished = { finished.signal() }
                mixer.scriptableVolumeWriter = { _, target in
                    lock.lock()
                    writes.append(target)
                    let count = writes.count
                    lock.unlock()
                    if count == 1 { return false }
                    if duringWrite && count == 2 { pause() }
                    return true
                }
                mixer.setAppVolume(vlc, volume: 0.40, persist: false)
                precondition(paused.wait(timeout: .now() + 5) == .success)
                mixer.setAppVolume(vlc, volume: 0.80, persist: false)
                resume.signal()
                precondition(finished.wait(timeout: .now() + 5) == .success)
                precondition(mixer.waitForWriteDrain(for: vlc.bundleID))
                mixer.testRetryBoundary = nil
                mixer.testRetryFinished = nil
                lock.lock()
                precondition(writes == (duringWrite ? [duckTarget, duckTarget, restoreTarget] : [duckTarget, restoreTarget]))
                lock.unlock()
                precondition(mixer.cachedScaledVolume(for: vlc.bundleID) == restoreTarget)
            }
            // A failed mute must not rewind a newer slider change during retry.
            mixer.resetWriteQueueForTesting(bundleID: vlc.bundleID, cachedVolume: 0.80)
            let muteRetryDone = DispatchSemaphore(value: 0)
            let muteLock = NSLock()
            var muteWrites = [Int]()
            mixer.scriptableVolumeWriter = { _, target in
                muteLock.lock()
                defer { muteLock.unlock() }
                muteWrites.append(target)
                return target != 0
            }
            mixer.testRetryBoundary = {
                mixer.setAppVolume(vlc, volume: 0.80, persist: false)
            }
            mixer.testRetryFinished = { muteRetryDone.signal() }
            mixer.toggleAppMute(vlc) { _, _, _ in preconditionFailure("Stale mute callback") }
            precondition(muteRetryDone.wait(timeout: .now() + 5) == .success)
            precondition(mixer.waitForWriteDrain(for: vlc.bundleID))
            mixer.testRetryBoundary = nil
            mixer.testRetryFinished = nil
            muteLock.lock()
            precondition(muteWrites == [0, restoreTarget], "Mute retry overwrote slider")
            muteLock.unlock()

        }
        print("PASS: status-only polling omits workspace data; Pomodoro deadline math tolerates delayed timer ticks; cluster min-width/OOB clamping and mixer scene duck-restore pass.")
        runResolveColorAndJogPolicyChecks()
        runResolveNumericPolicyChecks()
        runSimulatorRequestChecks()
        runWeatherCityChecks()
        runWeatherForecastChecks()
        runWeatherUnitChecks()
        runWeatherFollowChecks()
        runWeatherBridgeChecks()
        runNotchEscapeChecks()
        runNotchPointerChecks()
        runPlayerChecks()
        runStartingLayoutChecks()
        if #available(macOS 14.0, *) {
            precondition(DesignerWindowController.webConfiguration().preferences.inactiveSchedulingPolicy == WKPreferences.InactiveSchedulingPolicy.none,
                         "Studio's page stays able to answer while its window is out of sight")
        }
    }

    private final class CheckTrack: NSObject, SpotifyTrack {
        @objc var name = "Song"
        @objc var artist = "Band"
        @objc var duration = 200_000
        @objc var artworkUrl = ""
    }

    private final class CheckPlayer: NSObject, SpotifyApplication {
        var asks = 0
        var state: OSType = 0x6b505350 // playing
        @objc var playerState: OSType { asks += 1; return state }
        @objc var currentTrack: SpotifyTrack { CheckTrack() }
        @objc var playerPosition: Double { 10 }
    }

    /// Settings kept in memory, so a check of what is already there writes no preference file.
    private final class MemoryDefaults: UserDefaults {
        var values: [String: Any] = [:]
        override func string(forKey defaultName: String) -> String? { values[defaultName] as? String }
        override func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
        override func persistentDomain(forName domainName: String) -> [String: Any]? { values }
        override func synchronize() -> Bool { true }
    }

    static func runStartingLayoutChecks() {
        let defaults = UserDefaults.standard
        let keys = [StartingLayout.key, PlayerLink.clickedKey, NotchClipboardHistory.openedKey]
        let kept = keys.map { defaults.object(forKey: $0) }
        let hasTouchBar = StartingLayout.hasTouchBar
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Brim-start-selftest-\(UUID().uuidString)")
        defer {
            for (key, value) in zip(keys, kept) { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
            StartingLayout.hasTouchBar = hasTouchBar
            try? FileManager.default.removeItem(at: folder)
        }
        StartingLayout.hasTouchBar = false

        // New or updating, decided at the first launch and kept.
        func decide(_ name: String, settings: [String: Any] = [:], file: String? = nil) -> StartingLayout {
            let domain = "nz.caylum.brimcheck.start.\(name)"
            let store = MemoryDefaults()
            let library = folder.appendingPathComponent(name)
            func trace(_ path: String) { try! FileManager.default.createDirectory(at: library.appendingPathComponent(path), withIntermediateDirectories: true) }
            if let file { trace(file.replacingOccurrences(of: "BUNDLE", with: domain)) }
            store.values = settings
            StartingLayout.decide(defaults: store, domain: domain, library: library)
            let first = store.string(forKey: StartingLayout.key)!
            // Relaunching, after Brim has written plenty of its own.
            trace("Application Support/TouchBarStudio")
            trace("WebKit/\(domain)")
            StartingLayout.decide(defaults: store, domain: domain, library: library)
            precondition(store.string(forKey: StartingLayout.key) == first, "\(name): decided once")
            return StartingLayout(rawValue: first)!
        }
        precondition(decide("untouched") == .new)
        precondition(decide("saved", file: "Application Support/TouchBarStudio") == .updating)
        precondition(decide("web", file: "WebKit/BUNDLE") == .updating, "0.25.0 opened and left alone")
        precondition(decide("window", settings: ["NSWindow Frame MTMRDesignerWindow": "0 0 1280 820"]) == .updating)
        precondition(decide("settings", settings: ["nz.caylum.touchbarstudio.simulatorTrigger": "click"]) == .updating, "Only settings saved")
        precondition(decide("menubar", settings: ["NSStatusItem Preferred Position Item-0": 300]) == .updating)

        // What each gets, and gets again after relaunching.
        func types(_ items: [BarItemDefinition]) -> [String] { items.map { String(describing: $0.type).components(separatedBy: "(")[0] } }
        // Previous, play and next are plain buttons once read.
        let builtIn = ["timeButton", "staticButton", "staticButton", "staticButton", "brightness", "volume"]
        func store(_ name: String) -> StudioStore { StudioStore(directory: folder.appendingPathComponent(name)) }
        for (state, touchBar, everyday) in [(StartingLayout.new, false, true), (.new, true, false), (.notch, true, true),
                                            (.touchBar, false, false), (.updating, false, false)] {
            defaults.set(state.rawValue, forKey: StartingLayout.key)
            StartingLayout.hasTouchBar = touchBar
            for _ in 0..<2 {
                let items = store("none-\(state.rawValue)").selectedItems(bundle: nil)!
                precondition(everyday ? items.count == 9 && types(items).contains("notchMirror") : types(items) == builtIn,
                             "\(state.rawValue), Touch Bar \(touchBar): \(types(items))")
                precondition((AppSchemeHandler.startingItems(store: store("none")) != nil) == (state != .updating))
            }
        }
        StartingLayout.hasTouchBar = false
        defaults.removeObject(forKey: StartingLayout.key)
        precondition(types(store("unasked").selectedItems(bundle: nil)!) == builtIn, "Undecided counts as updating")
        StartingLayout.choose(touchBar: false)
        precondition(StartingLayout.saved == nil, "Only someone new has a layout that follows the welcome")

        // A saved layout wins, whoever it is.
        let mine: [String: Any] = ["version": 1, "profiles": ["default": ["items": [["type": "timeButton"]]]]]
        try! FileManager.default.createDirectory(at: folder.appendingPathComponent("mine"), withIntermediateDirectories: true)
        try! JSONSerialization.data(withJSONObject: mine).write(to: folder.appendingPathComponent("mine/workspace.json"))
        for state in [StartingLayout.updating, .new, .notch] {
            defaults.set(state.rawValue, forKey: StartingLayout.key)
            precondition(types(store("mine").selectedItems(bundle: nil)!) == ["timeButton"])
            precondition(AppSchemeHandler.startingItems(store: store("mine")) == nil)
        }

        // A city chosen on the notch saves the layout it was chosen in.
        defaults.set(StartingLayout.new.rawValue, forKey: StartingLayout.key)
        let fresh = store("city")
        precondition(fresh.weatherCity(slot: "weather:default:0") == "" && !FileManager.default.fileExists(atPath: fresh.file.path))
        try! fresh.setWeatherCity("Nelson", slot: "weather:default:0")
        let reopened = store("city")
        precondition(reopened.weatherCity(slot: "weather:default:0") == "Nelson" && reopened.selectedItems(bundle: nil)!.count == 9)
        defaults.set(StartingLayout.updating.rawValue, forKey: StartingLayout.key)
        precondition((try? store("old-city").setWeatherCity("Nelson", slot: "weather:default:0")) == nil)

        // Weather asks nothing and looks nothing up until it is set up.
        do {
            let original = OpenMeteoWeatherBarItem.environment
            defer { OpenMeteoWeatherBarItem.environment = original }
            var calls: [String] = []
            var stub = WeatherEnvironment()
            stub.load = { url, _ in calls.append("load \(url)"); return {} }
            stub.access = { _ in .notAsked }
            stub.askForAccess = { _ in calls.append("ask") }
            stub.locate = { _ in calls.append("locate") }
            stub.placeName = { _, _ in calls.append("name"); return {} }
            OpenMeteoWeatherBarItem.environment = stub
            let weather = OpenMeteoWeatherBarItem(identifier: .init("checks.start.weather"), city: nil, units: "imperial", refreshInterval: 600, slot: "weather:default:0")
            weather.timerFired()
            precondition(calls.isEmpty && weather.title == "Set city", "\(calls) \(weather.title)")
        }

        // Clipboard reads nothing for someone new until they open it, and Music asks no player it may not.
        for state in [StartingLayout.new, .notch, .touchBar, .updating] {
            defaults.set(state.rawValue, forKey: StartingLayout.key)
            defaults.removeObject(forKey: NotchClipboardHistory.openedKey)
            precondition(NotchClipboardHistory.shared.waitsForFirstOpen == (state != .updating), state.rawValue)
        }
        defaults.set(StartingLayout.new.rawValue, forKey: StartingLayout.key)
        let clips = NotchClipboardHistory.shared.entries.count
        NotchClipboardHistory.shared.captureCurrentClipboard()
        precondition(NotchClipboardHistory.shared.entries.count == clips)
        defaults.set(true, forKey: NotchClipboardHistory.openedKey)
        precondition(!NotchClipboardHistory.shared.waitsForFirstOpen)

        let spotify = "com.spotify.client"
        let links = (PlayerLink.processID, PlayerLink.connect, PlayerLink.isAllowed)
        defer {
            (PlayerLink.processID, PlayerLink.connect, PlayerLink.isAllowed) = links
            PlayerLink.forget(spotify)
            PlayerLink.forget("com.apple.Safari")
        }
        PlayerLink.queue.sync {}
        let player = CheckPlayer()
        var made: [String] = [], allowed = false
        PlayerLink.processID = { [spotify, "com.apple.Safari"].contains($0) ? 100 : nil }
        PlayerLink.connect = { id, _ in made.append(id); return id == spotify ? player : NSObject() }
        PlayerLink.isAllowed = { _ in allowed }
        func settle() {
            PlayerLink.queue.sync {}
            var reached = false
            DispatchQueue.main.async { reached = true }
            while !reached { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        }
        defaults.removeObject(forKey: PlayerLink.clickedKey)
        let music = MusicBarItem(identifier: .init("checks.start.music"), interval: 5, disableMarquee: true)
        settle()
        music.updatePlayer()
        settle()
        precondition(made.isEmpty && player.asks == 0, "Nothing is asked of a player macOS hasn't allowed: \(made)")
        allowed = true
        music.updatePlayer()
        settle()
        precondition(player.asks > 0, "One already allowed is asked")
        allowed = false
        player.asks = 0
        made = []
        PlayerLink.forget(spotify)
        PlayerLink.forget("com.apple.Safari")
        music.playPause()
        settle()
        settle()
        precondition(defaults.bool(forKey: PlayerLink.clickedKey) && !PlayerLink.waitsForClick && player.asks > 0, "A click is leave to ask")
        defaults.set(StartingLayout.updating.rawValue, forKey: StartingLayout.key)
        defaults.removeObject(forKey: PlayerLink.clickedKey)
        precondition(!PlayerLink.waitsForClick, "Anyone updating is as before")
        print("PASS: new or updating is decided once; someone new starts on Everyday and Weather, Clipboard and Music ask for nothing until used.")
    }

    /// One scripting object for each player, asked once a check, and no clock for one that announces itself.
    static func runPlayerChecks() {
        let spotify = "com.spotify.client", safari = "com.apple.Safari"
        let kept = (PlayerLink.processID, PlayerLink.connect)
        let player = CheckPlayer()
        var running: [String: pid_t] = [spotify: 100]
        var made = 0
        var connectedTo: [pid_t] = []
        defer {
            (PlayerLink.processID, PlayerLink.connect) = kept
            PlayerLink.forget(spotify)
            PlayerLink.forget(safari)
            AppSettings.clearSessionOverrides()
        }
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        PlayerLink.queue.sync {}
        PlayerLink.processID = { running[$0] }
        PlayerLink.connect = { id, pid in made += 1; connectedTo.append(pid); return id == spotify ? player : NSObject() }
        let center = NotificationCenter.default
        center.post(name: Notification.Name("StudioSimulatorDidOpen"), object: nil)

        /// Until what the players were asked has come back to the main thread.
        func settle() {
            for _ in 0..<3 {
                PlayerLink.queue.sync {}
                var reached = false
                DispatchQueue.main.async { reached = true }
                let limit = Date().addingTimeInterval(3)
                while !reached && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
                precondition(reached, "The main queue did not come round")
            }
        }
        let item = MusicBarItem(identifier: .init("checks.players"), interval: 5, disableMarquee: true)
        settle()
        func check() {
            player.asks = 0
            item.updatePlayer()
            settle()
        }
        check()
        precondition(player.asks == 1, "Asked \(player.asks) times in one check")
        precondition(made == 1, "\(made) scripting objects for one player")
        precondition(connectedTo == [100], "It is reached by the process that is running: \(connectedTo)")
        precondition(item.notchReadout.detail == "Song · Band", item.notchReadout.detail ?? "none")
        precondition(item.pollsEvery == MusicBarItem.driftCheckInterval, "Playing: only the slow check, \(String(describing: item.pollsEvery))")
        player.asks = 0
        for _ in 0..<3 { item.tick() }
        settle()
        precondition(player.asks == 0, "A tick between slow checks doesn't ask Spotify")
        player.state = 0x6b505370 // paused
        check()
        precondition(item.pollsEvery == nil, "Spotify says when it changes")
        player.state = 0x6b505350
        running[safari] = 7
        check()
        precondition(item.pollsEvery == MusicBarItem.driftCheckInterval, "A browser behind a playing Spotify isn't asked")
        running[spotify] = 101
        check()
        precondition(made == 2 && connectedTo == [100, 101], "A restarted player gets a new object, for its new process: \(connectedTo)")
        running[spotify] = nil
        check()
        precondition(item.pollsEvery == 5, "A browser tab says nothing, so it is asked")
        precondition(item.notchReadout.detail == "Nothing playing")
        center.post(name: Notification.Name("StudioSimulatorDidClose"), object: nil)
        check()
        precondition(item.pollsEvery == nil, "No clock behind a closed notch")
        center.post(name: Notification.Name("StudioSimulatorDidOpen"), object: nil)
        settle()
        precondition(item.pollsEvery == 5, "Asked again as soon as the notch opens")
        running[safari] = nil
        check()
        precondition(item.pollsEvery == nil, "Nothing running, nothing to ask")
        center.post(name: Notification.Name("StudioSimulatorDidClose"), object: nil)
        settle()
        print("PASS: one scripting object for each player, one question a check, and no polling for players that announce changes.")
    }

    /// One request as the editor's web view makes it, answered before this returns.
    private final class SchemeTask: NSObject, WKURLSchemeTask {
        let request: URLRequest
        var status = 0
        var body = Data()
        init(_ route: String, _ post: [String: Any]?) {
            var request = URLRequest(url: URL(string: "mtmr-app://app/api/" + route)!)
            if let post {
                request.httpMethod = "POST"
                request.httpBody = try! JSONSerialization.data(withJSONObject: post)
            }
            self.request = request
        }
        func didReceive(_ response: URLResponse) { status = (response as? HTTPURLResponse)?.statusCode ?? 0 }
        func didReceive(_ data: Data) { body.append(data) }
        func didFinish() {}
        func didFailWithError(_ error: Error) { fatalError(error.localizedDescription) }
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }

    private static func send(_ handler: AppSchemeHandler, _ route: String, _ post: [String: Any]? = nil) -> (status: Int, json: [String: Any]) {
        let task = SchemeTask(route, post)
        handler.webView(WKWebView(), start: task)
        return (task.status, task.json)
    }

    private static func temporaryDirectory(_ name: String) -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Brim-\(name)-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Every option the editor can send goes through the real request handler.
    static func runSimulatorRequestChecks() {
        let directory = temporaryDirectory("simulator-selftest")
        defer { try? FileManager.default.removeItem(at: directory) }
        let handler = AppSchemeHandler(webRoot: directory, store: StudioStore(directory: directory))
        let defaults = UserDefaults.standard
        let prefix = "nz.caylum.touchbarstudio."
        let keys = ["simulatorMode", "simulatorNotchStyle", "notchLook", "glassAmount", "simulatorTrigger", "simulatorHotkey",
                    "simulatorHideAfterTap", "simulatorHideInFullScreen"].map { prefix + $0 }
        let saved = keys.map { defaults.object(forKey: $0) }
        let controller = TouchBarController.shared
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        defer {
            controller.clearSimulatorIfPresent()
            for (key, value) in zip(keys, saved) { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
            AppSettings.clearSessionOverrides()
        }
        // The last value of each is the quiet one.
        let values: [String: [Any]] = [
            "enabled": [true],
            "mode": ["bottom", "notch"],
            "notchStyle": ["pill", "auto", "notch"],
            "notchLook": ["blocks", "classic", "glass", "dials"],
            "glassAmount": [0, 0.5, 1, NSNull()],
            "trigger": ["hover", "hotkey", "click"],
            "hotkey": ["optionShiftT", "optionSpace", "controlSpace", "commandShiftB", "off"],
            "hideAfterTap": [true, false],
            "hideInFullScreen": [true, false],
        ]
        for key in values.keys.sorted() {
            for value in values[key]! {
                let reply = send(handler, "simulator", [key: value])
                precondition(reply.status == 200 && reply.json["success"] as? Bool == true,
                             "The Mac rejected \(key) = \(value): \(reply.json["error"] ?? reply.status)")
            }
        }
        precondition(Set(values.keys) == AppSchemeHandler.simulatorKeys, "Give every simulator option a value to send here")
        precondition(send(handler, "simulator", ["notchColour": "red"]).status == 400, "An unknown option is still refused")

        controller.createAndUpdatePreset(newJsonItems: Data(#"[{"type":"darkMode"},{"type":"timeButton"}]"#.utf8).barItemDefinitions()!)
        for look in [NotchLook.blocks, .classic, .glass, .dials] {
            let reply = send(handler, "simulator", ["notchLook": look.rawValue])
            precondition(reply.status == 200 && reply.json["notchLook"] as? String == look.rawValue, "The reply keeps \(look)")
            precondition(NotchLook.current == look)
            let stored = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier!)?[prefix + "notchLook"] as? String
            precondition(stored == look.rawValue, "\(look) is written to preferences, so it survives a relaunch")
            precondition(send(handler, "studio?statusOnly=1").json["notchLook"] as? String == look.rawValue, "A reload reads \(look) back")
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            guard let panel = controller.editorNotch else { preconditionFailure("No notch to draw \(look)") }
            panel.alphaValue = 0
            let views = controller.items.values.compactMap(\.view)
            precondition(panel.isNotchOpen && panel.showsTiles == look.isPieces && !views.isEmpty && views.allSatisfy { $0.window === panel },
                         "The notch opens and draws \(look)")
        }
        print("PASS: /api/simulator accepts all \(values.count) options the editor sends; Dials, Color Blocks, Classic and Liquid Glass each apply, redraw, persist and read back.")
    }

    /// A pop-up that counts as up without ever being put on screen.
    private final class CheckPopover: NSPopover {
        var onClose: () -> Void = {}
        private var closed = false
        override var isShown: Bool { !closed }
        override func close() {
            guard !closed else { return }
            closed = true
            onClose()
            delegate?.popoverDidClose?(Notification(name: NSPopover.didCloseNotification, object: self))
        }
        override func performClose(_: Any?) { close() }
    }

    /// Escape, sent as a real key through the open notch's own monitor. The pop-ups stand in
    /// invisible windows far off screen, in the order the app has them: notch first.
    /// A closed notch watches no moves and no keys, and still opens for a pointer or a file that reaches it.
    static func runNotchPointerChecks() {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let keys = ["simulatorTrigger", "simulatorNotchStyle", "simulatorHideInFullScreen", "notchLook"]
            .map { "nz.caylum.touchbarstudio." + $0 }
        let saved = keys.map { defaults.object(forKey: $0) }
        let panel = StudioSimulator()
        let board = NSPasteboard.withUniqueName()
        defer {
            panel.removeAllMonitors()
            panel.clear()
            panel.close()
            board.releaseGlobally()
            for (key, value) in zip(keys, saved) { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
            AppSettings.clearSessionOverrides()
        }
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        AppSettings.simulatorNotchStyle = "notch"
        AppSettings.simulatorTrigger = "hover"
        AppSettings.simulatorHideInFullScreen = false
        AppSettings.notchLook = "glass"

        let screen = NSScreen.main ?? NSScreen.screens[0]
        let geometry = NotchGeometry.current(for: screen)
        let zone = StudioSimulator.notchHotzoneFrame(for: geometry)
        let around = StudioSimulator.notchSensorFrame(for: geometry)
        precondition(around.minX <= zone.minX - 60 && around.maxX >= zone.maxX + 60 && around.minY <= zone.minY - 100 && around.maxY >= zone.maxY)
        let far = NSPoint(x: screen.frame.minX + 20, y: screen.frame.minY + 20)
        let inside = NSPoint(x: zone.midX, y: screen.frame.maxY - 4)
        let below = NSPoint(x: zone.midX, y: zone.minY - 30)
        let beside = NSPoint(x: zone.minX - 30, y: inside.y)
        var mouse = far
        var buttons = 0
        var reads = 0
        panel.pointerLocation = { mouse }
        panel.pressedMouseButtons = { buttons }
        panel.sensorScreens = { [geometry] }
        panel.dragPasteboard = { reads += 1; return board }

        /// Longer than the pause, however much earlier checks have left queued ahead of it.
        func wait() {
            let limit = Date().addingTimeInterval(3)
            repeat { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) } while panel.isWaitingToOpen && Date() < limit
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        func closed(_ why: String) {
            precondition(!panel.isNotchOpen && !panel.watchesEveryMove && !panel.watchesEveryKey, "\(why): a closed notch watches nothing")
            precondition(panel.sensors.map(\.frame) == [around], "\(why): \(panel.sensors.map(\.frame))")
        }
        func open(_ why: String) {
            precondition(panel.isNotchOpen && panel.watchesEveryMove && panel.watchesEveryKey, "\(why): an open notch watches as before")
            precondition(panel.sensors.isEmpty, "\(why): no sensor over an open notch")
        }
        /// As AppKit tells the sensor, so the wiring is checked too.
        func move(_ point: NSPoint) {
            mouse = point
            guard let sensor = panel.sensors.first, let view = sensor.contentView else { preconditionFailure("No sensor to hear the pointer") }
            view.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: sensor.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
        }
        func shut() {
            panel.collapseNotch(animated: false)
            reads = 0
        }
        func pieces(in view: NSView?) -> NotchPiecesView? {
            guard let view else { return nil }
            return view as? NotchPiecesView ?? view.subviews.lazy.compactMap { pieces(in: $0) }.first
        }

        panel.expandNotch(animated: false)
        open("Opened")
        precondition(pieces(in: panel.contentView)?.trackingAreas.isEmpty == false, "Open pieces follow the pointer")
        shut()
        closed("Collapsed")
        precondition(pieces(in: panel.contentView)?.trackingAreas.isEmpty == true, "Closed pieces don't follow the pointer")

        let sensor = panel.sensors[0]
        precondition(sensor.ignoresMouseEvents && !sensor.canBecomeKey && !sensor.canBecomeMain, "Clicks go through the sensor")
        precondition(sensor.isExcludedFromWindowsMenu && sensor.sharingType == .none && !sensor.isAccessibilityElement()
            && sensor.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .stationary, .ignoresCycle]))
        precondition(sensor.contentView!.trackingAreas.contains { $0.options.contains([.mouseEnteredAndExited, .mouseMoved, .activeAlways]) })

        panel.expandNotch(animated: false, byHotkey: true)
        open("Hotkey")
        panel.collapseNotch(animated: true)
        closed("Collapse with its animation")
        panel.setStudioKeepOpen(true, screen: screen)
        open("Held by Studio")
        panel.setStudioKeepOpen(false)
        closed("Studio let go")
        panel.perform(NSSelectorFromString("handleTogglePinNotification"))
        open("Pinned")
        panel.perform(NSSelectorFromString("handleTogglePinNotification"))
        shut()
        closed("Unpinned and closed")
        panel.sensorScreens = { [geometry, geometry] }
        panel.expandNotch(animated: false)
        shut()
        precondition(panel.sensors.count == 2, "One sensor for each screen")
        panel.sensorScreens = { [geometry] }
        panel.expandNotch(animated: false)
        shut()
        closed("Back to one screen")

        // Up from below, after the pause.
        move(below)
        move(inside)
        precondition(!panel.isNotchOpen, "Not before the pause")
        wait()
        open("Came up from below")
        shut()
        // Still resting there after closing: nothing until it has left downward.
        move(NSPoint(x: inside.x + 4, y: inside.y))
        wait()
        closed("Resting where it was")
        move(beside)
        move(inside)
        wait()
        closed("Swept in from the side")
        move(below)
        move(inside)
        move(NSPoint(x: around.maxX + 100, y: inside.y))
        wait()
        closed("Passed through")
        // Gone, then straight into the hot zone in one flick: where it was before says nothing.
        move(beside)
        move(far)
        move(inside)
        wait()
        open("Fast flick")
        shut()
        move(far)
        buttons = 1
        move(inside)
        wait()
        closed("A button is held")
        buttons = 0

        // A drag elsewhere is none of the notch's business, and isn't looked into.
        board.clearContents()
        board.writeObjects([URL(fileURLWithPath: "/private/tmp/brim-check.txt") as NSURL])
        buttons = 1
        for point in [far, below, NSPoint(x: far.x, y: inside.y)] { panel.handlePointerEvent(.leftMouseDragged, at: point) }
        precondition(reads == 0, "The drag was read \(reads) times away from the notch")
        closed("Dragging elsewhere")
        mouse = inside
        panel.handlePointerEvent(.leftMouseDragged, at: inside)
        precondition(reads > 0)
        open("A file dragged to the notch")
        buttons = 0
        panel.handleLeftMouseUp()
        shut()

        // A setting changed in Studio, or a screen plugged in, arrives with the layout on the notch.
        panel.show(NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 30)), keepStrip: false)
        shut()
        closed("Shown and closed")
        func none(_ why: String) {
            precondition(panel.sensors.isEmpty && !panel.watchesEveryMove && !panel.watchesEveryKey, "\(why): nothing should be watching")
        }
        AppSettings.simulatorTrigger = "click"
        panel.applyConfiguration()
        none("No sensor when hover doesn't open")
        panel.handlePointerEvent(.mouseMoved, at: below)
        panel.handlePointerEvent(.mouseMoved, at: inside)
        wait()
        precondition(!panel.isNotchOpen, "Hover is off")
        AppSettings.simulatorTrigger = "hover"
        panel.applyConfiguration()
        closed("Hover chosen again")
        panel.sensorScreens = { [geometry, geometry] }
        panel.perform(NSSelectorFromString("screenParametersChanged"))
        precondition(panel.sensors.count == 2, "The screens changed")
        panel.sensorScreens = { [geometry] }
        panel.perform(NSSelectorFromString("screenParametersChanged"))
        closed("The screens changed back")
        AppSettings.notchLook = "dials"
        panel.applyConfiguration()
        closed("Another look")
        AppSettings.setSimulatorModeForSessionOnly("bottom")
        panel.applyConfiguration()
        none("The bar needs neither")
        AppSettings.setSimulatorModeForSessionOnly("notch")
        panel.applyConfiguration()
        shut()
        closed("The notch again")
        panel.clear()
        none("Turned off")
        panel.expandNotch(animated: false)
        shut()
        panel.removeAllMonitors()
        none("Taken down")
        print("PASS: a closed notch watches no moves or keys, its sensor lets clicks through, and hover and file drags still open it.")
    }

    static func runNotchEscapeChecks() {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let padKey = "brim.checks.scratchpad.escape"
        let keys = ["nz.caylum.touchbarstudio.simulatorNotchStyle", "nz.caylum.touchbarstudio.simulatorTrigger",
                    NotchScratchpadBarItem.activePadDefaultsKey, padKey]
        let saved = keys.map { defaults.object(forKey: $0) }
        let originalEnvironment = OpenMeteoWeatherBarItem.environment
        // Now Playing would otherwise ask a running player for its track as its window opens,
        // and macOS would put a permission prompt on screen.
        let keptOffline = NotchNowPlayingPopoverViewController.checksKeepOffline
        NotchNowPlayingPopoverViewController.checksKeepOffline = true
        let directory = temporaryDirectory("escape-selftest")
        let file = directory.appendingPathComponent("Notes.txt")
        try! Data("Sample".utf8).write(to: file)
        let panel = StudioSimulator()
        defer {
            panel.collapseNotch(animated: false)
            panel.removeAllMonitors()
            panel.clear()
            panel.close()
            OpenMeteoWeatherBarItem.environment = originalEnvironment
            NotchNowPlayingPopoverViewController.checksKeepOffline = keptOffline
            for (key, value) in zip(keys, saved) { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
            AppSettings.clearSessionOverrides()
            try? FileManager.default.removeItem(at: directory)
        }
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        AppSettings.simulatorNotchStyle = "notch"
        AppSettings.simulatorTrigger = "click"

        func openNotch() {
            panel.collapseNotch(animated: false)
            // A notch left by an earlier check would take the key first.
            for other in NSApp.windows.compactMap({ $0 as? StudioSimulator }) where other !== panel { other.removeAllMonitors() }
            panel.expandNotch(animated: false)
            precondition(panel.isNotchOpen)
        }
        func window() -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 400, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            return window
        }
        func host(_ controller: NSViewController) -> NSWindow {
            let host = window()
            host.contentViewController = controller
            host.orderFront(nil)
            // A pop-up's content sets up its keys and focus as it appears, which a hidden
            // window doesn't get to on its own here.
            controller.viewWillAppear()
            controller.viewDidAppear()
            return host
        }
        /// Every monitor sees the key, in whatever order AppKit holds them. These windows can't
        /// take the keyboard, so a field's own handling gets the key by hand, unless the notch
        /// took it and closed.
        func escape(_ window: NSWindow, typing: Bool = false) {
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                       charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
            NSApp.sendEvent(key)
            if typing && panel.isNotchOpen { window.sendEvent(key) }
        }
        func find<T: NSView>(_ type: T.Type, in view: NSView, where match: (T) -> Bool = { _ in true }) -> T? {
            if let found = view as? T, match(found) { return found }
            for child in view.subviews { if let found = find(type, in: child, where: match) { return found } }
            return nil
        }
        func finish(_ window: NSWindow) {
            window.orderOut(nil)
            window.contentViewController = nil
        }

        // Weather: the list, then the pop-up, then the notch.
        do {
            let store = StudioStore(directory: directory)
            var stub = WeatherEnvironment()
            var replies: [(Data?) -> Void] = []
            var pauses: [() -> Void] = []
            var popUp: NSWindow?
            weak var subject: OpenMeteoWeatherBarItem?
            stub.load = { _, done in replies.append(done); return {} }
            stub.after = { _, work in pauses.append(work); return {} }
            stub.access = { _ in .denied }
            stub.canType = { _ in true }
            stub.takeKeyboard = { _ in }
            stub.present = { popover, _ in popUp = host(popover.contentViewController!) }
            stub.dismiss = { popover in
                finish(popUp!)
                subject?.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: popover))
            }
            OpenMeteoWeatherBarItem.environment = stub
            openNotch()
            let item = OpenMeteoWeatherBarItem(identifier: .init("check.weather.escape"), store: store)
            subject = item
            let anchor = window()
            anchor.contentView!.addSubview(item.view)
            item.callActions(for: .singleTap)
            let content = item.cityView!
            content.field.stringValue = "Ham"
            content.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: content.field))
            pauses.last!()
            replies.last!(Data(#"{"results":[{"name":"Hamilton","latitude":1,"longitude":2}]}"#.utf8))
            precondition(content.places.count == 1 && !NotchApprovalHold.isActive)
            escape(popUp!, typing: true)
            precondition(content.places.isEmpty && item.popover != nil && panel.isNotchOpen, "First Escape closes only the list")
            escape(popUp!, typing: true)
            precondition(item.popover == nil && panel.isNotchOpen, "Then the pop-up")
            escape(panel)
            precondition(!panel.isNotchOpen, "Then the notch")
        }

        /// The same key, as it reaches Brim while another app is in front.
        func escapeElsewhere(repeating: Bool = false) {
            panel.handleKeyDown(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                 isARepeat: repeating, keyCode: 53)!, global: true)
        }
        /// Puts a pop-up up as a widget does, in a window that stands in for its own.
        func register(_ controller: NSViewController) -> (CheckPopover, NSWindow) {
            let popover = CheckPopover()
            let popUp = window()
            popUp.contentViewController = controller
            popUp.orderFront(nil)
            popover.contentViewController = controller
            popover.onClose = { finish(popUp) }
            NotchPopoverRegistry.shared.register(popover, activity: .quickPopover)
            return (popover, popUp)
        }
        func empty() -> NSViewController {
            let controller = NSViewController()
            controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
            return controller
        }
        /// Clipboard or Scratchpad, which close themselves, put up as their widgets do.
        func selfClosing(pad: Bool) -> (NSViewController, CheckPopover, NSWindow) {
            var close: () -> Void = {}
            let controller: NSViewController = pad ? NotchScratchpadPopoverViewController(defaultsKey: padKey) : NotchClipboardPopoverViewController(
                entries: [], plainTextMode: false, isPaused: false, persistPinned: false, ignoredBundleIDsProvider: { [] },
                onSelect: { _, _ in }, onCopyString: { _ in }, onTogglePin: { _ in }, onTogglePlainText: { _ in },
                onTogglePause: { _ in }, onTogglePersistPinned: { _ in }, onToggleIgnoredBundleID: { _ in },
                onClearUnpinned: {}, onClearAll: {}, onRequestClose: { close() })
            let (popover, popUp) = register(controller)
            close = { popover.close() }
            (controller as? NotchScratchpadPopoverViewController)?.hostPopover = popover
            controller.viewWillAppear()
            controller.viewDidAppear()
            return (controller, popover, popUp)
        }
        // The pointer is nowhere near, which is when the notch would be in a hurry to close.
        panel.pointerLocation = { NSPoint(x: -50000, y: -50000) }

        // The forecast takes no keyboard. Escape closes it, then the notch.
        do {
            var stub = WeatherEnvironment()
            var keyboardTaken = 0
            var shown: [NSWindow] = []
            stub.load = { url, done in
                done(Data((url.host == "api.open-meteo.com" ? #"{"current":{"temperature_2m":18}}"#
                           : #"{"results":[{"name":"Hamilton","latitude":1,"longitude":2}]}"#).utf8))
                return {}
            }
            stub.access = { _ in .denied }
            stub.canType = { _ in true }
            stub.takeKeyboard = { _ in keyboardTaken += 1 }
            stub.makePopover = { CheckPopover() }
            stub.present = { popover, _ in
                let popUp = host(popover.contentViewController!)
                shown.append(popUp)
                (popover as! CheckPopover).onClose = { finish(popUp) }
            }
            OpenMeteoWeatherBarItem.environment = stub
            let item = OpenMeteoWeatherBarItem(identifier: .init("check.weather.forecast.escape"), city: "Hamilton",
                                               store: StudioStore(directory: directory))
            let anchor = window()
            anchor.contentView!.addSubview(item.view)
            for elsewhere in [false, true] {
                openNotch()
                item.callActions(for: .singleTap)
                precondition(item.forecastView != nil && keyboardTaken == 0 && !OpenMeteoWeatherBarItem.isEnteringCity)
                precondition(!(shown.last!.firstResponder is NSText) && !(shown.last!.firstResponder is NSControl), "It takes no focus")
                if elsewhere { escapeElsewhere() } else { escape(shown.last!) }
                precondition(item.popover == nil && item.forecastView == nil && panel.isNotchOpen, "First Escape closes only the forecast")
                precondition(panel.scheduledCollapseDeadline.map { $0 - CFAbsoluteTimeGetCurrent() > 1 } == true,
                             "The notch waits for another press")
                if elsewhere { escapeElsewhere(repeating: true) }
                precondition(panel.isNotchOpen, "A held key is one press")
                if elsewhere { escapeElsewhere() } else { escape(panel) }
                precondition(!panel.isNotchOpen, "Then the notch")
            }
            openNotch()
            item.callActions(for: .singleTap)
            item.forecastView!.cancelOperation(nil)
            precondition(item.popover == nil && item.forecastView == nil && panel.isNotchOpen)
        }

        // Every kind of pop-up: one Escape for it, the next for the notch, wherever the key goes.
        do {
            var seen = Set<String>()
            let pads = [NotchScratchpadBarItem.padDefaultsKey(for: 0)]
            let text = pads.map { defaults.object(forKey: $0) }
            defer { for (key, value) in zip(pads, text) { defaults.set(value, forKey: key) } }
            let names = ["app-mixer-typical", "audio-typical", "battery-typical", "now-playing-typical", "meeting-typical", "keep-awake-off",
                         "cpu-guard-typical", "recent-typical", "clipboard-typical", "scratchpad-empty", "color-typical", "convert-empty",
                         "mirror-starting", "shelf-text", "weather-empty", "weather-forecast"]
            for sample in NotchPopoverChecks.samples() where names.contains(sample.name) {
                for route in ["the notch's window", "the pop-up's window", "another app"] {
                    openNotch()
                    // A sample's own buttons do nothing, so the two that close themselves are made to work.
                    let controller: NSViewController, popover: CheckPopover, popUp: NSWindow
                    if ["clipboard-typical", "scratchpad-empty"].contains(sample.name) {
                        (controller, popover, popUp) = selfClosing(pad: sample.name == "scratchpad-empty")
                    } else {
                        controller = sample.make()
                        (popover, popUp) = register(controller)
                    }
                    // Typing in a pop-up is checked below.
                    popUp.makeFirstResponder(nil)
                    func press() {
                        switch route {
                        case "another app": escapeElsewhere()
                        case "the pop-up's window" where popover.isShown: escape(popUp)
                        default: escape(panel)
                        }
                    }
                    press()
                    precondition(!popover.isShown && panel.isNotchOpen, "\(sample.name), \(route): first Escape closes only the pop-up")
                    press()
                    precondition(!panel.isNotchOpen, "\(sample.name), \(route): then the notch")
                    controller.viewWillDisappear()
                }
                seen.insert(sample.name)
            }
            precondition(seen.count == names.count, "Missing: \(Set(names).subtracting(seen))")
        }

        // Clipboard and Scratchpad close themselves while being typed in, and the notch still
        // waits, whether it hears the key first or their own monitor does.
        for (pad, unheard) in [(false, false), (false, true), (true, false), (true, true)] {
            openNotch()
            let (controller, popover, popUp) = selfClosing(pad: pad)
            let field: NSView? = pad ? find(NSTextView.self, in: controller.view, where: \.isEditable) : find(NSSearchField.self, in: controller.view)
            precondition(popUp.makeFirstResponder(field!))
            // Without the notch's monitors, only the pop-up's own hears the key.
            if unheard { panel.removeAllMonitors() }
            escape(popUp)
            let name = "\(pad ? "Scratchpad" : "Clipboard")\(unheard ? ", its own monitor first" : "")"
            precondition(!popover.isShown && panel.isNotchOpen, name)
            precondition(panel.scheduledCollapseDeadline.map { $0 - CFAbsoluteTimeGetCurrent() > 1 } == true, "\(name): the notch waits")
            controller.viewWillDisappear()
            escapeElsewhere()
            precondition(!panel.isNotchOpen)
        }

        // What is open inside a pop-up goes first: typed text, a list, a new name.
        for elsewhere in [false, true] {
            openNotch()
            let convert = QuickConvertPopoverViewController()
            let (popover, popUp) = register(convert)
            convert.hostPopover = popover
            let field = find(NSSearchField.self, in: convert.view)!
            field.stringValue = "72F to C"
            func press(_ window: NSWindow) {
                if elsewhere { return escapeElsewhere() }
                precondition(popUp.makeFirstResponder(field) || !popover.isShown)
                escape(window, typing: true)
            }
            press(popUp)
            precondition(field.stringValue.isEmpty && popover.isShown && panel.isNotchOpen, "First Escape clears what was typed")
            press(popUp)
            precondition(!popover.isShown && panel.isNotchOpen, "Then the pop-up")
            if elsewhere { escapeElsewhere() } else { escape(panel) }
            precondition(!panel.isNotchOpen)
        }
        do {
            openNotch()
            let shelf = NotchShelfQuickLookPopoverVC(item: .file(id: UUID(), url: file, icon: NSImage(named: NSImage.applicationIconName)!, displayName: "Notes.txt"),
                                                     initialMode: .rename, onCopy: {}, onAirDrop: {}, onRemove: {}, onDismiss: {})
            let (popover, popUp) = register(shelf)
            shelf.viewWillAppear()
            shelf.viewDidAppear()
            let field = find(FirstMouseTextField.self, in: shelf.view) { !$0.isHidden }
                ?? { preconditionFailure("The shelf did not start renaming") }()
            escapeElsewhere()
            precondition(field.isHidden && popover.isShown && panel.isNotchOpen, "First Escape ends the rename")
            escapeElsewhere()
            precondition(!popover.isShown && panel.isNotchOpen)
            escapeElsewhere()
            precondition(!panel.isNotchOpen)
            finish(popUp)
        }

        // What keeps Escape to itself: an approval, a menu, the color sampler.
        do {
            openNotch()
            let (popover, popUp) = register(empty())
            NotchApprovalHold.begin()
            escape(popUp)
            escapeElsewhere()
            NotchApprovalHold.end()
            precondition(popover.isShown && panel.isNotchOpen, "Nothing during an approval")

            NotchColorPickerBarItem.isSamplingScreen = true
            escape(popUp)
            escapeElsewhere()
            NotchColorPickerBarItem.isSamplingScreen = false
            precondition(popover.isShown && panel.isNotchOpen, "The sampler's key")

            var tracked = false
            let timer = Timer(timeInterval: 0.01, repeats: false) { _ in
                escapeElsewhere()
                tracked = true
            }
            RunLoop.current.add(timer, forMode: .eventTracking)
            for _ in 0..<100 where !tracked { _ = RunLoop.current.run(mode: .eventTracking, before: Date().addingTimeInterval(0.02)) }
            precondition(tracked && popover.isShown && panel.isNotchOpen, "A menu closes itself first")
            popover.close()
        }

        // Studio holding the notch open, and a pinned notch.
        do {
            openNotch()
            panel.setStudioKeepOpen(true)
            let (popover, popUp) = register(empty())
            escape(popUp)
            precondition(!popover.isShown && panel.isNotchOpen, "A pop-up may close")
            escape(panel)
            escapeElsewhere()
            precondition(panel.isNotchOpen, "The notch stays while Studio holds it")
            panel.setStudioKeepOpen(false)

            openNotch()
            panel.perform(Selector(("handleTogglePinNotification")))
            precondition(panel.isPinned)
            let (pinned, pinnedPopUp) = register(empty())
            escape(pinnedPopUp)
            precondition(!pinned.isShown && panel.isNotchOpen)
            escape(panel)
            precondition(!panel.isNotchOpen, "A pinned notch still closes on Escape, as before")
            panel.perform(Selector(("handleTogglePinNotification")))
            panel.collapseNotch(animated: false)
            precondition(!panel.isPinned)
        }

        // A pop-up that never registered hangs from the notch all the same.
        do {
            openNotch()
            let child = window()
            child.alphaValue = 0
            panel.addChildWindow(child, ordered: .above)
            escape(panel)
            precondition(!child.isVisible && panel.isNotchOpen, "First Escape closes it")
            escape(panel)
            precondition(!panel.isNotchOpen)
            panel.removeChildWindow(child)
        }

        // Clipboard closes itself once its search field is being typed in.
        do {
            openNotch()
            var closes = 0
            let clipboard = NotchClipboardPopoverViewController(
                entries: [], plainTextMode: false, isPaused: false, persistPinned: false, ignoredBundleIDsProvider: { [] },
                onSelect: { _, _ in }, onCopyString: { _ in }, onTogglePin: { _ in }, onTogglePlainText: { _ in },
                onTogglePause: { _ in }, onTogglePersistPinned: { _ in }, onToggleIgnoredBundleID: { _ in },
                onClearUnpinned: {}, onClearAll: {}, onRequestClose: { closes += 1 })
            let popUp = host(clipboard)
            precondition(popUp.makeFirstResponder(find(NSSearchField.self, in: clipboard.view)!))
            escape(popUp)
            precondition(closes == 1 && panel.isNotchOpen, "\(closes) \(panel.isNotchOpen)")
            // Without its own monitor, what's left is the notch's decision when nothing is being typed in.
            clipboard.viewWillDisappear()
            popUp.makeFirstResponder(nil)
            escape(popUp)
            precondition(!panel.isNotchOpen, "Not typing: the notch still takes Escape")
            finish(popUp)
        }

        // Scratchpad.
        do {
            final class Spy: NSPopover {
                var closes = 0
                override func performClose(_: Any?) { closes += 1 }
            }
            openNotch()
            let spy = Spy()
            defaults.set(0, forKey: NotchScratchpadBarItem.activePadDefaultsKey)
            let scratchpad = NotchScratchpadPopoverViewController(defaultsKey: padKey)
            scratchpad.hostPopover = spy
            let popUp = host(scratchpad)
            precondition(popUp.makeFirstResponder(find(NSTextView.self, in: scratchpad.view, where: \.isEditable)!))
            escape(popUp)
            precondition(spy.closes == 1 && panel.isNotchOpen)
            finish(popUp)
        }

        // Renaming on the shelf: Escape gives up the new name, and the next one is never stuck.
        do {
            openNotch()
            let shelf = NotchShelfQuickLookPopoverVC(item: .file(id: UUID(), url: file, icon: NSImage(named: NSImage.applicationIconName)!, displayName: "Notes.txt"),
                                                     initialMode: .rename, onCopy: {}, onAirDrop: {}, onRemove: {}, onDismiss: {})
            let popUp = host(shelf)
            let field = find(FirstMouseTextField.self, in: shelf.view) { !$0.isHidden }
                ?? { preconditionFailure("The shelf did not start renaming") }()
            precondition(popUp.makeFirstResponder(field))
            escape(popUp, typing: true)
            precondition(field.isHidden && panel.isNotchOpen, "First Escape ends the rename")
            escape(popUp)
            precondition(!panel.isNotchOpen, "The next one is not swallowed by the hidden field")
            finish(popUp)
        }

        print("PASS: Escape closes one thing at a time, for every kind of pop-up and from another app: typed text, a list or a rename, then the pop-up, then the notch; approvals, menus, the color sampler, Studio and a pinned notch behave.")
    }

    static func runWeatherCityChecks() {
        _ = NSApplication.shared
        let directory = temporaryDirectory("weather-selftest")
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = OpenMeteoWeatherBarItem.environment
        defer { OpenMeteoWeatherBarItem.environment = original }

        var access = WeatherLocationAccess.notAsked
        var permissionAsked = 0, located = 0, settingsOpened = 0, brimOpened = 0
        var requested: [URL] = []
        var canType = true
        weak var subject: OpenMeteoWeatherBarItem?
        func asked(_ url: URL, _ name: String) -> String {
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value ?? ""
        }
        func found(_ places: [(String, String, String, Double)]) -> Data {
            let results = places.map { ["name": $0.0, "admin1": $0.1, "country": $0.2, "latitude": $0.3, "longitude": 10.0] as [String: Any] }
            return try! JSONSerialization.data(withJSONObject: ["results": results])
        }
        // Canada comes first, as it does from the real service.
        let hamiltons = [("Hamilton", "Ontario", "Canada", 43.25), ("Hamilton", "Waikato Region", "New Zealand", -37.78),
                         ("Hamilton", "Ohio", "United States", 39.4), ("Hamilton", "Alabama", "United States", 34.14),
                         ("Hamilton", "Montana", "United States", 46.25)]
        /// Suggestion requests wait here until a check answers them.
        var waiting: [(url: URL, answer: (Data?) -> Void)] = []
        var cancelled: [URL] = []
        var stub = WeatherEnvironment()
        stub.load = { url, done in
            requested.append(url)
            let text = asked(url, "name")
            if url.host != "geocoding-api.open-meteo.com" { done(Data(#"{"current":{"temperature_2m":18.2,"weather_code":1}}"#.utf8)) }
            else if asked(url, "count") == "5" { waiting.append((url, done)) }
            else if text == "Offline" { done(nil) }
            else if text == "Nowhere" { done(Data("{}".utf8)) }
            else if text.lowercased() == "hamilton" { done(found(hamiltons)) }
            else if text == "Hamilton, New Zealand" { done(found([hamiltons[1]])) }
            else { done(found([("Auckland", "Auckland", "New Zealand", -36.8)])) }
            return { cancelled.append(url) }
        }
        final class Pause {
            let delay: TimeInterval
            let work: () -> Void
            var cancelled = false
            init(_ delay: TimeInterval, _ work: @escaping () -> Void) { self.delay = delay; self.work = work }
        }
        var pauses: [Pause] = []
        stub.after = { delay, work in
            let pause = Pause(delay, work)
            pauses.append(pause)
            return { pause.cancelled = true }
        }
        stub.access = { _ in access }
        stub.askForAccess = { _ in permissionAsked += 1 }
        stub.locate = { _ in located += 1 }
        stub.openLocationSettings = { settingsOpened += 1 }
        stub.openBrim = { brimOpened += 1 }
        stub.placeName = { _, done in done(nil); return {} }
        stub.canType = { _ in canType }
        stub.takeKeyboard = { _ in }
        // No popover window is ever put on screen.
        stub.present = { _, _ in }
        stub.dismiss = { popover in subject?.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: popover)) }
        OpenMeteoWeatherBarItem.environment = stub

        let store = StudioStore(directory: directory)
        let layout: [[String: Any]] = [["type": "weather"], ["type": "group", "title": "Away", "items": [["type": "weather", "city": "Nelson"]]]]
        let workspace: [String: Any] = ["version": 1, "profiles": ["default": ["id": "default", "name": "Default", "items": layout]]]
        try! JSONSerialization.data(withJSONObject: workspace).write(to: store.file)
        func reopened() -> StudioStore { StudioStore(directory: directory) }
        func cities(_ items: [[String: Any]]) -> [String] {
            items.flatMap { $0["type"] as? String == "weather" ? [$0["city"] as? String ?? ""] : cities($0["items"] as? [[String: Any]] ?? []) }
        }
        func savedCities() -> [String] { cities((reopened().workspace["profiles"] as! [String: [String: Any]])["default"]!["items"] as! [[String: Any]]) }

        let live = StudioStore(directory: directory)
        let definitions = live.selectedItems(bundle: nil)!
        precondition(definitions[0].studioId == "weather:default:0", "A weather widget knows which saved entry it is")
        guard case let .group(children) = definitions[1].type else { preconditionFailure("Group") }
        precondition(children[0].studioId == "weather:default:1")

        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 200, height: 60), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        func make(city: String? = nil, slot: String = "weather:default:0") -> OpenMeteoWeatherBarItem {
            let item = OpenMeteoWeatherBarItem(identifier: .init("check.weather.\(UUID().uuidString)"), city: city, slot: slot, store: live)
            window.contentView!.addSubview(item.view)
            subject = item
            return item
        }
        func pressReturn(_ item: OpenMeteoWeatherBarItem, _ city: String) {
            let content = item.cityView!
            content.field.stringValue = city
            precondition(content.control(content.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))))
        }
        func render(_ item: OpenMeteoWeatherBarItem, _ name: String) {
            guard let path = ProcessInfo.processInfo.environment["BRIM_WEATHER_RENDER"], let view = item.cityView?.view else { return }
            let size = item.cityView!.preferredContentSize
            let back = NSView(frame: NSRect(origin: .zero, size: size))
            back.appearance = NSAppearance(named: .darkAqua)
            back.wantsLayer = true
            back.layer?.backgroundColor = NSColor(white: 0.13, alpha: 1).cgColor
            view.frame = back.bounds
            back.addSubview(view)
            let host = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
            host.isReleasedWhenClosed = false
            host.contentView = back
            back.layoutSubtreeIfNeeded()
            let bitmap = back.bitmapImageRepForCachingDisplay(in: back.bounds)!
            back.cacheDisplay(in: back.bounds, to: bitmap)
            try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent("weather-\(name).png"))
            view.removeFromSuperview()
        }

        // No city and nothing allowed yet: a click opens the field, and nothing asks for the location by itself.
        do {
            let item = make()
            precondition(item.title == "Set city" && permissionAsked == 0 && located == 0 && requested.isEmpty)
            item.callActions(for: .singleTap)
            precondition(item.popover != nil && item.cityView!.field.stringValue.isEmpty && item.cityView!.locationButton.title == "Use My Location")
            precondition(OpenMeteoWeatherBarItem.isEnteringCity, "The layout stays put while typing")
            precondition(item.cityView!.field.accessibilityLabel() == "City")
            render(item, "popover")
            pressReturn(item, "Nowhere")
            precondition(item.cityView?.status.stringValue.contains("Couldn’t find “Nowhere”") == true && savedCities() == ["", "Nelson"])
            render(item, "not-found")
            pressReturn(item, "Offline")
            precondition(item.cityView?.status.stringValue.contains("Couldn’t reach") == true && savedCities() == ["", "Nelson"])
            pressReturn(item, "   ")
            precondition(item.cityView?.status.stringValue == "Type a city name.")
            pressReturn(item, " Auckland ")
            precondition(savedCities() == ["Auckland", "Nelson"], "Only that widget's city is saved: \(savedCities())")
            precondition(item.title == "18°C" && item.popover == nil && !OpenMeteoWeatherBarItem.isEnteringCity, "Shows the weather and closes")
            precondition(requested.allSatisfy { ["geocoding-api.open-meteo.com", "api.open-meteo.com"].contains($0.host) })
            item.callActions(for: .longTap)
            precondition(item.cityView?.field.stringValue == "Auckland", "Holding changes it later")
            item.callActions(for: .longTap)
        }

        // A rebuilt bar with an older definition, and the next launch, both use the saved city.
        precondition(make(city: nil).cityQuery == "Auckland")
        precondition(make(city: "Nelson", slot: "weather:default:1").cityQuery == "Nelson")
        precondition(make(city: "Draft", slot: "editor-1").cityQuery == "Draft", "Studio's preview shows its own draft")
        guard case let .weather(interval: _, units: _, api_key: _, icon_type: _, city: relaunched) = reopened().selectedItems(bundle: nil)![0].type else { preconditionFailure("Weather") }
        precondition(relaunched == "Auckland")

        // Studio still holds the layout from before. Saving it must not undo the city.
        do {
            let stale = workspace
            func firstCity(_ data: [String: Any]) -> String { cities((data["profiles"] as! [String: [String: Any]])["default"]!["items"] as! [[String: Any]])[0] }
            precondition(firstCity(live.keepingWeatherCities(in: stale, seen: 0)) == "Auckland")
            precondition(firstCity(live.keepingWeatherCities(in: stale, seen: 1)) == "", "An editor that has seen it may clear it")
            var typed = stale
            typed["profiles"] = ["default": ["items": [["type": "weather", "city": "Dunedin"]]]]
            precondition(firstCity(live.keepingWeatherCities(in: typed, seen: 0)) == "Dunedin", "A city typed in Studio wins")
            let handler = AppSchemeHandler(webRoot: directory, store: live)
            let status = send(handler, "studio?statusOnly=1").json
            precondition(status["nativeRevision"] as? Int == 1 && (status["weatherCities"] as? [[String: Any]])?.first?["city"] as? String == "Auckland",
                         "An open editor is told about it")
            precondition(send(handler, "studio", ["workspace": stale, "nativeRevision": 0]).status == 200)
            precondition(savedCities() == ["Auckland", ""] || savedCities() == ["Auckland", "Nelson"], "\(savedCities())")
        }

        // Suggestions while typing.
        do {
            func type(_ item: OpenMeteoWeatherBarItem, _ text: String) {
                let content = item.cityView!
                content.field.stringValue = text
                content.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: content.field))
            }
            /// The pause in typing ends.
            func pauseEnds() { for pause in pauses where !pause.cancelled { pause.cancelled = true; pause.work() } }
            func press(_ item: OpenMeteoWeatherBarItem, _ command: Selector) -> Bool {
                item.cityView!.control(item.cityView!.field, textView: NSTextView(), doCommandBy: command)
            }
            func latitude() -> String { asked(requested.last { $0.host == "api.open-meteo.com" }!, "latitude") }
            let down = #selector(NSResponder.moveDown(_:)), up = #selector(NSResponder.moveUp(_:))
            let enter = #selector(NSResponder.insertNewline(_:)), escape = #selector(NSResponder.cancelOperation(_:))
            let newZealand = "Hamilton, Waikato Region, New Zealand"
            func open() -> OpenMeteoWeatherBarItem {
                try! live.setWeatherCity("", slot: "weather:default:0")
                let item = make()
                item.callActions(for: .singleTap)
                return item
            }
            waiting = []; pauses = []

            let item = open()
            let content = item.cityView!
            let empty = content.preferredContentSize.height
            type(item, "H")
            precondition(pauses.isEmpty && waiting.isEmpty, "One letter isn't searched for")
            type(item, "Ha")
            type(item, "Ham")
            precondition(pauses.count == 2 && pauses[0].cancelled && !pauses[1].cancelled && pauses[1].delay == 0.25 && waiting.isEmpty,
                         "Nothing is sent until typing pauses")
            pauseEnds()
            precondition(waiting.count == 1 && asked(waiting[0].url, "name") == "Ham" && asked(waiting[0].url, "count") == "5"
                         && asked(waiting[0].url, "language") == "en")
            precondition(content.places.isEmpty && content.preferredContentSize.height == empty, "A slow reply moves nothing")

            // An older reply arriving late.
            type(item, "Hami")
            pauseEnds()
            precondition(cancelled.contains(waiting[0].url), "The older request is cancelled")
            waiting[0].answer(found([("Hammond", "Indiana", "United States", 41.6)]))
            precondition(content.places.isEmpty, "An old reply is not listed")
            waiting[1].answer(found(hamiltons + [hamiltons[1]]))
            waiting[0].answer(found([("Hammond", "Indiana", "United States", 41.6)]))
            precondition(content.rows.map(\.title) == ["Hamilton, Ontario, Canada", newZealand, "Hamilton, Ohio, United States",
                                                      "Hamilton, Alabama, United States", "Hamilton, Montana, United States"],
                         "\(content.rows.map(\.title))")
            precondition(content.rows.allSatisfy { $0.acceptsFirstMouse(for: nil) && $0.accessibilityLabel() == $0.title })
            let full = content.preferredContentSize.height
            precondition(full >= empty + 140, "The pop-up grows with the list: \(empty) to \(full)")
            precondition(!NotchApprovalHold.isActive, "Suggestions leave the notch's own timing alone")
            _ = press(item, down)
            _ = press(item, down)
            render(item, "suggestions")

            // The list shrinking, and a message coming and going.
            type(item, "Hamil")
            precondition(content.places.count == 5 && content.highlighted == nil, "The list stays while the next is on its way")
            pauseEnds()
            waiting[2].answer(found(Array(hamiltons.prefix(2))))
            precondition(content.preferredContentSize.height < full && content.rows.count == 2, "The pop-up shrinks with the list")
            type(item, "H")
            precondition(content.places.isEmpty && content.preferredContentSize.height == empty && !NotchApprovalHold.isActive,
                         "The pop-up returns to its first size: \(content.preferredContentSize.height) of \(empty)")
            content.show("Couldn’t find “Somewhere with a long name”. Check the spelling.")
            precondition(content.preferredContentSize.height > empty)
            content.show("")
            precondition(content.preferredContentSize.height == empty, "A cleared message leaves no gap")

            // Offline and no matches say nothing.
            for reply in [nil, Data("{}".utf8)] {
                type(item, "Hamilton")
                pauseEnds()
                waiting.last!.answer(found(hamiltons))
                type(item, "Hamiltonx")
                pauseEnds()
                waiting.last!.answer(reply)
                precondition(content.places.isEmpty && content.status.isHidden && content.preferredContentSize.height == empty)
            }

            // A long name is cut in the middle and keeps the pop-up's width.
            type(item, "Santa Cruz")
            pauseEnds()
            waiting.last!.answer(found([("Santa Cruz de la Sierra de los Caballeros", "Santa Cruz Department", "Bolivia", -17.8),
                                        ("Santa Cruz", "California", "United States", 36.9)]))
            content.view.layoutSubtreeIfNeeded()
            precondition(content.preferredContentSize.width == NotchPopoverStyle.compactWidth
                         && content.rows.allSatisfy { $0.frame.width <= NotchPopoverStyle.compactWidth - NotchPopoverStyle.contentInset * 2 },
                         "\(content.rows.map(\.frame.width))")
            render(item, "suggestions-long")
            content.closeSuggestions()

            // A short screen lists fewer.
            let screen = NotchPopoverStyle.checksScreen
            NotchPopoverStyle.checksScreen = (NSRect(x: 0, y: 0, width: 800, height: 360), NSRect(x: 0, y: 40, width: 800, height: 300))
            type(item, "Hamilton")
            pauseEnds()
            waiting.last!.answer(found(hamiltons))
            precondition((1..<5).contains(content.rows.count) && content.preferredContentSize.height <= NotchPopoverStyle.maxPopoverHeight,
                         "\(content.rows.count) rows, \(content.preferredContentSize.height) points")
            NotchPopoverStyle.checksScreen = screen
            content.closeSuggestions()

            // Escape closes the list, then the pop-up.
            type(item, "Hamilton")
            pauseEnds()
            waiting.last!.answer(found(hamiltons))
            precondition(press(item, escape) && item.popover != nil && content.places.isEmpty && !NotchApprovalHold.isActive)
            type(item, "Hamilton")
            precondition(press(item, escape) && item.popover == nil, "With no list, Escape closes")
            pauseEnds()
            precondition(!NotchApprovalHold.isActive)

            // The arrow keys and Return.
            let keyed = open()
            precondition(!press(keyed, down) && !press(keyed, up), "With no list the arrows move the cursor")
            type(keyed, "Hamilton")
            pauseEnds()
            waiting.last!.answer(found(hamiltons))
            precondition(press(keyed, down) && keyed.cityView!.highlighted == 0)
            _ = press(keyed, down)
            _ = press(keyed, down)
            precondition(press(keyed, up) && keyed.cityView!.highlighted == 1)
            precondition(press(keyed, enter) && keyed.popover == nil && keyed.title == "18°C")
            precondition(savedCities()[0] == newZealand && latitude() == "-37.78", "\(savedCities()) \(latitude())")
            precondition(!NotchApprovalHold.isActive)

            // The next launch finds that Hamilton, not the first one.
            guard case let .weather(interval: _, units: _, api_key: _, icon_type: _, city: saved) = reopened().selectedItems(bundle: nil)![0].type else { preconditionFailure("Weather") }
            precondition(saved == newZealand)
            _ = OpenMeteoWeatherBarItem(identifier: .init("check.weather.relaunch"), city: saved, store: reopened())
            precondition(latitude() == "-37.78", "Relaunched at \(latitude())")
            _ = make(city: "Hamilton", slot: "editor-plain")
            precondition(latitude() == "43.25", "A plain name is still the service's first answer")
            _ = make(city: "Hamilton, New Zealand", slot: "editor-typed")
            precondition(latitude() == "-37.78", "A city typed with its country still works")
            _ = make(city: "hamilton, ohio, united states", slot: "editor-case")
            precondition(latitude() == "39.4")

            // A click picks; Return with nothing highlighted looks up what was typed.
            let clicked = open()
            type(clicked, "Ham")
            pauseEnds()
            waiting.last!.answer(found(hamiltons))
            clicked.cityView!.rows[2].performClick(nil)
            precondition(clicked.popover == nil && savedCities()[0] == "Hamilton, Ohio, United States" && latitude() == "39.4")
            let typed = open()
            type(typed, "Hamilton")
            pauseEnds()
            waiting.last!.answer(found(hamiltons))
            precondition(press(typed, enter) && savedCities()[0] == "Hamilton" && latitude() == "43.25" && typed.popover == nil)
            precondition(!NotchApprovalHold.isActive)
            try! live.setWeatherCity("Auckland", slot: "weather:default:0")
        }

        // Location refused: the button goes to System Settings.
        do {
            access = .denied
            let item = make(slot: "editor-denied")
            item.callActions(for: .singleTap)
            precondition(item.cityView!.locationButton.title == "Open Location Settings")
            render(item, "denied")
            item.cityView!.locationButton.performClick(nil)
            precondition(settingsOpened == 1 && item.popover == nil && permissionAsked == 0)
        }

        // Not asked yet: ask, hold the notch open, then drop the typed city and follow the Mac.
        do {
            access = .notAsked
            let item = make(slot: "weather:default:0")
            item.callActions(for: .longTap)
            item.cityView!.locationButton.performClick(nil)
            precondition(permissionAsked == 1 && NotchApprovalHold.isActive && item.cityView?.status.stringValue == "Waiting for permission…")
            access = .allowed
            item.authorizationChanged()
            precondition(!NotchApprovalHold.isActive && item.cityQuery == nil && located == 1 && savedCities()[0] == "")
            item.useLocation(latitude: -36.8, longitude: 174.7)
            precondition(item.title == "18°C" && item.popover == nil)
        }

        // The Touch Bar has no text field.
        do {
            canType = false
            access = .notAsked
            make(slot: "editor-bar").callActions(for: .singleTap)
            precondition(permissionAsked == 2)
            access = .denied
            make(slot: "editor-bar").callActions(for: .singleTap)
            precondition(settingsOpened == 2)
            make(city: "Auckland", slot: "editor-bar").callActions(for: .singleTap)
            precondition(brimOpened == 1)
            canType = true
        }

        // A widget given another job keeps it on click; holding it still changes the city.
        do {
            let item = make(city: "Auckland", slot: "editor-job")
            var ran = 0
            item.actions.append(ItemAction(trigger: .singleTap) { ran += 1 })
            item.callActions(for: .singleTap)
            precondition(ran == 1 && item.popover == nil)
            item.callActions(for: .longTap)
            precondition(item.popover != nil)
            item.callActions(for: .longTap)
            precondition(item.popover == nil)
        }
        print("PASS: the weather popover sets a city, reports failures, saves only that widget, survives rebuild, relaunch and an open editor's save, and handles each location state.")
    }

    /// The service's answer as it comes with timezone=auto: two whole days, hour by hour, on the
    /// place's own clock. Each hour's temperature is its number counted from the first midnight.
    private static func weatherReply(_ now: Date, offset: Int = 0, temperature: Double = 18.2,
                                     change: (inout [String: Any]) -> Void = { _ in }) -> Data {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(secondsFromGMT: 0)
        let midnight = ((now.timeIntervalSince1970 + Double(offset)) / 86400).rounded(.down) * 86400
        clock.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let hours = (0..<48).map { clock.string(from: Date(timeIntervalSince1970: midnight + Double($0) * 3600)) }
        clock.dateFormat = "yyyy-MM-dd"
        let days = (0..<2).map { clock.string(from: Date(timeIntervalSince1970: midnight + Double($0) * 86400)) }
        var reply: [String: Any] = [
            "utc_offset_seconds": offset,
            "current": ["temperature_2m": temperature, "weather_code": 1],
            "hourly": ["time": hours, "temperature_2m": (0..<48).map { $0 }, "weather_code": (0..<48).map { $0 % 2 == 0 ? 0 : 61 },
                       "precipitation_probability": (0..<48).map { $0 % 2 == 0 ? 0 : 40 }],
            "daily": ["time": days, "temperature_2m_max": [21.4, 24], "temperature_2m_min": [11.6, 13]],
        ]
        change(&reply)
        return try! JSONSerialization.data(withJSONObject: reply)
    }

    /// A December day in Auckland that makes sense: warm after noon, dark before six and after eight.
    private static func aucklandReply(_ now: Date) -> Data {
        let temperatures = [16, 16, 15, 15, 15, 15, 16, 17, 18, 20, 21, 22, 22, 23, 23, 23, 22, 22, 21, 20, 19, 18, 17, 17]
        let codes = [3, 3, 61, 61, 3, 2, 2, 1, 1, 0, 0, 1, 1, 1, 2, 2, 1, 1, 0, 0, 2, 1, 0, 0]
        let rains = [20, 30, 60, 50, 20, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10]
        let daylight = (0..<24).map { (6...20).contains($0) ? 1 : 0 }
        let local = Int(((now.timeIntervalSince1970 + 13 * 3600) / 3600).rounded(.down)) % 24
        return weatherReply(now, offset: 13 * 3600, temperature: Double(temperatures[local])) {
            let times = ($0["hourly"] as! [String: Any])["time"]!
            $0["current"] = ["temperature_2m": temperatures[local], "weather_code": codes[local], "is_day": daylight[local]]
            $0["hourly"] = ["time": times, "temperature_2m": temperatures + temperatures, "weather_code": codes + codes,
                            "precipitation_probability": rains + rains, "is_day": daylight + daylight]
            $0["daily"] = ["time": ($0["daily"] as! [String: Any])["time"]!, "temperature_2m_max": [23, 24], "temperature_2m_min": [15, 16]]
        }
    }

    static func runWeatherForecastChecks() {
        _ = NSApplication.shared
        let directory = temporaryDirectory("forecast-selftest")
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = OpenMeteoWeatherBarItem.environment
        let look = AppSettings.notchLook
        defer {
            OpenMeteoWeatherBarItem.environment = original
            OpenMeteoWeatherBarItem.checksForgetPlace()
            AppSettings.notchLook = look
        }
        // Sunday, 09:15 in Greenwich.
        let sunday = ISO8601DateFormatter().date(from: "2026-12-27T09:15:00Z")!

        // Six columns reach midnight, in steps of as few whole hours as that takes.
        for hour in 0...23 {
            let step = WeatherForecast.step(fromHour: hour)
            precondition((1...4).contains(step) && hour + 6 * step >= 24 && (step == 1 || hour + 6 * (step - 1) < 24), "\(hour): \(step)")
        }
        precondition([0, 5, 6, 11, 12, 17, 18, 23].map(WeatherForecast.step) == [4, 4, 3, 3, 2, 2, 1, 1])

        // The place's own clock, over midnight, ahead of and behind Greenwich and between hours.
        for (offset, expected) in [(13, [23, 24, 25, 26, 27, 28]), (-8, [5, 9, 13, 17, 21, 25]), (0, [12, 15, 18, 21, 24, 27])] {
            let forecast = WeatherForecast(weatherReply(sunday, offset: offset * 3600))!
            let ahead = forecast.ahead(sunday)
            precondition(ahead.map { Int($0.temperature) } == expected, "\(offset): \(ahead.map(\.temperature))")
            precondition(ahead.map { Int($0.time.timeIntervalSince1970 / 3600) % 24 } == expected.map { $0 % 24 })
            precondition(forecast.today(sunday)!.high == 21.4)
        }
        let india = WeatherForecast(weatherReply(sunday, offset: 19800))!
        precondition(india.ahead(sunday).map { Int($0.temperature) } == [16, 18, 20, 22, 24, 26])
        // A reading from yesterday still knows which day it is.
        let stale = WeatherForecast(weatherReply(sunday))!
        precondition(stale.today(sunday.addingTimeInterval(86400))!.high == 24 && stale.today(sunday.addingTimeInterval(3 * 86400)) == nil)

        // 12 or 24 hours, as the Mac is set.
        let three = Date(timeIntervalSince1970: 15 * 3600)
        let american = WeatherForecast.hourLabel(three, locale: Locale(identifier: "en_US"))
        precondition(american.hasPrefix("3") && american.hasSuffix("PM"), american)
        precondition(WeatherForecast.hourLabel(three, locale: Locale(identifier: "en_GB")) == "15")
        precondition(WeatherForecast.hourLabel(three, locale: Locale(identifier: "en_US@hours=h23")) == "15")

        // Whatever else is wrong, the current temperature still stands.
        let broken: [(inout [String: Any]) -> Void] = [
            { $0["hourly"] = nil; $0["daily"] = nil },
            { $0["hourly"] = "none"; $0["daily"] = [1, 2] },
            { $0["hourly"] = ["time": ["soon", NSNull(), 3], "temperature_2m": [1]]; $0["daily"] = ["time": [1], "temperature_2m_max": "hot"] },
            { $0["hourly"] = ["temperature_2m": [1, 2, 3]] },
            { $0["utc_offset_seconds"] = "13" },
            { $0["utc_offset_seconds"] = 1e300 },
            { $0["current"] = ["temperature_2m": 18.2, "weather_code": 1e300] },
        ]
        for (number, change) in broken.enumerated() {
            guard let forecast = WeatherForecast(weatherReply(sunday, change: change)) else { preconditionFailure("\(number)") }
            precondition(forecast.temperature == 18.2 && forecast.ahead(sunday).count <= 6, "\(number)")
            _ = forecast.today(sunday)
        }
        // Holes are left out, hour by hour.
        let holes = WeatherForecast(weatherReply(sunday) {
            $0["hourly"] = ["time": ["2026-12-27T12:00", "2026-12-27T15:00", "2026-12-27T18:00"], "temperature_2m": [NSNull(), 15, 1e9],
                            "weather_code": [NSNull()], "precipitation_probability": ["all of it", 400]]
        })!
        precondition(holes.ahead(sunday).map(\.temperature) == [15] && holes.ahead(sunday)[0].rain == nil && holes.ahead(sunday)[0].code == nil)
        for reply in ["", "[]", "{}", #"{"current":{}}"#, #"{"current":{"temperature_2m":"warm"}}"#, #"{"current":{"temperature_2m":1e9}}"#] {
            precondition(WeatherForecast(Data(reply.utf8)) == nil, reply)
        }

        // The pop-up.
        var now = sunday
        var forecasts: [(url: URL, answer: (Data?) -> Void)] = []
        var lookups: [(CLLocation, (String?) -> Void)] = []
        var keyboardTaken = 0, located = 0
        var access = WeatherLocationAccess.denied
        weak var subject: OpenMeteoWeatherBarItem?
        var stub = WeatherEnvironment()
        stub.load = { url, done in
            if url.host == "api.open-meteo.com" { forecasts.append((url, done)); return {} }
            let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "name" }?.value
            if name == "Offline" { done(nil) }
            else if name == "Nowhere" { done(Data("{}".utf8)) }
            else { done(Data(#"{"results":[{"name":"Auckland","latitude":-36.8,"longitude":174.7}]}"#.utf8)) }
            return {}
        }
        stub.after = { _, _ in {} }
        stub.now = { now }
        stub.locale = { Locale(identifier: "en_US") }
        stub.access = { _ in access }
        stub.locate = { _ in located += 1 }
        stub.placeName = { location, done in lookups.append((location, done)); return {} }
        stub.canType = { _ in true }
        stub.takeKeyboard = { _ in keyboardTaken += 1 }
        stub.present = { _, _ in }
        stub.dismiss = { popover in subject?.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: popover)) }
        OpenMeteoWeatherBarItem.environment = stub
        OpenMeteoWeatherBarItem.checksForgetPlace()

        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 200, height: 60), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        func make(city: String?) -> OpenMeteoWeatherBarItem {
            let item = OpenMeteoWeatherBarItem(identifier: .init("check.forecast.\(UUID().uuidString)"), city: city, store: StudioStore(directory: directory))
            window.contentView!.addSubview(item.view)
            subject = item
            return item
        }
        func click(_ item: OpenMeteoWeatherBarItem) { subject = item; item.callActions(for: .singleTap) }
        func render(_ item: OpenMeteoWeatherBarItem, _ name: String) {
            guard let path = ProcessInfo.processInfo.environment["BRIM_WEATHER_RENDER"], let controller = item.forecastView else { return }
            let size = controller.preferredContentSize
            let back = NSView(frame: NSRect(origin: .zero, size: size))
            back.appearance = NSAppearance(named: .darkAqua)
            back.wantsLayer = true
            back.layer?.backgroundColor = NSColor(white: 0.13, alpha: 1).cgColor
            controller.view.frame = back.bounds
            back.addSubview(controller.view)
            let host = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
            host.isReleasedWhenClosed = false
            host.contentView = back
            back.layoutSubtreeIfNeeded()
            let bitmap = back.bitmapImageRepForCachingDisplay(in: back.bounds)!
            back.cacheDisplay(in: back.bounds, to: bitmap)
            try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent("forecast-\(name).png"))
            controller.view.removeFromSuperview()
        }
        func asked(_ name: String) -> String {
            URLComponents(url: forecasts.last!.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value ?? ""
        }

        for chosen in [NotchLook.dials, .blocks, .classic, .glass] {
            AppSettings.notchLook = chosen.rawValue
            now = sunday
            forecasts = []
            let item = make(city: "Auckland")
            precondition(forecasts.count == 1, "One request, as before")
            precondition(asked("current") == "temperature_2m,weather_code,is_day" && asked("timezone") == "auto" && asked("forecast_days") == "2"
                         && asked("hourly") == "temperature_2m,weather_code,precipitation_probability,is_day"
                         && asked("daily") == "temperature_2m_max,temperature_2m_min")

            // A click before anything has arrived.
            click(item)
            let popUp = item.forecastView!
            precondition(item.popover != nil && item.cityView == nil && popUp.page.place == "Auckland")
            precondition(popUp.status?.stringValue == "Loading…" && popUp.retryButton == nil && popUp.columnViews.isEmpty)
            render(item, "loading-\(chosen.rawValue)")

            // The service can't be reached, then can.
            forecasts.last!.answer(nil)
            precondition(popUp.status?.stringValue == "Couldn’t reach the weather service." && popUp.retryButton?.title == "Try Again")
            render(item, "failure-\(chosen.rawValue)")
            var count = forecasts.count
            popUp.retryButton!.performClick(nil)
            precondition(forecasts.count == count + 1 && popUp.status?.stringValue == "Loading…" && popUp.retryButton == nil)
            forecasts.last!.answer(weatherReply(now))
            precondition(popUp.status == nil && popUp.retryButton == nil && popUp.columnViews.count == 6 && item.title == "18°C")
            precondition(popUp.titleLabel?.stringValue == "Auckland" && popUp.page.now?.temperature == "18°C"
                         && popUp.page.now?.condition == "Mostly Clear" && popUp.page.now?.range == "High 21°  Low 12°")
            precondition(popUp.page.columns.map(\.temperature) == ["12°", "15°", "18°", "21°", "24°", "27°"])
            precondition(popUp.page.columns.map(\.rain) == [nil, "40%", nil, "40%", nil, "40%"])
            precondition(popUp.nowRow?.accessibilityLabel() == "Now 18 degrees Celsius, Mostly Clear, high 21 degrees, low 12 degrees")
            let sentence = popUp.columnViews[1].accessibilityLabel() ?? ""
            precondition(sentence.hasPrefix("3") && sentence.hasSuffix("PM, Rain, 15 degrees Celsius, 40% chance of rain"), sentence)
            precondition(popUp.columnViews.allSatisfy { $0.isAccessibilityElement() && ($0.accessibilityChildren() ?? []).isEmpty })
            popUp.view.layoutSubtreeIfNeeded()
            precondition(popUp.preferredContentSize.width == NotchPopoverStyle.compactWidth && popUp.preferredContentSize.height > 100
                         && popUp.columnViews.allSatisfy { $0.frame.width >= 36 }, "\(popUp.columnViews.map(\.frame))")
            precondition(keyboardTaken == 0 && !OpenMeteoWeatherBarItem.isEnteringCity, "It takes no keyboard")

            // Fresh data is shown as it is; after five minutes a click asks once more.
            click(item)
            precondition(item.popover == nil && item.forecastView == nil)
            count = forecasts.count
            now = sunday.addingTimeInterval(299)
            click(item)
            precondition(forecasts.count == count && item.forecastView?.status == nil)
            click(item)
            now = sunday.addingTimeInterval(300)
            click(item)
            let reopened = item.forecastView!
            precondition(forecasts.count == count + 1 && reopened.status == nil && reopened.page.now?.temperature == "18°C", "The old reading stands meanwhile")
            forecasts.last!.answer(weatherReply(now, temperature: 19))
            precondition(item.forecastView === reopened && reopened.page.now?.temperature == "19°C" && item.title == "19°C", "Updated in place")

            // A later failure keeps what is there and says so.
            click(item)
            now = sunday.addingTimeInterval(1000)
            click(item)
            forecasts.last!.answer(Data("<html>".utf8))
            precondition(item.forecastView?.status?.stringValue == "Couldn’t get the weather." && item.forecastView?.retryButton != nil
                         && item.forecastView?.columnViews.count == 6 && item.title == "19°C")

            // Holding still sets the city, in place of the forecast.
            item.callActions(for: .longTap)
            precondition(item.forecastView == nil && item.cityView?.field.stringValue == "Auckland" && keyboardTaken == 1)
            click(item)
            precondition(item.popover == nil && !OpenMeteoWeatherBarItem.isEnteringCity, "A click closes it, as before")
            keyboardTaken = 0
        }

        // The pop-up has a moon at night; a reading that doesn't say is taken for day.
        for (code, day, night) in [(0, "sun.max.fill", "moon.stars.fill"), (1, "cloud.sun.fill", "cloud.moon.fill"), (2, "cloud.sun.fill", "cloud.moon.fill"),
                                   (3, "cloud.sun.fill", "cloud.moon.fill"), (45, "cloud.fog.fill", "cloud.fog.fill"), (61, "cloud.rain.fill", "cloud.rain.fill"),
                                   (71, "snowflake", "snowflake"), (95, "cloud.bolt.rain.fill", "cloud.bolt.rain.fill")] {
            precondition(OpenMeteoWeatherBarItem.symbolName(forWMOCode: code, night: false) == day
                         && OpenMeteoWeatherBarItem.symbolName(forWMOCode: code, night: true) == night, "\(code)")
            precondition([day, night].allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil }, "\(code)")
        }
        for isDay: Any? in [nil, 1, NSNull(), "0", 2] {
            let forecast = WeatherForecast(weatherReply(sunday) {
                var hourly = $0["hourly"] as! [String: Any]
                hourly["is_day"] = isDay.map { Array(repeating: $0, count: 48) }
                $0["hourly"] = hourly
                $0["current"] = ["temperature_2m": 18.2, "weather_code": 0, "is_day": isDay as Any? ?? NSNull()]
            })!
            precondition(!forecast.isNight && forecast.ahead(sunday).count == 6 && !forecast.ahead(sunday).contains { $0.isNight }, "\(String(describing: isDay))")
        }
        /// Whether the widget, and what the notch draws for it, have this symbol.
        func shows(_ item: OpenMeteoWeatherBarItem, _ name: String) -> Bool {
            let expected = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))!.tiffRepresentation
            return item.image?.tiffRepresentation == expected && item.notchReadout.image === item.image
        }
        // The widget's symbol follows the same rule, and a reading that doesn't say is taken for day.
        for (isDay, expected): (Any?, String) in [(1, "sun.max.fill"), (0, "moon.stars.fill"), (nil, "sun.max.fill"), ("0", "sun.max.fill")] {
            forecasts = []
            let item = make(city: "Auckland")
            forecasts.last!.answer(weatherReply(now) {
                var current: [String: Any] = ["temperature_2m": 18.2, "weather_code": 0]
                current["is_day"] = isDay
                $0["current"] = current
            })
            precondition(shows(item, expected), "\(String(describing: isDay))")
        }
        // Half past two in the afternoon there, then eleven at night.
        let afternoon = ISO8601DateFormatter().date(from: "2026-12-27T01:30:00Z")!
        let lateEvening = ISO8601DateFormatter().date(from: "2026-12-27T10:00:00Z")!
        for (chosen, time, name, current, hours) in [NotchLook.dials, .blocks, .classic, .glass].map({
            ($0, afternoon, $0.rawValue, "cloud.sun.fill",
             ["cloud.sun.fill", "sun.max.fill", "cloud.sun.fill", "moon.stars.fill", "cloud.moon.fill", "cloud.rain.fill"])
        }) + [(NotchLook.dials, lateEvening, "night", "moon.stars.fill",
               ["cloud.moon.fill", "cloud.moon.fill", "cloud.rain.fill", "cloud.rain.fill", "cloud.moon.fill", "cloud.moon.fill"])] {
            AppSettings.notchLook = chosen.rawValue
            now = time
            forecasts = []
            let item = make(city: "Auckland")
            forecasts.last!.answer(aucklandReply(now))
            click(item)
            let page = item.forecastView!.page
            precondition(page.now?.symbol == current && page.columns.map(\.symbol) == hours, "\(name): \(page.now?.symbol ?? "") \(page.columns.map(\.symbol))")
            precondition(shows(item, current), "\(name): the notch has the pop-up's sky")
            render(item, name)
            click(item)
        }
        now = sunday

        // Without a forecast's parts the pop-up shows what there is.
        AppSettings.notchLook = NotchLook.dials.rawValue
        do {
            forecasts = []
            let item = make(city: "Auckland")
            forecasts.last!.answer(Data(#"{"current":{"temperature_2m":18.2}}"#.utf8))
            click(item)
            precondition(item.forecastView?.page.now?.condition == nil && item.forecastView?.page.now?.range == nil
                         && item.forecastView?.columnViews.isEmpty == true && item.forecastView?.status == nil && item.title == "18°C")
            render(item, "current-only")
        }

        // A long name is cut and given in full by the tooltip.
        do {
            forecasts = []
            let long = "Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch, Wales"
            let item = make(city: "Offline")
            click(item)
            precondition(item.forecastView?.status?.stringValue == "Couldn’t reach the weather service." && item.forecastView?.retryButton != nil,
                         "A city that couldn't be looked up is still a place")
            item.forecastView!.show(WeatherForecastPage(place: long, now: .init(symbol: "cloud.rain.fill", temperature: "30°F", condition: "Freezing Rain",
                                                                              range: "High 31°  Low 24°", spoken: "Now"),
                                                        columns: [("10 AM", "28°"), ("11 AM", "29°"), ("12 PM", "31°"), ("1 PM", "31°"), ("2 PM", "30°"), ("3 PM", "28°")]
                                                            .map { .init(time: $0.0, symbol: "cloud.rain.fill", temperature: $0.1, rain: "100%", spoken: "") }))
            item.forecastView!.view.layoutSubtreeIfNeeded()
            let title = item.forecastView!.titleLabel!
            precondition(item.forecastView!.view.fittingSize.width <= NotchPopoverStyle.compactWidth && title.toolTip == long
                         && title.frame.width < title.intrinsicContentSize.width && title.frame.width < NotchPopoverStyle.compactWidth)
            render(item, "long-name")
        }

        // A city the service doesn't know opens the field instead.
        do {
            let item = make(city: "Nowhere")
            click(item)
            precondition(item.forecastView == nil && item.cityView?.status.stringValue == "Couldn’t find “Nowhere”.")
            precondition(item.view.toolTip == "Couldn’t find Nowhere. Click to choose another.")
            click(item)
            precondition(item.popover == nil)
        }

        // This Mac's place is named, and looked up again only after a real move.
        do {
            access = .allowed
            forecasts = []
            lookups = []
            OpenMeteoWeatherBarItem.checksForgetPlace()
            let item = make(city: nil)
            precondition(located == 1)
            click(item)
            precondition(item.forecastView == nil && item.cityView != nil, "Not found yet: the field, as before")
            click(item)
            item.useLocation(latitude: -36.8, longitude: 174.7)
            forecasts.last!.answer(weatherReply(now))
            precondition(item.view.toolTip == "Current Location: 18°C" && lookups.count == 1)
            click(item)
            precondition(item.forecastView?.page.place == "Current Location")
            lookups[0].1("Auckland")
            precondition(item.view.toolTip == "Auckland: 18°C" && item.view.accessibilityLabel() == "Weather in Auckland: 18°C"
                         && item.forecastView?.titleLabel?.stringValue == "Auckland")
            click(item)
            let near = make(city: nil)
            near.useLocation(latitude: -36.81, longitude: 174.7)
            forecasts.last!.answer(weatherReply(now))
            precondition(lookups.count == 1 && near.view.toolTip == "Auckland: 18°C", "About a kilometer is no move")
            near.useLocation(latitude: -37.78, longitude: 175.28)
            forecasts.last!.answer(weatherReply(now))
            precondition(lookups.count == 2 && near.view.toolTip == "Current Location: 18°C", "Never the old town's name")
            lookups[1].1(nil)
            precondition(near.view.toolTip == "Current Location: 18°C")
            near.useLocation(latitude: -37.78, longitude: 175.28)
            precondition(lookups.count == 3, "A lookup that failed is tried again")
        }
        print("PASS: the weather forecast pop-up shows the place, now, the day's range and six hours on the place's clock in all four looks, loads, fails and retries, survives bad data, and names this Mac's place.")
    }

    /// With no city set, a refresh that is due anyway finds this Mac again first.
    static func runWeatherUnitChecks() {
        _ = NSApplication.shared
        // The Temperature picked in Language & Region wins; with none picked, the region decides.
        func mac(_ chosen: String?, _ locale: String) -> Bool { WeatherUnits.macUsesFahrenheit(chosen: chosen, locale: Locale(identifier: locale)) }
        precondition(!mac(nil, "en_NZ") && !mac(nil, "de_DE") && !mac(nil, "en_GB") && mac(nil, "en_US"))
        precondition(mac("Fahrenheit", "en_NZ") && !mac("Celsius", "en_US") && !mac(nil, "en_US@mu=celsius") && mac(nil, "en_NZ@mu=fahrenhe"))

        // Saved widgets decode as they did, the new value and one not yet invented among them.
        func saved(_ units: String?) -> String {
            let item: [String: Any] = units.map { ["type": "weather", "units": $0] } ?? ["type": "weather"]
            let data = try! JSONSerialization.data(withJSONObject: [item])
            guard case let .weather(interval: _, units: read, api_key: _, icon_type: _, city: _)? = data.barItemDefinitions()?.first?.type else {
                preconditionFailure("\(units ?? "none") doesn't decode")
            }
            precondition(StudioStore.shared.validates([item]))
            return read
        }
        precondition(saved(nil) == "metric" && saved("auto") == "auto" && saved("imperial") == "imperial" && saved("kelvin") == "kelvin")

        // The Everyday layout someone new starts on follows the Mac.
        let everyday = try! JSONSerialization.data(withJSONObject: StartingLayout.everyday!.filter { $0["type"] as? String == "weather" })
        guard case let .weather(interval: _, units: starting, api_key: _, icon_type: _, city: _)? = everyday.barItemDefinitions()?.first?.type,
              starting == "auto" else { preconditionFailure("Everyday's Weather must follow the Mac") }

        // The keyed service: "auto" is worked out, everything else is sent and marked as before.
        for fahrenheit in [false, true] {
            func keyed(_ units: String) -> String { let scale = WeatherBarItem.scale(for: units) { fahrenheit }; return "\(scale.units) \(scale.symbol)" }
            precondition(keyed("auto") == (fahrenheit ? "imperial °F" : "metric °C"))
            precondition(keyed("metric") == "metric °C" && keyed("imperial") == "imperial °F" && keyed("") == " °F")
        }

        let directory = temporaryDirectory("units-selftest")
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = OpenMeteoWeatherBarItem.environment
        defer { OpenMeteoWeatherBarItem.environment = original; OpenMeteoWeatherBarItem.checksForgetPlace() }
        let sunday = ISO8601DateFormatter().date(from: "2026-12-27T09:15:00Z")!
        var fahrenheit = false
        var asked: [String] = []
        weak var subject: OpenMeteoWeatherBarItem?
        var stub = WeatherEnvironment()
        // Stands in for the service, which answers in the scale it is asked for.
        stub.load = { url, done in
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if url.host == "api.open-meteo.com" {
                let scale = query.first { $0.name == "temperature_unit" }!.value!
                asked.append(scale)
                done(weatherReply(sunday) { $0["current"] = ["temperature_2m": scale == "fahrenheit" ? 64.4 : 18.2, "weather_code": 1, "is_day": 1] })
            } else {
                done(Data(#"{"results":[{"name":"Auckland","latitude":-36.8,"longitude":174.7}]}"#.utf8))
            }
            return {}
        }
        stub.fahrenheit = { fahrenheit }
        stub.after = { _, _ in {} }
        stub.now = { sunday }
        stub.locale = { Locale(identifier: "en_NZ") }
        stub.access = { _ in .denied }
        stub.visible = { true }
        stub.canType = { _ in true }
        stub.takeKeyboard = { _ in }
        stub.present = { _, _ in }
        stub.dismiss = { popover in subject?.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: popover)) }
        OpenMeteoWeatherBarItem.environment = stub
        OpenMeteoWeatherBarItem.checksForgetPlace()
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 200, height: 60), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        func make(_ units: String) -> OpenMeteoWeatherBarItem {
            let item = OpenMeteoWeatherBarItem(identifier: .init("check.units.\(UUID().uuidString)"), city: "Auckland", units: units,
                                               store: StudioStore(directory: directory))
            window.contentView!.addSubview(item.view)
            return item
        }
        func opensNotch() {
            NotificationCenter.default.post(name: BrimActivityGate.didBecomeActiveNotification, object: nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        /// What the notch, VoiceOver and the pop-up say, which must be one scale.
        func shows(_ item: OpenMeteoWeatherBarItem, _ scale: String) -> Bool {
            let reading = scale == "F" ? "64°F" : "18°C", word = scale == "F" ? "Fahrenheit" : "Celsius"
            subject = item
            item.callActions(for: .singleTap)
            let page = item.forecastView!.page
            let columns = page.columns.map(\.spoken).joined()
            item.callActions(for: .singleTap)
            guard case let .value(onNotch) = item.notchReadout.kind else { return false }
            return item.title == reading && onNotch == reading
                && item.view.accessibilityLabel() == "Weather in Auckland: \(reading)" && item.view.toolTip == "Auckland: \(reading)"
                && page.now?.temperature == reading && page.now?.spoken.contains("degrees \(word)") == true
                && columns.contains(word) && !columns.contains(word == "Celsius" ? "Fahrenheit" : "Celsius")
        }

        // Every saved value, on both kinds of Mac.
        for setting in [false, true] {
            fahrenheit = setting
            for (units, expected) in [("auto", setting), ("metric", false), ("imperial", true), ("", false), (" Imperial ", true), ("kelvin", false)] {
                asked = []
                let item = make(units)
                precondition(asked == [expected ? "fahrenheit" : "celsius"], "\(units), Fahrenheit Mac \(setting): \(asked)")
                precondition(shows(item, expected ? "F" : "C"), "\(units), Fahrenheit Mac \(setting): \(item.title)")
            }
        }

        // The setting changes under a widget that follows it, and under ones that don't.
        fahrenheit = false
        let following = make("auto"), celsius = make("metric"), chosen = make("imperial")
        asked = []
        opensNotch()
        precondition(asked.isEmpty, "A fresh reading is not asked for again: \(asked)")
        fahrenheit = true
        precondition(following.title == "18°C" && following.view.accessibilityLabel() == "Weather in Auckland: 18°C", "Until then, the reading keeps its own scale")
        opensNotch()
        precondition(asked == ["fahrenheit"] && following.title == "64°F" && shows(following, "F"), "\(asked) \(following.title)")
        precondition(celsius.title == "18°C" && chosen.title == "64°F")
        // Showing the pop-up picks it up too.
        fahrenheit = false
        asked = []
        precondition(shows(following, "C") && asked == ["celsius"], "\(asked)")
        precondition(shows(celsius, "C") && shows(chosen, "F") && asked == ["celsius"], "\(asked)")
        fahrenheit = true
        asked = []
        following.timerFired()
        precondition(asked == ["fahrenheit"] && following.title == "64°F")
        print("PASS: Weather follows the Mac's temperature setting until a scale is chosen; saved widgets read as they did.")
    }

    static func runWeatherFollowChecks() {
        _ = NSApplication.shared
        let directory = temporaryDirectory("follow-selftest")
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = OpenMeteoWeatherBarItem.environment
        defer {
            OpenMeteoWeatherBarItem.environment = original
            OpenMeteoWeatherBarItem.checksForgetPlace()
        }
        let auckland = CLLocation(latitude: -36.85, longitude: 174.76), nextStreet = CLLocation(latitude: -36.86, longitude: 174.76)
        let hamilton = CLLocation(latitude: -37.78, longitude: 175.28), wellington = CLLocation(latitude: -41.29, longitude: 174.78)
        let dunedin = CLLocation(latitude: -45.87, longitude: 170.50)
        var now = Date(timeIntervalSince1970: 1_798_300_000)
        var visible = true
        var access = WeatherLocationAccess.allowed
        var asked = 0, located = 0
        var requests: [(latitude: Double, answer: (Data?) -> Void)] = []
        var lookups: [(String?) -> Void] = []
        var stub = WeatherEnvironment()
        stub.load = { url, done in
            guard url.host == "api.open-meteo.com" else {
                done(Data(#"{"results":[{"name":"Paris","latitude":48.85,"longitude":2.35}]}"#.utf8))
                return {}
            }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            requests.append((Double(query?.first { $0.name == "latitude" }?.value ?? "")!, done))
            return {}
        }
        stub.after = { _, _ in {} }
        stub.now = { now }
        stub.visible = { visible }
        stub.access = { _ in access }
        stub.askForAccess = { _ in asked += 1 }
        stub.locate = { _ in located += 1 }
        stub.placeName = { _, done in lookups.append(done); return {} }
        stub.canType = { _ in true }
        stub.takeKeyboard = { _ in }
        stub.present = { _, _ in }
        stub.dismiss = { popover in popover.delegate?.popoverDidClose?(Notification(name: NSPopover.didCloseNotification, object: popover)) }
        OpenMeteoWeatherBarItem.environment = stub
        OpenMeteoWeatherBarItem.checksForgetPlace()

        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 200, height: 60), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        func answer(_ index: Int, _ temperature: Double) { requests[index].answer(weatherReply(now, temperature: temperature)) }
        func fix(_ location: CLLocation) { WeatherPlaceRequest.shared.locationManager(CLLocationManager(), didUpdateLocations: [location]) }
        func noFix() { WeatherPlaceRequest.shared.locationManager(CLLocationManager(), didFailWithError: NSError(domain: kCLErrorDomain, code: 0)) }
        /// A widget with no city that has found this Mac in Auckland and shown its weather.
        func follower() -> OpenMeteoWeatherBarItem {
            let item = OpenMeteoWeatherBarItem(identifier: .init("check.follow.\(UUID().uuidString)"), store: StudioStore(directory: directory))
            window.contentView!.addSubview(item.view)
            item.useLocation(latitude: auckland.coordinate.latitude, longitude: auckland.coordinate.longitude)
            answer(requests.count - 1, 18)
            lookups.last?("Auckland")
            precondition(item.view.toolTip == "Auckland: 18°C", item.view.toolTip ?? "")
            (requests, lookups, located) = ([], [], 0)
            return item
        }
        func shows(_ item: OpenMeteoWeatherBarItem, _ text: String) -> Bool {
            let parts = text.components(separatedBy: ": ")
            return item.view.toolTip == text && item.title == parts[1] && item.view.accessibilityLabel() == "Weather in \(text)"
                && item.notchReadout.detail == text
        }

        do {
            let item = follower()
            now += 100
            item.timerFired()
            precondition(located == 0 && requests.map(\.latitude) == [auckland.coordinate.latitude], "A recent fix will do")
            answer(0, 19)

            now += 900
            visible = false
            item.timerFired()
            item.authorizationChanged()
            precondition(located == 0, "Nothing looks for this Mac while the notch is closed")
            (requests, visible) = ([], true)

            item.timerFired()
            precondition(located == 1 && requests.isEmpty && shows(item, "Auckland: 19°C"), "The old reading stays meanwhile")
            item.timerFired()
            precondition(located == 1, "One request at a time")
            fix(nextStreet)
            precondition(requests.map(\.latitude) == [auckland.coordinate.latitude] && lookups.isEmpty, "The next street is no move")
            answer(0, 20)

            // The weather arrives first, then the name.
            now += 900
            item.timerFired()
            fix(hamilton)
            precondition(located == 2 && requests.count == 2 && requests[1].latitude == hamilton.coordinate.latitude && lookups.count == 1)
            answer(1, 21)
            precondition(shows(item, "Auckland: 20°C"), "Never the new weather under the old name")
            lookups[0]("Hamilton")
            precondition(shows(item, "Hamilton: 21°C"), item.view.toolTip ?? "")

            // A click on old data, and this time the name arrives first.
            now += 900
            item.callActions(for: .singleTap)
            let popUp = item.forecastView!
            precondition(located == 3 && requests.count == 2 && popUp.page.place == "Hamilton" && popUp.page.now?.temperature == "21°C"
                         && popUp.status == nil, "The pop-up opens with what there is")
            fix(wellington)
            lookups[1]("Wellington")
            precondition(popUp.page.place == "Hamilton" && shows(item, "Hamilton: 21°C"), "Never the new name on the old weather")
            answer(2, 12)
            precondition(popUp.page.place == "Wellington" && popUp.page.now?.temperature == "12°C" && shows(item, "Wellington: 12°C"))
            item.callActions(for: .singleTap)

            now += 900
            item.timerFired()
            noFix()
            precondition(located == 4 && requests.count == 4 && requests[3].latitude == wellington.coordinate.latitude, "The last known place")
            answer(3, 13)

            // The new place's weather doesn't arrive: the old one stays whole, and the next refresh tries again.
            now += 900
            item.timerFired()
            fix(dunedin)
            lookups[2]("Dunedin")
            requests[4].answer(nil)
            precondition(shows(item, "Wellington: 13°C"))
            now += 300
            item.timerFired()
            precondition(located == 5 && requests[5].latitude == dunedin.coordinate.latitude, "The fix is still good")
            answer(5, 9)
            precondition(shows(item, "Dunedin: 9°C"), item.view.toolTip ?? "")

            for refused in [WeatherLocationAccess.off, .denied, .notAsked] {
                access = refused
                now += 900
                item.timerFired()
                precondition(located == 5 && asked == 0 && requests.last!.latitude == dunedin.coordinate.latitude, "\(refused): never asked")
                answer(requests.count - 1, 9)
            }
            access = .allowed

            // The notch opening on a stale reading.
            now += 900
            NotificationCenter.default.post(name: BrimActivityGate.didBecomeActiveNotification, object: nil)
            precondition(located == 6, "Opening looks again")

            // A city typed while that request is out stays.
            item.callActions(for: .longTap)
            item.cityView!.onSubmit("Paris")
            answer(requests.count - 1, 15)
            precondition(shows(item, "Paris: 15°C") && item.popover == nil, item.view.toolTip ?? "")
            let count = requests.count
            fix(hamilton)
            precondition(requests.count == count && shows(item, "Paris: 15°C"))
            now += 900
            item.timerFired()
            precondition(located == 6 && requests.last!.latitude == 48.85, "A chosen city never moves")
        }

        // Two widgets share one request and one name.
        OpenMeteoWeatherBarItem.checksForgetPlace()
        do {
            let one = follower()
            let two = follower()
            now += 900
            one.timerFired()
            two.timerFired()
            precondition(located == 1, "One lookup for both: \(located)")
            fix(hamilton)
            precondition(requests.map(\.latitude) == [hamilton.coordinate.latitude, hamilton.coordinate.latitude] && lookups.count == 1)
            answer(0, 21)
            answer(1, 21)
            lookups[0]("Hamilton")
            precondition(shows(one, "Hamilton: 21°C") && shows(two, "Hamilton: 21°C"))
        }
        print("PASS: weather with no city follows this Mac on refreshes that are due: moved, not moved, failed, refused, closed, a city chosen meanwhile and two widgets; a place's name and weather change together.")
    }

    static func runWeatherBridgeChecks() {
        let directory = temporaryDirectory("weather-bridge-selftest")
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = OpenMeteoWeatherBarItem.environment
        defer {
            OpenMeteoWeatherBarItem.environment = original
            OpenMeteoWeatherBarItem.checksForgetPlace()
        }
        var access = WeatherLocationAccess.off
        var asked = 0, located = 0, opened = 0, cancelled = 0
        var requested: [URL] = []
        var held: ((Data?) -> Void)?
        var holding = false
        var lookups: [(String?) -> Void] = []
        var stub = WeatherEnvironment()
        stub.load = { url, done in
            requested.append(url)
            if holding { held = done }
            else {
                done(url.absoluteString.contains("name=Offline") ? nil : Data(#"""
                    {"results":[{"name":"Hamilton","admin1":"Waikato Region","country":"New Zealand","latitude":-37.78,"longitude":175.28},
                                {"name":"Hamilton","admin1":"Waikato Region","country":"New Zealand","latitude":-37.78,"longitude":175.28},
                                {"name":"Hamilton","admin1":"Ohio","country":"United States","latitude":39.4,"longitude":-84.5}]}
                    """#.utf8))
            }
            return { cancelled += 1 }
        }
        stub.access = { _ in access }
        stub.askForAccess = { _ in asked += 1 }
        stub.locate = { _ in located += 1 }
        stub.openLocationSettings = { opened += 1 }
        stub.placeName = { _, done in lookups.append(done); return {} }
        OpenMeteoWeatherBarItem.environment = stub
        OpenMeteoWeatherBarItem.checksForgetPlace()
        let handler = AppSchemeHandler(webRoot: directory, store: StudioStore(directory: directory))

        // Places for what has been typed, the same search the notch makes.
        let found = send(handler, "weather-cities?q=%20Ham%20")
        let places = found.json["places"] as? [[String: String]] ?? []
        precondition(found.status == 200 && places.map { $0["title"]! } == ["Hamilton, Waikato Region, New Zealand", "Hamilton, Ohio, United States"]
                     && places[0]["city"] == "Hamilton, Waikato Region, New Zealand", "\(found.json)")
        precondition(requested.count == 1 && requested[0].query == "name=Ham&count=5&language=en", "\(requested)")
        precondition((send(handler, "weather-cities?q=Offline").json["places"] as? [Any])?.isEmpty == true)
        requested = []
        for query in ["", "?q=", "?q=H", "?q=%20%20", "?q=" + String(repeating: "a", count: 81), "?q=Ha%0Am", "?q=Ha%00m"] {
            precondition(send(handler, "weather-cities" + query).status == 400, query)
        }
        precondition(send(handler, "weather-cities?q=Ham", [:]).status == 400 && requested.isEmpty)
        // A page that stopped waiting is not answered.
        holding = true
        let dropped = SchemeTask("weather-cities?q=Ham", nil)
        handler.webView(WKWebView(), start: dropped)
        handler.webView(WKWebView(), stop: dropped)
        held!(nil)
        precondition(dropped.status == 0 && dropped.body.isEmpty && cancelled == 1)

        // Where this Mac is.
        func location(_ post: [String: Any]? = nil) -> [String: Any] { send(handler, "weather-location", post).json }
        for (state, name) in [(WeatherLocationAccess.off, "off"), (.denied, "denied"), (.notAsked, "notAsked"), (.allowed, "allowed")] {
            access = state
            let reply = location()
            precondition(reply["access"] as? String == name && reply["place"] is NSNull, "\(reply)")
        }
        precondition(asked == 0 && located == 0 && lookups.isEmpty, "Looking asks for nothing")
        access = .denied
        precondition(location(["action": "settings"])["access"] as? String == "denied" && opened == 1)
        precondition(location(["action": "use"])["access"] as? String == "denied" && asked == 0, "Off is said at once")
        for body: [String: Any] in [[:], ["action": "find"], ["action": 1]] {
            precondition(send(handler, "weather-location", body).status == 400, "\(body)")
        }

        let manager = CLLocationManager()
        func use() -> SchemeTask {
            let task = SchemeTask("weather-location", ["action": "use"])
            handler.webView(WKWebView(), start: task)
            return task
        }
        access = .notAsked
        let refused = use()
        precondition(asked == 1 && refused.status == 0, "Answers once macOS has been answered")
        WeatherPlaceRequest.shared.locationManagerDidChangeAuthorization(manager)
        precondition(refused.status == 0)
        access = .denied
        WeatherPlaceRequest.shared.locationManagerDidChangeAuthorization(manager)
        precondition(refused.json["access"] as? String == "denied")

        access = .notAsked
        let allowed = use()
        access = .allowed
        WeatherPlaceRequest.shared.locationManagerDidChangeAuthorization(manager)
        precondition(asked == 2 && located == 1 && allowed.status == 0)
        WeatherPlaceRequest.shared.locationManager(manager, didUpdateLocations: [CLLocation(latitude: -36.8, longitude: 174.7)])
        lookups.last!("Auckland")
        precondition(allowed.json["access"] as? String == "allowed" && allowed.json["place"] as? String == "Auckland", "\(allowed.json)")
        precondition(location()["place"] as? String == "Auckland" && use().json["place"] as? String == "Auckland" && located == 1)
        access = .denied
        precondition(location()["place"] is NSNull, "No place once access is off")

        access = .allowed
        OpenMeteoWeatherBarItem.checksForgetPlace()
        let lost = use()
        WeatherPlaceRequest.shared.locationManager(manager, didFailWithError: URLError(.unknown))
        precondition(lost.json["access"] as? String == "allowed" && lost.json["place"] is NSNull)
        print("PASS: /api/weather-cities and /api/weather-location validate their input, search, report each location state, ask once asked to, and drop abandoned requests.")
    }

    private static func runResolveNumericPolicyChecks() {
        let binding=ResolveNumericBinding(version:1,zone:"Shadow",readout:"Exp",panelWidth:600,panelHeight:220,anchorX:0.4,anchorY:0.8,fingerprint:["Dark","Shadow","Light","Global"])
        let dark=["Dark","Shadow","Light","Global"], black=["Black","Dark","Shadow","Global"], highlight=["Shadow","Light","Highlight","Global"]
        precondition(ResolveNumericBinding.pagingDirection(from:dark,to:black,seen:[]) == -1)
        precondition(ResolveNumericBinding.pagingDirection(from:dark,to:highlight,seen:[]) == 1)
        precondition(ResolveNumericBinding.pagingDirection(from:dark,to:dark,seen:[]) == nil)
        precondition(ResolveNumericBinding.pagingDirection(from:dark,to:black,seen:[dark]) == nil,"Repeated rows cannot trigger another click")
        precondition(ResolveNumericBinding.pagingDirection(from:["Dark","Light","Shadow","Global"],to:black,seen:[]) == nil)
        precondition(ResolveNumericBinding.pagingDirection(from:dark,to:black,seen:Array(repeating:highlight,count:6)) == nil)
        precondition(binding.isValid)
        precondition(ResolveNumericBinding.isHDRPaletteLabel("HDR Grade"))
        precondition(ResolveNumericBinding.isHDRPaletteLabel("HDRGrade"))
        precondition(!ResolveNumericBinding.isHDRPaletteLabel("HDR Grade Other"))
        precondition(ResolveNumericBinding.readoutBeforeEditor("Exp 0.00 Sat 1.00") == "Sat")
        precondition(ResolveNumericBinding.readoutBeforeEditor("Sat1.00 Exp0.00") == "Exp")
        precondition(ResolveNumericBinding.editorReadoutMatches("Exp0.00",expected:"Exp"))
        precondition(!ResolveNumericBinding.editorReadoutMatches("Sat1.00",expected:"Exp"),"A changed neighboring readout must not redirect a learned Exp binding to Sat")
        precondition(ResolveNumericBinding.editorReadoutMatches("Exp0.00 Sat1.00",expected:"Sat"))
        precondition(ResolveNumericBinding.namedValue("Sat",in:"Exp0.00 Sat1.00 0.00 0.00 0.22") == 1)
        precondition(ResolveNumericBinding.namedValue("Exp",in:"Sat1.00 Exp0.01 0.00") == 0.01)
        precondition(ResolveNumericBinding.namedValue("Exp",in:"Exp0.00 Exp0.01") == nil)
        precondition(binding.matches(size:CGSize(width:600,height:220),fingerprint:binding.fingerprint))
        precondition(!binding.matches(size:CGSize(width:650,height:220),fingerprint:binding.fingerprint),"Changed HDR geometry must require rebinding")
        precondition(!binding.matches(size:CGSize(width:600,height:220),fingerprint:["Black","Dark","Shadow","Global"]),"Hidden or reordered HDR zones must never receive a click")
        precondition(ResolveNumericBinding.nextValue(current:0,points:12,step:0.01) == 0.01)
        precondition(ResolveNumericBinding.nextValue(current:0,points:-12,step:0.01) == -0.01)
        precondition(ResolveNumericBinding.nextValue(current:0,points:10000,step:0.01) == 0.04,"Numeric batches are capped at four configured steps")
        precondition(ResolveNumericBinding.nextValue(current:0,points:.infinity,step:0.01) == nil)
        precondition(ResolveNumericBinding.nextValue(current:0,points:12,step:0) == nil)
        let invalid=ResolveNumericBinding(version:1,zone:"Whites",readout:"Exp",panelWidth:600,panelHeight:220,anchorX:0.4,anchorY:0.8,fingerprint:["Dark","Shadow","Light","Global"])
        precondition(!invalid.isValid,"User titles must not become fictional HDR parameter aliases")
        let unbound="[{\"type\":\"resolveNumericDial\",\"title\":\"Shadows\",\"step\":0.01}]".data(using:.utf8)!
        precondition((try? JSONDecoder().decode([BarItemDefinition].self,from:unbound))?.count == 1)
        let invalidStep="{\"type\":\"resolveNumericDial\",\"step\":0}".data(using:.utf8)!
        precondition((try? JSONDecoder().decode(ItemType.self,from:invalidStep)) == nil)
        print("PASS: learned HDR binding rejects changed/hidden zones and invalid imports; numeric steps remain finite and capped.")
    }

    private static func runResolveColorAndJogPolicyChecks() {
        let touchBarViews: [NSView] = [ResolveDialView(frame:.zero),ResolveTimelineJogView(frame:.zero)]
        for view in touchBarViews {
            precondition(view.allowedTouchTypes == .direct,"Custom Touch Bar views must accept direct Touch Bar touches")
            let pans=view.gestureRecognizers.compactMap { $0 as? NSPanGestureRecognizer }
            precondition(pans.count==1 && pans[0].allowedTouchTypes == .direct && pans[0].numberOfTouchesRequired==1,
                         "Each Resolve dial/jog view needs exactly one direct-touch pan recognizer")
        }
        let outerColorWheels = (label:"Color Wheels",selected:true)
        let directTabs = [
            (label:"Color Wheels",selected:false),
            (label:"Color Bars",selected:true),
            (label:"Log Wheels",selected:false),
        ]
        precondition(ResolveColorDialStructure.selectedModeTabs(from:directTabs)==["ColorBars"],"Color Bars mode labels are matched in the scoped Primaries container")
        precondition(ResolveColorDialStructure.selectedModeTabs(from:[outerColorWheels]+directTabs)==nil,"An outer selected Color Wheels control must not be mixed into the scoped mode tabs")

        func child(_ role:String,_ label:String,minimum:Double? = nil,maximum:Double? = nil,value:Double? = nil,settable:Bool = false) -> ResolveColorBarSiblingSnapshot {
            ResolveColorBarSiblingSnapshot(role:role,label:label,minimum:minimum,maximum:maximum,value:value,settable:settable)
        }
        func slider(_ value:Double = 0) -> ResolveColorBarSiblingSnapshot {
            child("AXSlider","",minimum:0,maximum:1000,value:value,settable:true)
        }
        var siblings = [child("AXStaticText","Lift"),child("AXButton","Reset")]
        siblings += (0..<4).map { _ in slider() }
        siblings += [child("AXStaticText","0.00 0.00 0.00 0.00 Gamma"),child("AXButton","Reset")]
        siblings += (0..<4).map { _ in slider() }
        siblings += [child("AXStaticText","0.00 0.00 0.00 0.00"),child("AXCheckBox","Pick White Point"),child("AXStaticText","Gain"),child("AXButton","Reset")]
        siblings += (0..<4).map { _ in slider(700) }
        siblings += [child("AXStaticText","1.00 1.00 1.00 1.00 Offset"),child("AXButton","Reset")]
        siblings += (0..<3).map { _ in slider(25) }
        siblings += [child("AXStaticText","25.00 25.00 25.00 Color Boost 0.00")]

        guard let groups=ResolveColorDialStructure.groups(from:siblings) else { fatalError("Actual Color Bars sibling fixture should resolve Lift/Gamma/Gain") }
        let snapshot=ResolveColorBarStructureSnapshot(selectedTabs:["ColorBars"],unrelatedSelectedTabs:["ColorWheels"],primariesGroupCount:1,groups:groups)
        precondition(ResolveColorDialStructure.slider(in:snapshot,parameter:.lift,channel:.y)?.displayValue=="0.00")
        precondition(ResolveColorDialStructure.slider(in:snapshot,parameter:.gamma,channel:.green)?.displayValue=="0.00","Gamma readout must come from the numeric static text before Pick White Point")
        precondition(ResolveColorDialStructure.slider(in:snapshot,parameter:.gain,channel:.blue)?.displayValue=="1.00")

        var fineDial=ResolveColorDialAccumulator()
        precondition(fineDial.advance(points:3,range:1000,sensitivity:.fine)==0)
        precondition(fineDial.advance(points:3,range:1000,sensitivity:.fine)==0)
        precondition(fineDial.advance(points:4,range:1000,sensitivity:.fine)==1,"Fine color input accumulates sub-unit raw movement until one integer slider step")
        var cancellingDial=ResolveColorDialAccumulator()
        precondition(cancellingDial.advance(points:3,range:1000,sensitivity:.fine)==0)
        precondition(cancellingDial.advance(points:-3,range:1000,sensitivity:.fine)==0 && cancellingDial.rawRemainder==0,"Reverse movement cancels sub-step motion")
        let fineAmount=ResolveColorDialSensitivity.fine.rangeFractionPerPoint
        let normalAmount=ResolveColorDialSensitivity.normal.rangeFractionPerPoint
        let coarseAmount=ResolveColorDialSensitivity.coarse.rangeFractionPerPoint
        precondition(fineAmount < normalAmount && normalAmount < coarseAmount,"Color dial sensitivities increase from fine to coarse")
        precondition(ResolveColorDialSensitivity.fine.rangeFractionPerPoint==0.0001 && ResolveColorDialSensitivity.normal.rangeFractionPerPoint==0.0005 && ResolveColorDialSensitivity.coarse.rangeFractionPerPoint==0.001)
        precondition(ResolveColorDialReleasePolicy.shouldWaitForWrite(pendingRawStep:1,writeScheduled:false),"Finger-up must drain the last queued color delta")
        precondition(ResolveColorDialReleasePolicy.shouldWaitForWrite(pendingRawStep:0,writeScheduled:true),"Finger-up must wait for an in-flight color write")
        precondition(!ResolveColorDialReleasePolicy.shouldWaitForWrite(pendingRawStep:0,writeScheduled:false),"An idle release should close immediately")
        precondition(ResolveDialTextLayout.availableWidth(viewWidth:90,leadingX:30)==56 && ResolveDialTextLayout.availableWidth(viewWidth:110,leadingX:30)==76,"Color and numeric readouts must stay within their native view bounds")
        var cappedDial=ResolveColorDialAccumulator()
        precondition(cappedDial.advance(points:1000,range:1000,sensitivity:.coarse)==ResolveColorDialAccumulator.maximumRawStepsPerUpdate)
        precondition(cappedDial.advance(points:0,range:1000,sensitivity:.fine)==0 && cappedDial.rawRemainder==0,"Capped raw increments discard overflow instead of scheduling a retry")
        var missingRange=siblings
        if let firstSlider=missingRange.firstIndex(where:{$0.role=="AXSlider"}) { missingRange[firstSlider]=child("AXSlider","",maximum:1000,value:0,settable:true) }
        precondition(ResolveColorDialStructure.groups(from:missingRange)==nil,"A slider without an accessible minimum must be rejected")
        var ambiguousGamma=siblings
        if let whitePoint=ambiguousGamma.firstIndex(where:{$0.label=="Pick White Point"}) { ambiguousGamma.insert(child("AXStaticText","1 2 3 4"),at:whitePoint) }
        precondition(ResolveColorDialStructure.groups(from:ambiguousGamma)==nil,"Ambiguous Gamma value labels must be rejected")

        var jog=ResolveTimelineJogAccumulator()
        var fineJog=ResolveTimelineJogAccumulator()
        precondition(fineJog.advance(points:5,sensitivity:.fine)==0)
        precondition(fineJog.advance(points:5,sensitivity:.fine)==0)
        precondition(fineJog.advance(points:2.5,sensitivity:.fine)==1,"Fine jog accumulates small movements until one frame")
        let fineJogRate=ResolveTimelineJogSensitivity.fine.framesPerPoint
        precondition(fineJogRate < ResolveTimelineJogSensitivity.normal.framesPerPoint && ResolveTimelineJogSensitivity.normal.framesPerPoint < ResolveTimelineJogSensitivity.coarse.framesPerPoint)
        var cancelledFineJog=ResolveTimelineJogAccumulator()
        precondition(cancelledFineJog.advance(points:5,sensitivity:.fine)==0)
        precondition(cancelledFineJog.advance(points:-5,sensitivity:.fine)==0,"Reverse jog input cancels fractional frame motion")
        precondition(jog.advance(points:2.5,sensitivity:.normal)==0)
        precondition(jog.advance(points:2.5,sensitivity:.normal)==1)
        precondition(jog.advance(points:100,sensitivity:.coarse)==ResolveTimelineJogAccumulator.maximumFramesPerUpdate)
        precondition(jog.advance(points:0,sensitivity:.fine)==0,"Jog overflow is discarded instead of queued")
        precondition(ResolveDragGenerationPolicy.shouldContinue(dragging:true,currentGeneration:4,capturedGeneration:4))
        precondition(!ResolveDragGenerationPolicy.shouldContinue(dragging:false,currentGeneration:5,capturedGeneration:4),"Ending a drag cancels pending frame commands")
        precondition(!ResolveDragGenerationPolicy.shouldContinue(dragging:true,currentGeneration:4,capturedGeneration:4,touchBarEnabled:false),"Disabling the custom Touch Bar cancels queued color and jog operations")
        precondition(ResolveJogInFlightPolicy.shouldRelease(activeGeneration:9,completedGeneration:9))
        precondition(!ResolveJogInFlightPolicy.shouldRelease(activeGeneration:9,completedGeneration:8),"A stale jog completion cannot clear a newer drag's in-flight batch")

        let leaf=ResolveMenuNodeSnapshot(role:"AXMenuItem",title:"Frame Reverse",enabled:true,children:[])
        let step=ResolveMenuNodeSnapshot(role:"AXMenuItem",title:"Step One",enabled:true,children:[ResolveMenuNodeSnapshot(role:"AXMenu",title:"",enabled:true,children:[leaf])])
        let playback=ResolveMenuNodeSnapshot(role:"AXMenuBarItem",title:"Playback",enabled:true,children:[ResolveMenuNodeSnapshot(role:"AXMenu",title:"",enabled:true,children:[step])])
        let menuBar=ResolveMenuNodeSnapshot(role:"AXMenuBar",title:"",enabled:true,children:[playback])
        precondition(ResolveTimelineMenuPath.pressTargets(in:menuBar,titles:["Playback","Step One","Frame Reverse"]).map(\.title)==["Frame Reverse"],"Jog dispatch must AXPress only the enabled leaf, never menu ancestors")

        let fixtureData="""
        [{"type":"resolveColorDial","parameter":"lift","channel":"Y","sensitivity":"fine","width":24},{"type":"resolveTimelineJog","sensitivity":"normal","width":24}]
        """.data(using:.utf8)!
        guard let definitions=fixtureData.barItemDefinitions(),definitions.count==2 else { fatalError("Resolve width fixture should decode") }
        for capacity in [CGFloat(685),CGFloat(1085)] {
            let scale=capacity/StudioLayout.width
            let frames=StudioLayout.frames(definitions,preferredContentWidths:[0:90/scale,1:140/scale])
            precondition(frames[0].width*scale>=90 && frames[1].width*scale>=140,"Resolve widget content floors must hold at Touch Bar capacity \(capacity)")
        }
        print("PASS: Resolve Color Bars uses direct spaced mode tabs and numeric sibling readouts; unsafe grade structures fail closed. Relative jog bounds and leaf-only menu dispatch pass. 90/140 pt native width floors hold at 685/1085 pt capacities.")
    }

    private static func checkApprovedReliabilityFixes() {
        let accents = "Café Māori 日本 \"quoted\""
        precondition(NotchScratchpadPopoverViewController.runOsascript(
            "if (item 1 of inputs) is not (character id {\(accents.unicodeScalars.map { String($0.value) }.joined(separator: ", "))}) then error",
            inputs: [accents]), "Notes sent to other apps must keep accents and quotes")
        precondition(!NotchScratchpadPopoverViewController.runOsascript("error \"no\"", inputs: []), "A failed export must be reported")
        precondition(NotchScratchpadPopoverViewController.notesHTML(from: "a < b\n\nc & d") == "<div>a &lt; b</div><div><br></div><div>c &amp; d</div>")

        // A notes file that can't be written keeps its text.
        let fm = FileManager.default
        let notes = fm.temporaryDirectory.appendingPathComponent("brim-selftest-\(UUID().uuidString).md")
        defer { try? fm.removeItem(at: notes) }
        try! Data("keep me".utf8).write(to: notes)
        try! fm.setAttributes([.posixPermissions: 0o400], ofItemAtPath: notes.path)
        precondition(!NotchScratchpadPopoverViewController.appendTimestampedMarkdown("new", to: notes), "A locked file must report failure")
        precondition((try? String(contentsOf: notes, encoding: .utf8)) == "keep me", "A locked file must keep its text")
        try! fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: notes.path)
        precondition(NotchScratchpadPopoverViewController.appendTimestampedMarkdown("new", to: notes))
        let saved = (try? String(contentsOf: notes, encoding: .utf8)) ?? ""
        precondition(saved.hasPrefix("keep me") && saved.hasSuffix("new\n"), "Appending must keep earlier notes")

        // CPU Guard never says Calm next to something busy, or before it has a fair sample.
        precondition(RunawayVerdict.evaluate(cpuPercents: [(100, false)], interval: 3, systemPercent: 10) == .busyApp(index: 0, sustained: false))
        precondition(RunawayVerdict.evaluate(cpuPercents: [(5, false)], interval: 3, systemPercent: 90) == .busySystem(percent: 90))
        precondition(RunawayVerdict.evaluate(cpuPercents: [(5, false)], interval: 3, systemPercent: 10) == .calm)
        precondition(RunawayVerdict.evaluate(cpuPercents: [], interval: 0, systemPercent: nil) == .checking)
        precondition(RunawayVerdict.evaluate(cpuPercents: [(5, false)], interval: 600, systemPercent: 10) == .checking)

        precondition(TimeTouchBarItem.showsSeconds("HH:mm:ss") && !TimeTouchBarItem.showsSeconds("HH:mm") && !TimeTouchBarItem.showsSeconds("h 'hours'"))
        precondition(NetworkBarItem.byteCounters() != nil, "Network counters must be readable")

        // VoiceOver can press a notch button.
        var presses = 0
        let button = CustomButtonTouchBarItem(identifier: .init("simulator.voiceOverPress"), title: "Press")
        button.actions = [ItemAction(trigger: .singleTap) { presses += 1 }]
        func press(_ view: NSView) -> Bool {
            if view is NSButton { return view.accessibilityPerformPress() }
            return view.subviews.contains(where: press)
        }
        precondition(press(button.view) && presses == 1, "VoiceOver must be able to press a notch button")
    }

    private static func objectReleasesAfterScope<T: AnyObject>(_ create: () -> T) -> Bool {
        weak var reference: T?
        autoreleasepool {
            let object = create()
            reference = object
        }
        return reference == nil
    }

    private static func batteryContextReleasesAfterStop() -> Bool {
        weak var reference: BatteryInfo?
        autoreleasepool {
            let info = BatteryInfo()
            reference = info
            info.start {}
            info.stop()
        }
        return reference == nil
    }

    private static func runLayoutLimitChecks() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:directory) }
        let store = StudioStore(directory:directory)
        let leaf: [String:Any] = ["type":"play","width":1,"studioPosition":0,"background":"#abc"]
        var nested = [leaf]
        for _ in 0..<8 { nested = [["type":"group","items":nested]] }
        precondition(store.validates(nested))
        precondition(!store.validates([["type":"group","items":nested]]))
        let full = Array(repeating:leaf,count:256)
        precondition(store.validates(full))
        precondition(!store.validates([["type":"group","items":full]]))
        precondition(store.validates([["type":"play","width":1085,"studioPosition":1085,"background":"#01234567"]]))
        let autoMonitor: [String:Any] = ["type":"systemMonitor","autoFitContent":true,"width":NSNull()]
        precondition(store.validates([autoMonitor]))
        try! StudioStore.validateLayoutLimits(["version":1,"profiles":["default":["items":[autoMonitor]]]])
        for invalid in [["width":0.5],["width":1086],["studioPosition":-1],["studioPosition":1085.1],
                        ["studioPosition":true],["background":"#xyz"],["background":"fff"],["background":NSNull()]] as [[String:Any]] {
            let item = leaf.merging(invalid) { _, new in new }
            precondition(!store.validates([item]))
            let data = try! JSONSerialization.data(withJSONObject:[item])
            precondition(data.barItemDefinitions() == nil)
        }
        let profiles = Dictionary(uniqueKeysWithValues:(0..<8).map { ($0 == 0 ? "default" : String($0), ["items":full]) })
        var workspace: [String:Any] = ["version":1,"profiles":profiles,"settings":["accent":"#95ead4"]]
        try! StudioStore.validateLayoutLimits(workspace)
        var extra = profiles
        extra["default"]?["legacyItems"] = [leaf]
        workspace["profiles"] = extra
        precondition((try? StudioStore.validateLayoutLimits(workspace)) == nil)
        workspace["profiles"] = ["default":["items":[leaf]]]
        try! FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let original = try! JSONSerialization.data(withJSONObject:workspace)
        try! original.write(to:store.file)
        for key in ["accent","background"] {
            workspace["settings"] = [key:"invalid"]
            precondition((try? store.save(workspace)) == nil)
            precondition((try! Data(contentsOf:store.file)) == original)
        }
        try! JSONSerialization.data(withJSONObject:workspace).write(to:store.file)
        precondition(StudioStore(directory:directory).workspaceLoadError != nil)
        print("PASS: native layout limits, archived totals, colors, coordinates and rejected-save preservation.")
    }

    private static func runFocusDebounceChecks() {
        let debounce = StudioFocusDebouncer()
        var applied: [String] = []
        for app in ["editor", "browser", "native"] {
            debounce.schedule { applied.append(app) }
        }
        precondition(applied.isEmpty)
        RunLoop.current.run(until:Date().addingTimeInterval(0.18))
        precondition(applied == ["native"])
        debounce.schedule { applied.append("stale") }
        debounce.cancel()
        RunLoop.current.run(until:Date().addingTimeInterval(0.15))
        precondition(applied == ["native"])
        print("PASS: a focus burst applies only the last app and explicit cancellation prevents a stale swap.")
    }

    static func runFocusRefreshPolicyChecks() {
        runLayoutLimitChecks()
        runFocusDebounceChecks()
        let flags=GenericKeyPress.eventFlags(for:["option","shift"])
        precondition(flags.contains(.maskAlternate) && flags.contains(.maskShift) && !flags.contains(.maskCommand), "Shortcut modifiers should be combined as simultaneous event flags")
        let controller=TouchBarController.shared
        for title in ["Auto", "Manual"] {
            let userGroup=BarItemDefinition(
                type:.group(items:[]),actions:[],action:.none,legacyLongAction:.none,
                additionalParameters:[.align:.align(.left),.width:.width(64),.title:.title(title),.studioPosition:.studioPosition(200)]
            )
            let neighbor=BarItemDefinition(
                type:.staticButton(title:"Neighbor"),actions:[],action:.none,legacyLongAction:.none,
                additionalParameters:[.align:.align(.left),.width:.width(64),.studioPosition:.studioPosition(300)]
            )
            precondition(!userGroup.isStudioResolvePagePicker, "A user group titled \(title) must not be marked as the generated picker")
            let frames=controller.preciseFrames([userGroup,neighbor])
            precondition(frames[0].minX==200 && frames[0].width==64 && frames[1].minX==300,
                         "A precise layout beginning with a user group titled \(title) must preserve its saved positions")
        }

        let base: [[String: Any]] = [["type": "staticButton", "title": "Default"]]
        let same = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: base, bundleIdentifier: "com.example.one")
        let sameForAnotherApp = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: base, bundleIdentifier: "com.example.two")
        precondition(!StudioFocusRefreshPolicy.shouldRefresh(previous: same, next: sameForAnotherApp),
                     "Focus changes with the same effective default profile should preserve the current bar state")

        let changed = StudioFocusRefreshPolicy.signature(profileIdentifier: "work", items: base, bundleIdentifier: "com.example.one")
        precondition(StudioFocusRefreshPolicy.shouldRefresh(previous: same, next: changed),
                     "Switching to another selected profile should refresh the bar")
        let changedLayout = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: [["type": "staticButton", "title": "Default", "studioPosition": 120]], bundleIdentifier: "com.example.one")
        precondition(StudioFocusRefreshPolicy.shouldRefresh(previous: same, next: changedLayout),
                     "A saved layout change should refresh the bar")

        let matched: [[String: Any]] = [
            ["type": "staticButton", "title": "Common"],
            ["type": "staticButton", "title": "Mail", "matchAppId": "com\\.example\\.mail"]
        ]
        let mail = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: matched, bundleIdentifier: "com.example.mail")
        let editor = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: matched, bundleIdentifier: "com.example.editor")
        let noFrontmostApp = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: matched, bundleIdentifier: nil)
        precondition(StudioFocusRefreshPolicy.shouldRefresh(previous: mail, next: editor),
                     "A matchAppId visibility change should refresh the bar")
        precondition(editor == noFrontmostApp,
                     "App-specific controls should stay hidden when no frontmost app ID is available")
        precondition(!StudioFocusRefreshPolicy.shouldRefresh(previous: mail, next: mail),
                     "An unchanged effective configuration should retain navigation and expanded-slider state")

        let nested: [[String: Any]] = [[
            "type": "group", "title": "Tools", "items": [
                ["type": "staticButton", "title": "Common"],
                ["type": "staticButton", "title": "Mail", "matchAppId": "com\\.example\\.mail"]
            ]
        ]]
        let nestedMail = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: nested, bundleIdentifier: "com.example.mail")
        let nestedEditor = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: nested, bundleIdentifier: "com.example.editor")
        precondition(StudioFocusRefreshPolicy.shouldRefresh(previous: nestedMail, next: nestedEditor),
                     "A nested matchAppId visibility change should refresh an open group submenu")

        let blocked = StudioFocusRefreshPolicy.signature(profileIdentifier: "default", items: base, bundleIdentifier: "com.example.one", blacklisted: true)
        precondition(StudioFocusRefreshPolicy.shouldRefresh(previous: same, next: blocked),
                     "Entering a blacklisted app should refresh so the active bar is dismissed")
        precondition(StudioFocusRefreshPolicy.shouldRefresh(previous: blocked, next: same),
                     "Returning to an allowed app should refresh and restore the active bar")
        print("PASS: focus refresh policy handles identical profiles, profile and layout changes, nested matchAppId visibility, and blacklist transitions.")
    }

    static func runDockAutoResizeChecks() {
        let data = "[{\"type\":\"dock\",\"autoResize\":true,\"width\":200,\"studioPosition\":465},{\"type\":\"staticButton\",\"title\":\"Next\",\"width\":64,\"studioPosition\":700}]".data(using: .utf8)!
        let definitions = data.barItemDefinitions()!
        let natural = StudioLayout.frames(definitions, preferredContentWidths: [0: 164])
        precondition(natural[0].minX == 465 && natural[0].width == 164 && natural[1].minX == 700,
                     "A naturally-sized Dock should keep its saved position and leave the following control in place")

        let shrunk = StudioLayout.frames(definitions, preferredContentWidths: [0: 400])
        precondition(shrunk[0].width == 231 && shrunk[1].minX == 700,
                     "An oversized Dock should shrink to the space before the next control")

        let empty = StudioLayout.frames(definitions, preferredContentWidths: [0: 0])
        precondition(empty[0].width == 0 && empty[1].minX == 700,
                     "An empty auto-sized Dock should collapse instead of using the saved width")

        let tightData = "[{\"type\":\"dock\",\"autoResize\":true,\"width\":200,\"studioPosition\":465},{\"type\":\"staticButton\",\"title\":\"Next\",\"width\":64,\"studioPosition\":469}]".data(using: .utf8)!
        let tightDefinitions = tightData.barItemDefinitions()!
        let noRoom = StudioLayout.frames(tightDefinitions, preferredContentWidths: [0: 164])
        precondition(noRoom[0].width == 0 && noRoom[1].minX == 469,
                     "A Dock with no available space should take zero width without overlapping its neighbor")
        let edgeData = "[{\"type\":\"dock\",\"autoResize\":true,\"width\":200,\"studioPosition\":1000}]".data(using: .utf8)!
        let edgeFrames = StudioLayout.frames(edgeData.barItemDefinitions()!, preferredContentWidths: [0: 164])
        precondition(edgeFrames[0].minX == 1000 && edgeFrames[0].width == 85,
                     "A Dock near the bar edge should retain its saved position and fit the remaining width")

        _ = NSApplication.shared
        let dockItems = [
            DockBarItem(DockItem(bundleIdentifier: "test.dock.one", icon: NSImage(size: NSSize(width: 32, height: 32)))),
            DockBarItem(DockItem(bundleIdentifier: "test.dock.two", icon: NSImage(size: NSSize(width: 32, height: 32))))
        ]
        let dockStack = NSStackView(views: dockItems.compactMap { $0.view })
        dockStack.orientation = .horizontal
        dockStack.spacing = 1
        dockItems.forEach { $0.setDisplayIconSize(32) }
        dockStack.layoutSubtreeIfNeeded()
        precondition(dockStack.fittingSize.width <= 65.01,
                     "Explicit Dock button widths should match the 32-point natural icon stack")
        let shrinkScale = 31 / DockAppSnapshotSource.preferredWidth(appCount: 2)
        dockStack.spacing = shrinkScale
        dockItems.forEach { $0.setDisplayIconSize(32 * shrinkScale) }
        dockStack.layoutSubtreeIfNeeded()
        precondition(dockStack.fittingSize.width <= 31.01,
                     "The actual AppKit Dock stack should fit inside the proportionally-shrunk allocation")

        var currentPreferredWidth: CGFloat = 164
        let positioned = StudioPositionedView(
            views: [NSView(frame: .zero), NSView(frame: .zero)],
            frames: natural,
            frameProvider: { _ in StudioLayout.frames(definitions, preferredContentWidths: [0: currentPreferredWidth]) }
        )
        positioned.frame = NSRect(x: 0, y: 0, width: StudioLayout.width, height: 30)
        let identity = ObjectIdentifier(positioned)
        positioned.layout()
        precondition(positioned.subviews[0].frame.width == 164)
        currentPreferredWidth = 65 // two Dock icons rather than five
        positioned.layout()
        precondition(ObjectIdentifier(positioned) == identity && positioned.subviews[0].frame.width == 65 && positioned.subviews[1].frame.minX == 700,
                     "A changed Dock item count should relayout within the existing positioned view")
        print("PASS: Dock natural width, actual AppKit stack fit at natural and shrunk sizes, neighbor-constrained shrink, empty/no-room cases, and count-change relayout without replacing the positioned view.")
    }

    static func runDockPreviewCacheChecks() {
        _ = NSApplication.shared
        let apps = [
            DockItem(bundleIdentifier: "test.preview.one", name: "One", icon: NSImage(size: NSSize(width: 32, height: 32)), running: true),
            DockItem(bundleIdentifier: "test.preview.two", name: "Two", icon: NSImage(size: NSSize(width: 32, height: 32)), running: false)
        ]
        let cache = DockPreviewSnapshotCache(snapshotProvider: { _, _ in DockAppsSnapshot(applications: apps) })
        let first = cache.response(filterPattern: nil, sinceRevision: nil, persistentIdentifiers: [])
        let firstApps = first["apps"] as? [[String: Any]] ?? []
        let firstRevision = first["revision"] as? String ?? ""
        precondition(first["success"] as? Bool == true && first["unchanged"] as? Bool == false && firstApps.count == 2,
                     "Dock preview should return the deterministic app snapshot")
        precondition((first["preferredWidth"] as? CGFloat) == 65 && (first["iconSize"] as? CGFloat) == 32,
                     "Dock preview width should match two 32-point icons and one 1-point gap")
        precondition(firstApps[0]["bundleId"] as? String == "test.preview.one" && firstApps[0]["name"] as? String == "One" &&
                     firstApps[0]["running"] as? Bool == true && (firstApps[0]["iconData"] as? String)?.hasPrefix("data:image/png;base64,") == true,
                     "Dock preview should expose bundle ID, name, running state, and a PNG data URL")

        let unchanged = cache.response(filterPattern: nil, sinceRevision: firstRevision, persistentIdentifiers: [])
        precondition(unchanged["unchanged"] as? Bool == true && unchanged["apps"] == nil,
                     "An unchanged Dock preview revision should avoid retransmitting icon data")
        let changed = cache.response(filterPattern: "Two", sinceRevision: firstRevision, persistentIdentifiers: [])
        precondition(changed["unchanged"] as? Bool == false && (changed["revision"] as? String) != firstRevision,
                     "A Dock filter change should create a fresh preview revision")
        print("PASS: Dock preview snapshot fields, PNG icon data, natural width, revision updates, and unchanged-response caching.")
    }

    static func runStudioContentWidthChecks() {
        _ = NSApplication.shared
        let scale: CGFloat = 760 / StudioLayout.width
        let compactDate = TimeTouchBarItem(identifier:.init("test.studio.compact-date"),formatTemplate:"MMM d",locale:"en_US")
        compactDate.title = "Sep 30"
        let shortDateWidth = compactDate.studioNaturalContentWidth
        compactDate.title = "Wed Sep 30"
        let wideDateWidth = compactDate.studioNaturalContentWidth
        let compactMonitor = CustomButtonTouchBarItem(identifier:.init("test.studio.compact-monitor"),title:"100% · 100% · 100% · 130°C")
        compactMonitor.image = StudioControlStyle.image("systemMonitor",fallback:NSImage(size:NSSize(width:20,height:20)))
        let compactMonitorWidth = compactMonitor.studioNaturalContentWidth
        let compactDateTextWidth = compactDate.attributedTitle.size().width
        let compactMonitorTextWidth = compactMonitor.attributedTitle.size().width
        let compactMonitorImageWidth = compactMonitor.image?.size.width ?? 0
        precondition(shortDateWidth <= 80, "A short abbreviated Date label should fit its compact native intrinsic width")
        precondition(wideDateWidth <= 100, "An abbreviated weekday and month Date label should fit its native intrinsic width")
        precondition(compactMonitorWidth <= 270, "The worst-case four-reading System Monitor should fit its native intrinsic width")
        let configuredMonitorData = #"[{"type":"systemMonitor","metrics":["cpu"],"width":376,"autoFitContent":true,"studioId":"monitor-studio-id","studioPreviewSignature":"a1b2c3d4"}]"#.data(using:.utf8)!
        guard let configuredMonitor = configuredMonitorData.barItemDefinitions()?.first else {
            preconditionFailure("An auto-fit System Monitor should decode from generated Studio JSON")
        }
        precondition(configuredMonitor.studioId == "monitor-studio-id",
                     "Native status rows should retain the stable editor monitor ID")
        guard case .autoFitContent(true)? = configuredMonitor.additionalParameters[.autoFitContent],
              case .width(376)? = configuredMonitor.additionalParameters[.width] else {
            preconditionFailure("Auto-fit must decode while preserving the prior saved width as an inactive manual value")
        }
        let shortMonitor = CustomButtonTouchBarItem(identifier:.init("test.studio.live-monitor"),title:"8% · 0% · 42% · 57°C")
        shortMonitor.image = StudioControlStyle.image("systemMonitor",fallback:NSImage(size:NSSize(width:20,height:20)))
        let shortLiveWidth = shortMonitor.studioNaturalContentWidth
        let liveFrames = StudioLayout.frames([configuredMonitor],preferredContentWidths:[0:shortLiveWidth/scale])
        precondition(liveFrames[0].width < 376 && abs(liveFrames[0].width-shortLiveWidth/scale) < 0.1,
                     "An auto-fit monitor should use its current native natural width instead of the stale manual floor")
        let wideFrames = StudioLayout.frames([configuredMonitor],preferredContentWidths:[0:compactMonitorWidth/scale])
        precondition(wideFrames[0].width > liveFrames[0].width && wideFrames[0].width < 376,
                     "A current wider reading should grow the live frame without restoring the previous saved floor")
        let manualDefinition = BarItemDefinition(type:configuredMonitor.type,actions:configuredMonitor.actions,action:configuredMonitor.legacyAction,legacyLongAction:configuredMonitor.legacyLongAction,additionalParameters:Dictionary(uniqueKeysWithValues:configuredMonitor.additionalParameters.filter { $0.key != .autoFitContent }.map { ($0.key,$0.value) }))
        let preservedManualFrames = StudioLayout.frames([manualDefinition],preferredContentWidths:[0:shortLiveWidth/scale])
        precondition(preservedManualFrames[0].width == 376 && liveFrames[0].width < 376,
                     "Manual width remains the default; only explicit auto-fit may ignore that floor")
        print(String(format:"PASS: native intrinsic content widths fit Date 'Sep 30' %.1f pt / 'Wed Sep 30' %.1f pt and full System Monitor %.1f pt.",shortDateWidth,wideDateWidth,compactMonitorWidth))
        print(String(format:"NATIVE WIDTH DETAIL: Date text %.1f pt; System Monitor text %.1f + icon %.1f + remaining cell/gap %.1f pt.",compactDateTextWidth,compactMonitorTextWidth,compactMonitorImageWidth,compactMonitorWidth-compactMonitorTextWidth-compactMonitorImageWidth))
        let automaticCPU = CustomButtonTouchBarItem(identifier: .init("test.studio.automaticCPU"), title: "100%")
        automaticCPU.image = NSImage(size: NSSize(width: 20, height: 20))
        let widthConfig: CanSetWidth = automaticCPU
        widthConfig.setWidth(value: 64)
        guard let automaticWidthConstraint = automaticCPU.view.constraints.first(where: { $0.firstAttribute == .width }) else {
            preconditionFailure("Automatic custom-button layout should retain its explicit width constraint")
        }
        automaticCPU.title = "100%"
        precondition(automaticWidthConstraint.constant >= automaticCPU.studioNaturalContentWidth,
                     "Automatic layouts should grow their existing saved-width constraint when live button content grows")

        let date = CustomButtonTouchBarItem(identifier: .init("test.studio.date"), title: "")
        date.attributedTitle = "Wednesday, October 20, 2026".defaultTouchbarAttributedString
        date.setWidth(value: 64)

        let cpu = CustomButtonTouchBarItem(identifier: .init("test.studio.cpu"), title: "100%")
        cpu.image = NSImage(size: NSSize(width: 20, height: 20))
        cpu.setWidth(value: 64)

        let data = "[{\"type\":\"staticButton\",\"title\":\"Date\",\"width\":64,\"studioPosition\":11},{\"type\":\"staticButton\",\"title\":\"CPU\",\"width\":64,\"studioPosition\":201},{\"type\":\"dock\",\"width\":200,\"studioPosition\":520}]".data(using: .utf8)!
        let definitions = data.barItemDefinitions()!
        var positioned: StudioPositionedView!
        positioned = StudioPositionedView(
            views: [date.view, cpu.view, NSView(frame: .zero)],
            frames: StudioLayout.frames(definitions),
            frameProvider: { widths in StudioLayout.frames(definitions, preferredContentWidths: widths) }
        )
        positioned.frame = NSRect(x: 0, y: 0, width: 760, height: 30)
        positioned.attachContentWidthItem(date, at: 0)
        positioned.attachContentWidthItem(cpu, at: 1)
        positioned.layoutSubtreeIfNeeded()

        let originalIdentity = ObjectIdentifier(positioned)
        let dateButton = date.view
        let cpuButton = cpu.view
        precondition(dateButton.frame.minX == 11 * scale && cpuButton.frame.minX == 201 * scale,
                     "Content-based sizing should preserve saved Date and CPU positions at a narrow bar width")
        precondition(dateButton.fittingSize.width <= dateButton.frame.width + 0.25 &&
                     cpuButton.fittingSize.width <= cpuButton.frame.width + 0.25,
                     "Actual AppKit Date and CPU buttons should fit their allocated frames at a scaled canvas width")
        precondition(dateButton.frame.width > 64 * scale && cpuButton.frame.width > 64 * scale,
                     "Long Date and whole-number CPU usage labels should override stale 64-point saved widths transiently")

        date.title = "Wednesday, September 30, 2026"
        positioned.layoutSubtreeIfNeeded()
        precondition(ObjectIdentifier(positioned) == originalIdentity && dateButton.fittingSize.width <= dateButton.frame.width + 0.25,
                     "A live text-width change should relayout the existing positioned view and keep the button content visible")
        print("PASS: actual AppKit Date and CPU buttons fit at narrow canvas scale, keep saved X positions, and update transiently without rebuilding the positioned view.")
    }

    // Use an actual panel and a second window. Generate mouse-up events in
    // the originating window's coordinates without moving the user's cursor.
    private static func checkEditorDrop(_ panel: StudioSimulator) {
        let styleKey = "nz.caylum.touchbarstudio.simulatorNotchStyle"
        let savedStyle = UserDefaults.standard.object(forKey: styleKey)
        defer {
            UserDefaults.standard.set(savedStyle, forKey: styleKey)
            panel.setWingItems(left: [], right: [])
            panel.collapseNotch(animated: false)
        }
        AppSettings.simulatorNotchStyle = "notch"
        let origin = NSWindow(contentRect: NSRect(x:64,y:80,width:350,height:240),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        func wingKey(_ name: String, _ width: CGFloat) -> NSCustomTouchBarItem {
            let key = NSCustomTouchBarItem(identifier: .init(name))
            key.view = NSView(frame: NSRect(x:0,y:0,width:width,height:28))
            return key
        }
        let first = wingKey("one", 40)
        let second = wingKey("two", 70)
        panel.setWingItems(left: [first, second], right: [wingKey("wide", 1600)])
        panel.expandNotch(animated: false)
        precondition(panel.isVisible && panel.overflowingWings == ["right"])
        let mid = first.view.convert(NSPoint(x:first.view.frame.width + 3,y:14), to:nil)
        let location = origin.convertPoint(fromScreen: panel.convertPoint(toScreen: mid))
        let release = NSEvent.mouseEvent(with:.leftMouseUp,location:location,modifierFlags:[],
            timestamp:1,windowNumber:origin.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:0)!
        panel.setStudioKeepOpen(true)
        defer { panel.setStudioKeepOpen(false) }
        let shelf: [String: Any] = ["type": "notchFileShelf", "studioId": "new-shelf"]
        func pickUp() -> Bool { panel.pickUp(id: "new-shelf", item: shelf, name: "File Shelf", symbol: "tray", home: ["zone": "rightWing"], groups: [], at: NSPoint(x: 10, y: 10)) }
        precondition(pickUp())
        precondition(panel.putDown(release: release) == .place(zone: 2, before: nil),
                     "A new widget released over the notch from another window goes to its own section")
        precondition(pickUp() && panel.putDown(at: NSPoint(x: 10, y: 10)) == nil, "Released away from the notch, nothing is added")
        precondition(pickUp())
        panel.cancelCarry()
        precondition(panel.putDown(release: release) == nil)
        print("PASS: AppKit cross-window release coordinates, snapping to a section, overflow and cancellation.")
    }

    private static func capturePalettes(_ panel: StudioSimulator, row: NSView, prefix: String) {
        let styleKey = "nz.caylum.touchbarstudio.simulatorNotchStyle"
        let previous = UserDefaults.standard.object(forKey: styleKey)
        let initial = NotchPalette.current
        let keys = ["09:41", "backward.fill", "play.fill", "forward.fill", "CPU  14%", "RAM  62%"].enumerated().map { i, name in
            let item = CustomButtonTouchBarItem(identifier: .init("visual.\(i)"), title: name.contains(".") ? "" : name)
            if name.contains(".") { item.image = NSImage(systemSymbolName: name, accessibilityDescription: nil) }
            row.addSubview(item.view)
            item.view.frame = NSRect(x: [108, 362, 427, 492, 697, 785][i], y: 0, width: i < 4 ? 62 : 85, height: 30)
            return item
        }
        defer {
            UserDefaults.standard.set(previous, forKey: styleKey)
            NotchPalette.current = initial
            keys.forEach { $0.view.removeFromSuperview() }
            panel.setWingItems(left: [], right: [])
            panel.collapseNotch(animated: false)
        }
        panel.setWingItems(left: [NotchProfileBarItem(identifier: .init("visual.profile")), NotchPinBarItem(identifier: .init("visual.pin")), NotchFileShelfBarItem(identifier: .init("visual.shelf"))],
            right: [NotchAirDropBarItem(identifier: .init("visual.airdrop")), NotchMirrorBarItem(identifier: .init("visual.mirror")), NotchClipboardBarItem(identifier: .init("visual.clip"))])
        for style in ["notch", "pill"] {
            AppSettings.simulatorNotchStyle = style
            panel.expandNotch(animated: false)
            for palette in NotchPalette.all {
                NotchPalette.current = palette
                panel.refreshPalette()
                let content = panel.contentView!
                content.layoutSubtreeIfNeeded()
                content.displayIfNeeded()
                panel.display()
                CATransaction.flush()
                RunLoop.current.run(until: Date().addingTimeInterval(0.06))
                let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
                let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
                content.layer!.render(in: context)
                try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath: "\(prefix)-\(style)-\(palette.id).png"))
            }
        }
    }

    static func checkSimulator() {
        let savedWidth = UserDefaults.standard.object(forKey: "studio.simulatorWidth")
        defer {
            if let savedWidth { UserDefaults.standard.set(savedWidth, forKey: "studio.simulatorWidth") }
            else { UserDefaults.standard.removeObject(forKey: "studio.simulatorWidth") }
        }
        UserDefaults.standard.removeObject(forKey: "studio.simulatorWidth")
        let savedModeDefault = UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.simulatorMode") as? String
        defer {
            AppSettings.clearSessionOverrides()
            precondition((UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.simulatorMode") as? String) == savedModeDefault,
                         "Self-test must never overwrite the user's persisted simulatorMode in UserDefaults")
        }
        AppSettings.setSimulatorModeForSessionOnly("bottom")
        // These cover the Classic look. NotchPieceChecks covers the notch in pieces.
        let savedLook = UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.notchLook")
        defer { UserDefaults.standard.set(savedLook, forKey: "nz.caylum.touchbarstudio.notchLook") }
        AppSettings.notchLook = NotchLook.classic.rawValue
        let screen = NSRect(x:100,y:40,width:900,height:700)
        let frame = StudioSimulator.panelFrame(in:screen)
        precondition(screen.contains(frame) && frame.midX == screen.midX && frame.minY == 48)
        let panel = StudioSimulator()
        defer { panel.clear() }
        let item = CustomButtonTouchBarItem(identifier:.init("simulator.click"),title:"Study")
        var taps = 0
        var holds = 0
        item.actions = [ItemAction(trigger:.singleTap) { taps += 1 },ItemAction(trigger:.longTap) { holds += 1 }]
        let row = NSView(frame:NSRect(x:0,y:0,width:1085,height:30))
        row.addSubview(item.view)
        item.view.frame = NSRect(x:0,y:0,width:100,height:30)
        let nativeBar = NSTouchBar()
        let nativeItem = NSCustomTouchBarItem(identifier:.init("simulator.row"))
        nativeItem.view = row
        nativeBar.templateItems = [nativeItem]
        nativeBar.defaultItemIdentifiers = [nativeItem.identifier]
        panel.show(row,keepStrip:true,touchBar:nativeBar)
        print("Simulator renderer: \(panel.renderer)")
        precondition(!panel.canBecomeKey && panel.isVisible && row.bounds.width == panel.frame.width-196)
        func click(_ type:NSEvent.EventType, _ timestamp:TimeInterval, clickCount: Int = 1, targetView: NSView = item.view) {
            let event = NSEvent.mouseEvent(with:type,location:targetView.convert(NSPoint(x:30,y:15),to:nil),
                modifierFlags:[],timestamp:timestamp,windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:clickCount,pressure:1)!
            panel.sendEvent(event)
        }
        click(.leftMouseDown,1)
        click(.leftMouseUp,1.1)
        click(.leftMouseDown,2)
        click(.leftMouseUp,2.6)
        precondition(taps == 1 && holds == 1,"Simulator expected 1 click/hold, got \(taps)/\(holds), view \(item.view.frame), hit \(String(describing:panel.contentView?.hitTest(NSPoint(x:40,y:23))))")
        if let file = ProcessInfo.processInfo.environment["STUDIO_SIMULATOR_TEST_IMAGE"],
           let content = panel.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in:content.bounds) {
            content.cacheDisplay(in:content.bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:file))
        }
        func findStrip(in root: NSView?) -> NSView? {
            guard let root else { return nil }
            if root.identifier?.rawValue == "simulator.strip" { return root }
            for child in root.subviews {
                if let match = findStrip(in: child) { return match }
            }
            return nil
        }
        let strip = findStrip(in: panel.contentView)
        let arrow = strip?.subviews.first as? NSButton
        precondition(arrow?.tag == -1 && (arrow?.bounds.width ?? 0) > 20)
        arrow?.performClick(nil)
        precondition(row.isHidden || row.isHiddenOrHasHiddenAncestor)
        let expanded = findStrip(in: panel.contentView)
        precondition(expanded != nil && expanded!.frame.minX == 10 && abs(expanded!.frame.maxX - (panel.frame.width - 10)) < 0.5,
                     "Expanded simulator Control Strip must have symmetric 10 pt margins")
        (expanded?.subviews.first as? NSButton)?.performClick(nil)
        precondition(!row.isHiddenOrHasHiddenAncestor)

        // Width presets (1004 / 861) and narrow-screen clamping
        for preset in [1004, 861] {
            panel.setPreferredWidth(preset)
            if let screenWidth = NSScreen.screens.first?.visibleFrame.width {
                let expectedPanel = min(CGFloat(preset + 20), max(1, screenWidth - 16))
                precondition(abs(panel.frame.width - expectedPanel) < 0.5, "Simulator width preset \(preset) mismatch")
                precondition(abs(row.bounds.width - (expectedPanel - 196)) < 0.5, "Row width for preset \(preset) mismatch")
            }
        }
        panel.layoutContents(forPanelWidth: 140)
        let clampedStrip = findStrip(in: panel.contentView)
        precondition((clampedStrip?.frame.minX ?? -1) >= 10, "Narrow simulator strip must never have negative minX")
        UserDefaults.standard.removeObject(forKey: "studio.simulatorWidth")

        // Notch Drop-Down geometry, paths, and expand/collapse transitions
        let notchGeo = NotchGeometry(
            hasNotch: true,
            notchWidth: 204,
            notchHeight: 37,
            screenFrame: NSRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: NSRect(x: 0, y: 60, width: 1512, height: 885)
        )
        let collapsedNotch = StudioSimulator.notchCollapsedFrame(for: notchGeo, style: .attachedNotch)
        let expandedNotch = StudioSimulator.notchExpandedFrame(for: notchGeo, preferred: 1085, style: .attachedNotch)
        precondition(collapsedNotch.maxY == notchGeo.screenFrame.maxY && collapsedNotch.width >= notchGeo.notchWidth,
                     "Collapsed attached notch must anchor flush to screen top")
        precondition(expandedNotch.maxY == notchGeo.screenFrame.maxY && expandedNotch.width > collapsedNotch.width && expandedNotch.height > collapsedNotch.height,
                     "Expanded attached notch must drop downward and widen symmetrically from screen top")
        let pillGeo = NotchGeometry(
            hasNotch: false,
            notchWidth: 148,
            notchHeight: 25,
            screenFrame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: NSRect(x: 0, y: 60, width: 1920, height: 995)
        )
        let collapsedPill = StudioSimulator.notchCollapsedFrame(for: pillGeo, style: .floatingPill)
        let expandedPill = StudioSimulator.notchExpandedFrame(for: pillGeo, preferred: 1085, style: .floatingPill)
        precondition(collapsedPill.maxY < pillGeo.screenFrame.maxY && expandedPill.width > collapsedPill.width,
                     "Floating pill must float cleanly below the top edge and expand wider")
        precondition(!NotchBackdropView.makePath(for: CGRect(origin: .zero, size: expandedNotch.size), style: .attachedNotch, expanded: true).isEmpty)
        precondition(!NotchBackdropView.makePath(for: CGRect(origin: .zero, size: expandedPill.size), style: .floatingPill, expanded: true).isEmpty)
        let hotzone = StudioSimulator.notchHotzoneFrame(for: notchGeo)
        precondition(hotzone.contains(NSPoint(x: notchGeo.screenFrame.midX, y: notchGeo.screenFrame.maxY)),
                     "Notch hotzone must include the very top screen edge")
        precondition(hotzone.contains(NSPoint(x: notchGeo.screenFrame.midX, y: notchGeo.screenFrame.maxY - notchGeo.notchHeight)),
                     "Notch hotzone must include the area directly underneath the notch")
        let below = NSPoint(x: hotzone.midX, y: hotzone.minY - 20)
        let top = NSPoint(x: hotzone.midX, y: notchGeo.screenFrame.maxY)
        let inside = NSPoint(x: hotzone.midX, y: hotzone.midY)
        precondition(StudioSimulator.enteredFromBelow(hotzone, from: below, to: top))
        precondition(!StudioSimulator.enteredFromBelow(hotzone, from: inside, to: top))
        precondition(!StudioSimulator.enteredFromBelow(hotzone, from: top, to: inside))
        for edge in [hotzone.minX - 10, hotzone.maxX + 10] {
            let side = NSPoint(x: edge, y: inside.y)
            precondition(!StudioSimulator.enteredFromBelow(hotzone, from: side, to: inside))
            let corner = NSPoint(x: edge, y: hotzone.minY - 1)
            precondition(!StudioSimulator.enteredFromBelow(hotzone, from: corner, to: top))
            precondition(StudioSimulator.enteredFromBelow(hotzone, from: NSPoint(x: edge, y: below.y), to: inside))
        }
        precondition(StudioSimulator.shouldAllowNotchHover(eventType: .mouseMoved, pressedMouseButtons: 0),
                     "Normal pointer movement without pressed buttons must allow hover")
        precondition(!StudioSimulator.shouldAllowNotchHover(eventType: .leftMouseDragged, pressedMouseButtons: 1),
                     "Dragging a window to the top edge must not trigger notch hover")
        precondition(!StudioSimulator.shouldAllowNotchHover(eventType: .leftMouseDragged, pressedMouseButtons: 0),
                     "Drag events must never trigger notch hover")
        precondition(!StudioSimulator.shouldAllowNotchHover(eventType: .mouseMoved, pressedMouseButtons: 1),
                     "Pointer movement while a mouse button is held must not trigger notch hover")
        let leftTarget = NSRect(x: 0,y: 48,width: 100,height: 32)
        let rightTarget = NSRect(x: 200,y: 48,width: 100,height: 32)
        let mainTarget = NSRect(x: 0,y: 0,width: 271,height: 48)
        func editorHit(_ x: CGFloat, _ y: CGFloat, wings: Bool = true) -> String? {
            StudioSimulator.editorDestination(point: NSPoint(x:x,y:y),
                left:wings ? leftTarget : nil, right:wings ? rightTarget : nil, bar:mainTarget)
        }
        precondition(editorHit(10,70) == "leftWing" && editorHit(250,70) == "rightWing")
        precondition(editorHit(150,70) == nil && editorHit(50,60,wings:false) == nil)
        precondition(editorHit(180,20) == "bar" && editorHit(280,20) == nil && editorHit(-1,30) == nil)
        let slots = [NSRect(x:10,y:0,width:20,height:28), NSRect(x:36,y:0,width:60,height:28)]
        precondition(StudioSimulator.wingInsertion(at: 14, frames: slots) == (0, 10))
        precondition(StudioSimulator.wingInsertion(at: 54, frames: slots) == (1, 33))
        precondition(StudioSimulator.wingInsertion(at: 70, frames: slots) == (2, 96))
        precondition(StudioSimulator.wingInsertion(at: 24, frames: []) == (0, 24))
        print("PASS: editor drag targets exclude camera, hidden wings and reserved Control Strip.")
        print("PASS: upward notch entry, lateral crossings, lingering, window-drag suppression and diagonal approaches.")
        AppSettings.setSimulatorModeForSessionOnly("notch")
        panel.expandNotch(animated: false, byHotkey: true)
        precondition(panel.isNotchOpen, "expandNotch must mark notch open")
        panel.collapseNotch(animated: false)
        precondition(!panel.isNotchOpen, "collapseNotch must mark notch closed")
        checkEditorDrop(panel)
        precondition(NotchPalette.all.map(\.id) == ["tide", "iris", "daybreak"])
        precondition(NotchPalette.resolve(["accent":"#d357fe","background":"#000000"]).id == "iris")
        precondition(NotchPalette.resolve(["background":"#f0f3f6"]).id == "daybreak")
        precondition(NotchPalette.resolve(["palette":"unknown"]).id == "tide")
        precondition(NotchPalette.resolve(["accent":"#d5f8"]).id == "iris")
        precondition(NotchPalette.resolve(["background":"#fff","accent":"#d357feff"]).id == "daybreak")
        precondition(NotchPalette.resolve(["background":"#ffffffff","palette":"iris"]).id == "iris")
        if let prefix = ProcessInfo.processInfo.environment["STUDIO_NOTCH_TEST_IMAGE"] {
            capturePalettes(panel, row: row, prefix: prefix)
        }

        // applyConfiguration must never resurrect a disabled simulator
        let priorSimEnabled = AppSettings.simulatorEnabled
        AppSettings.setSimulatorEnabledForSessionOnly(false)
        panel.applyConfiguration(animateReveal: true)
        precondition(!panel.isVisible && !panel.isNotchOpen, "applyConfiguration must not reopen a disabled simulator")
        AppSettings.setSimulatorEnabledForSessionOnly(priorSimEnabled)

        // StudioHotKeyManager unique IDs & clean deallocation
        do {
            let hk1 = StudioHotKeyManager {}
            let hk2 = StudioHotKeyManager {}
            precondition(hk1.hotKeyID != hk2.hotKeyID, "Each StudioHotKeyManager must have a unique Carbon hotkey ID")
            hk1.register(presetRaw: "optionShiftT")
            hk1.unregister()
        }

        // MusicBarItem physical Touch Bar sizing without explicit width (isBordered == false, intrinsic >= 44)
        let musicItem = MusicBarItem(identifier: .init("simulator.musicCheck"), interval: 5.0, disableMarquee: false)
        precondition(!musicItem.isBordered, "MusicBarItem must stay borderless on physical Touch Bar")
        precondition(musicItem.view.fittingSize.width >= 40, "MusicBarItem must not collapse when no explicit width is configured")

        // Notch File Shelf add/dedup/limits & ItemType.notchFileShelf.isNotchWidget
        precondition(ItemType.notchFileShelf.isNotchWidget, "ItemType.notchFileShelf must be marked as a notch widget")
        let shelf = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 136, height: 30))
        var shelfChangeCount = 0
        shelf.onItemsDidChange = { _ in shelfChangeCount += 1 }
        shelf.addItems([
            .text(id: UUID(), value: "dup", displayName: "dup"),
            .text(id: UUID(), value: "dup", displayName: "dup")
        ])
        precondition(shelf.items.count == 1 && shelfChangeCount == 1, "NotchFileShelfView must deduplicate matching items")
        shelf.addItems((1...8).map { .text(id: UUID(), value: "item-\($0)", displayName: "item-\($0)") })
        precondition(shelf.items.count == 9 && shelf.placeCount == 9, "Text is never piled, and more than six items fit")

        // Only screenshots Brim added itself make room, and items outlive the view that showed them.
        do {
            let store = NotchShelfStore(defaults: UserDefaults(suiteName: "mtmr.selftest.shelf.\(UUID().uuidString)")!)
            let first = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 136, height: 30), store: store)
            func text(_ name: String) -> NotchShelfItem { .text(id: UUID(), value: name, displayName: name) }
            func names() -> [String] { first.items.map(\.displayName) }
            first.addItems([text("mine-1")])
            first.addItems((1...6).map { text("auto-\($0)") }, autoAdded: true)
            first.addItems([text("auto-7")], autoAdded: true)
            precondition(names() == ["mine-1"] + (2...7).map { "auto-\($0)" }, "Only the newest six screenshots stay: \(names())")
            let mine = first.items[0].id
            precondition(first.addItems([text("mine-1")], autoAdded: true) && first.items[0].id == mine && first.items.count == 7,
                         "An auto-added screenshot never replaces the user's own copy")
            // Full to the last place, the oldest screenshot makes room, but never the user's own.
            first.addItems((2...(NotchFileShelfView.maxItems - 6)).map { text("mine-\($0)") })
            precondition(NotchFileShelfView.maxItems == 5000 && first.items.count == 5000)
            precondition(first.addItems([text("new")]) && first.items.count == 5000 && !names().contains("auto-2") && names().contains("auto-3"),
                         "An auto-added screenshot must make room first")
            first.addItems((1...5).map { text("newer-\($0)") })
            let expected = names()
            precondition(!expected.contains { $0.hasPrefix("auto") } && expected.first == "mine-1")
            precondition(!first.addItems([text("late")]) && !first.addItems([text("late")], autoAdded: true) && names() == expected,
                         "A full shelf must keep the user's items and refuse new ones")
            let rebuilt = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 136, height: 30), store: store)
            precondition(rebuilt.items.map(\.displayName) == expected, "Shelf items must survive a layout change")
        }

        // Non-overlapping chip layout across narrow and wide wings with 1, 3, 4, and 6 items
        for width in [CGFloat(140), CGFloat(168), CGFloat(220)] {
            for count in [1, 3, 4, 6] {
                let layoutShelf = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
                let names = (1..<count).map { "file-\($0).png" } + ["Archive.zip"]
                layoutShelf.addItems(names.map { .text(id: UUID(), value: $0, displayName: $0) })
                layoutShelf.layoutSubtreeIfNeeded()

                let limitX = layoutShelf.debugToolsButtonMinX - 4
                let chips = layoutShelf.debugChipRects
                precondition(!chips.isEmpty, "Expected visible chip(s) at width \(width) with \(count) items")
                if let badge = layoutShelf.debugOverflowBadgeRect {
                    precondition(badge.maxX <= limitX + 0.01,
                                 "Overflow badge \(badge) overlaps toolsButton at \(layoutShelf.debugToolsButtonMinX) (width \(width), count \(count))")
                    precondition(badge.maxX <= chips[0].minX + 0.01,
                                 "Overflow badge \(badge) overlaps first chip \(chips[0]) (width \(width), count \(count))")
                }
                for (i, rect) in chips.enumerated() {
                    precondition(rect.maxX <= limitX + 0.01,
                                 "Chip \(i) \(rect) overlaps toolsButton at \(layoutShelf.debugToolsButtonMinX) (width \(width), count \(count))")
                    if i > 0 {
                        precondition(chips[i - 1].maxX <= rect.minX + 0.01,
                                     "Chip \(i - 1) \(chips[i - 1]) overlaps chip \(i) \(rect) (width \(width), count \(count))")
                    }
                }
                precondition(layoutShelf.debugDisplayedItemNames.last == "Archive.zip",
                             "Newest item Archive.zip must always remain visible (width \(width), count \(count), got \(layoutShelf.debugDisplayedItemNames))")
            }
        }

        // Notch utility wing items instantiate cleanly and clipboard ignores concealed pasteboard types
        let profile = NotchProfileBarItem(identifier: .init("simulator.notchProfile"))
        let menuIcon = BrimIcon.template(size: 20)
        precondition(menuIcon.isTemplate && menuIcon.isValid && profile.image?.isTemplate == true)
        precondition(profile.image?.size.width == 19 && menuIcon.size.width == 20)
        precondition(profile.greetingAngle == 0)
        profile.greet()
        let _ = NotchPinBarItem(identifier: .init("simulator.notchPin"))
        let _ = NotchScratchpadBarItem(identifier: .init("simulator.notchScratchpad"))
        checkApprovedReliabilityFixes()
        let _ = NotchMirrorBarItem(identifier: .init("simulator.notchMirror"))
        let clipItem = NotchClipboardBarItem(identifier: .init("simulator.notchClipboard"), history: NotchClipboardHistory())
        let testPB = NSPasteboard(name: .init("mtmr.selftest.clipboard.\(UUID().uuidString)"))
        defer { testPB.releaseGlobally() }
        for concealed in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword"] {
            testPB.clearContents()
            testPB.setString("secret-\(concealed)", forType: .string)
            testPB.setData(Data(), forType: .init(concealed))
            clipItem.captureClipboard(from: testPB)
            precondition(clipItem.clips.isEmpty, "NotchClipboardBarItem must ignore concealed pasteboard type \(concealed)")
        }
        testPB.clearContents()
        testPB.setString("safe-clip", forType: .string)
        clipItem.captureClipboard(from: testPB)
        precondition(clipItem.clips == ["safe-clip"], "NotchClipboardBarItem must capture normal text clipboard entries")
        testPB.clearContents()
        testPB.setString("#83f5d6", forType: .string)
        clipItem.captureClipboard(from: testPB)
        if case .color(let hex, _, _, _)? = clipItem.entries.first?.kind {
            precondition(hex.uppercased() == "#83F5D6", "NotchClipboardBarItem must classify hex colors")
        } else {
            preconditionFailure("NotchClipboardBarItem must classify hex color strings as .color")
        }
        testPB.clearContents()
        testPB.setString("https://brim.app/docs", forType: .string)
        clipItem.captureClipboard(from: testPB)
        if case .link(let urlStr)? = clipItem.entries.first?.kind {
            precondition(urlStr == "https://brim.app/docs")
        } else {
            preconditionFailure("NotchClipboardBarItem must classify URLs as .link")
        }

        // Daily Markdown export from Scratchpad into an isolated temp directory
        let scratchDir = FileManager.default.temporaryDirectory.appendingPathComponent("brim-selftest-md-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratchDir) }
        precondition(NotchScratchpadPopoverViewController.appendDailyMarkdown("First idea", baseDirectory: scratchDir))
        precondition(NotchScratchpadPopoverViewController.appendDailyMarkdown("Second idea", baseDirectory: scratchDir))
        let mdFiles = (try? FileManager.default.contentsOfDirectory(at: scratchDir, includingPropertiesForKeys: nil)) ?? []
        precondition(mdFiles.count == 1 && mdFiles[0].pathExtension == "md")
        let mdContent = (try? String(contentsOf: mdFiles[0], encoding: .utf8)) ?? ""
        precondition(mdContent.contains("First idea") && mdContent.contains("Second idea"))

        // Smart Drop Actions: shrink & strip EXIF, merge PDFs, zip files
        let utilDir = FileManager.default.temporaryDirectory.appendingPathComponent("brim-selftest-util-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: utilDir) }
        try? FileManager.default.createDirectory(at: utilDir, withIntermediateDirectories: true)
        let imgRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let srcImgURL = utilDir.appendingPathComponent("sample.png")
        try? imgRep.representation(using: .png, properties: [:])?.write(to: srcImgURL)
        let shrunkURL = NotchFileUtilities.shrinkImageAndStripEXIF(url: srcImgURL, maxDimension: 32)
        precondition(shrunkURL != nil && shrunkURL!.pathExtension == "jpg", "shrinkImageAndStripEXIF must write a clean JPEG")
        if let shrunkURL, let src = CGImageSourceCreateWithURL(shrunkURL as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            precondition(props[kCGImagePropertyGPSDictionary] == nil, "shrinkImageAndStripEXIF must strip GPS metadata")
            try? FileManager.default.removeItem(at: shrunkURL)
        }
        let pdf1 = PDFDocument(); pdf1.insert(PDFPage(), at: 0)
        let pdf2 = PDFDocument(); pdf2.insert(PDFPage(), at: 0)
        let pdf1URL = utilDir.appendingPathComponent("a.pdf")
        let pdf2URL = utilDir.appendingPathComponent("b.pdf")
        precondition(pdf1.write(to: pdf1URL) && pdf2.write(to: pdf2URL))
        let mergedURL = NotchFileUtilities.mergePDFs(urls: [pdf1URL, pdf2URL])
        precondition(mergedURL != nil && PDFDocument(url: mergedURL!)?.pageCount == 2, "mergePDFs must combine 2 PDFs into 2 pages")
        if let mergedURL { try? FileManager.default.removeItem(at: mergedURL) }
        let zipURL = NotchFileUtilities.zipFiles(urls: [srcImgURL, pdf1URL])
        precondition(zipURL != nil && FileManager.default.fileExists(atPath: zipURL!.path), "zipFiles must create a valid .zip archive")
        if let zipURL { try? FileManager.default.removeItem(at: zipURL) }

        // Extra Shelf Utilities: convertImageToJPG, imagesToPDF, zipFiles with nested folder
        let convertedJPG = NotchFileUtilities.convertImageToJPG(url: srcImgURL)
        precondition(convertedJPG != nil && convertedJPG!.pathExtension == "jpg" && FileManager.default.fileExists(atPath: convertedJPG!.path),
                     "convertImageToJPG must write a valid .jpg file")
        if let convertedJPG { try? FileManager.default.removeItem(at: convertedJPG) }
        let imgPDF = NotchFileUtilities.imagesToPDF(urls: [srcImgURL, srcImgURL])
        precondition(imgPDF != nil && PDFDocument(url: imgPDF!)?.pageCount == 2,
                     "imagesToPDF must combine 2 images into a 2-page PDF")
        if let imgPDF { try? FileManager.default.removeItem(at: imgPDF) }
        let nestedFolder = utilDir.appendingPathComponent("outer-folder", isDirectory: true)
        let innerFolder = nestedFolder.appendingPathComponent("inner", isDirectory: true)
        try? FileManager.default.createDirectory(at: innerFolder, withIntermediateDirectories: true)
        try? Data("hello".utf8).write(to: innerFolder.appendingPathComponent("note.txt"))
        let nestedZip = NotchFileUtilities.zipFiles(urls: [nestedFolder])
        precondition(nestedZip != nil && FileManager.default.fileExists(atPath: nestedZip!.path),
                     "zipFiles must archive nested folders cleanly")
        if let nestedZip { try? FileManager.default.removeItem(at: nestedZip) }

        // Color Picker & Quick Convert helpers, decoding, and clean deallocation
        let pureRed = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        precondition(BrimColorFormat.format(pureRed, as: "HEX") == "#FF0000", "HEX format mismatch")
        precondition(BrimColorFormat.format(pureRed, as: "RGB") == "rgb(255, 0, 0)", "RGB format mismatch")
        precondition(BrimColorFormat.format(pureRed, as: "HSL") == "hsl(0, 100%, 50%)", "HSL format mismatch")
        if let parsedColor = BrimColorFormat.color(fromHex: "#83F5D6") {
            precondition(BrimColorFormat.format(parsedColor, as: "HEX") == "#83F5D6")
        } else {
            preconditionFailure("BrimColorFormat.color(fromHex:) must parse 6-digit hex")
        }
        let mathRes = BrimQuickConverter.evaluate("149 * 1.15")
        precondition(mathRes?.result.contains("171.35") == true, "QuickConverter math mismatch: \(String(describing: mathRes))")
        let tempRes = BrimQuickConverter.evaluate("72F to C")
        precondition(tempRes?.result.contains("22.2") == true, "QuickConverter temperature mismatch: \(String(describing: tempRes))")
        let lenRes = BrimQuickConverter.evaluate("180cm to ft")
        precondition(lenRes?.result.contains("5.9") == true, "QuickConverter length mismatch: \(String(describing: lenRes))")
        let tzRes = BrimQuickConverter.evaluate("12:00 UTC to NZST")
        precondition(tzRes != nil && tzRes!.result.contains(":"), "QuickConverter timezone mismatch: \(String(describing: tzRes))")
        let fxRes = BrimQuickConverter.evaluate("100 USD to EUR", rates: ["USD": 1.0, "EUR": 0.92])
        precondition(fxRes?.result.contains("92") == true, "QuickConverter currency mismatch: \(String(describing: fxRes))")
        precondition(BrimQuickConverter.evaluate("10 / 0") == nil, "QuickConverter division by zero must return nil")

        // Round 1 review regressions: full-screen rect matching, stale drag pasteboard guard, math/unit edge cases
        let mbpScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        precondition(StudioSimulator.matchesFullScreenWindowRect(CGRect(x: 0, y: 37, width: 1512, height: 945),
                     screenFrame: mbpScreen, safeAreaTop: 37, primaryHeight: 982),
                     "Below-notch full-screen window (1512x945) must count as full-screen on notched MBP")
        precondition(StudioSimulator.matchesFullScreenWindowRect(CGRect(x: 0, y: 0, width: 1512, height: 982),
                     screenFrame: mbpScreen, safeAreaTop: 37, primaryHeight: 982),
                     "Full-screen window covering the notch (1512x982) must count as full-screen")
        precondition(!StudioSimulator.matchesFullScreenWindowRect(CGRect(x: 0, y: 37, width: 1512, height: 900),
                     screenFrame: mbpScreen, safeAreaTop: 37, primaryHeight: 982),
                     "Normal maximized window below menu bar (1512x900) must not count as full-screen")
        // A window can fill the same room without being full screen. Then the desktop is still there.
        let desktop: [String: Any] = [kCGWindowLayer as String: Int(CGWindowLevelForKey(.desktopIconWindow)), kCGWindowBounds as String: mbpScreen.dictionaryRepresentation]
        precondition(StudioSimulator.showsDesktop([desktop], on: mbpScreen, primaryHeight: 982) && !StudioSimulator.showsDesktop([], on: mbpScreen, primaryHeight: 982))
        precondition(!StudioSimulator.showsDesktop([desktop], on: CGRect(x: 1512, y: 0, width: 1920, height: 1080), primaryHeight: 982), "Each screen has its own")
        precondition(!StudioSimulator.matchesFullScreenWindowRect(CGRect(x: 0, y: 37, width: 1512, height: 945), screenFrame: mbpScreen, safeAreaTop: 0, primaryHeight: 982))
        precondition(!StudioSimulator.isNewFileDrag(pasteboardChangeCount: 10, lastObservedChangeCount: 10, hasFileTypes: true, pressedMouseButtons: 1),
                     "Stale drag pasteboard must never trigger file-drag auto-open")
        precondition(StudioSimulator.isNewFileDrag(pasteboardChangeCount: 11, lastObservedChangeCount: 10, hasFileTypes: true, pressedMouseButtons: 1),
                     "Fresh file drag must trigger file-drag auto-open")
        precondition(!StudioSimulator.isNewFileDrag(pasteboardChangeCount: 11, lastObservedChangeCount: 10, hasFileTypes: false, pressedMouseButtons: 1),
                     "Non-file drag must not trigger file-drag auto-open")
        precondition(BrimQuickConverter.evaluate("-2^2")?.result == "-4", "Unary minus must bind looser than exponentiation (-2^2 == -4)")
        precondition(BrimQuickConverter.evaluate("(-2)^2")?.result == "4", "Parenthesized (-2)^2 must equal 4")
        precondition(BrimQuickConverter.evaluate("72F->C")?.result.contains("22.2") == true, "72F->C arrow syntax must convert to Celsius")
        let hugeLen = BrimQuickConverter.evaluate("99999999999999999999 m to ft")
        precondition(hugeLen == nil || hugeLen!.result.allSatisfy { !$0.isNewline }, "Huge m-to-ft conversion must not crash")
        let deepPower = BrimQuickConverter.evaluate(String(repeating: "1^", count: 120) + "1")
        precondition(deepPower == nil || (deepPower!.result != "nan" && deepPower!.result != "inf"), "Deep exponentiation must not crash or return NaN/Inf")

        let extraDefsRaw: [[String: Any]] = [["type": "notchColorPicker"], ["type": "notchConvert"]]
        precondition(StudioStore.shared.validates(extraDefsRaw), "StudioStore must validate notchColorPicker and notchConvert")
        let extraDefs = try! JSONSerialization.data(withJSONObject: extraDefsRaw).barItemDefinitions()
        precondition(extraDefs?.count == 2, "notchColorPicker and notchConvert must decode cleanly")
        precondition(extraDefs?.map(\.type.identifierBase) == [
            "com.toxblh.mtmr.notchColorPicker.", "com.toxblh.mtmr.notchConvert."
        ])
        precondition(extraDefs?.allSatisfy { !$0.type.isNotchWidget } == true,
                     "notchColorPicker and notchConvert must work on both Notch and physical Touch Bar")
        precondition(objectReleasesAfterScope { NotchColorPickerBarItem(identifier: .init("simulator.notchColorPicker")) },
                     "NotchColorPickerBarItem must deallocate cleanly")
        precondition(objectReleasesAfterScope { NotchConvertBarItem(identifier: .init("simulator.notchConvert")) },
                     "NotchConvertBarItem must deallocate cleanly")

        // New Power Widgets: Recent Tray scanner, Keep Awake assertion, App Volume Mixer, Runaway App Monitor
        let partialURL = utilDir.appendingPathComponent("pending.crdownload")
        try? Data("tmp".utf8).write(to: partialURL)
        let scanned = NotchRecentScanner.scanRecentFiles(limit: 6, directories: [(url: utilDir, screenshotsOnly: false)])
        precondition(scanned.contains(where: { $0.name == "sample.png" }) && !scanned.contains(where: { $0.name == "pending.crdownload" }),
                     "NotchRecentScanner must skip incomplete downloads")
        precondition(ItemType.notchRecentTray.isNotchWidget && ItemType.notchAppVolume.isNotchWidget &&
                     ItemType.notchKeepAwake.isNotchWidget && ItemType.notchRunawayAlert.isNotchWidget)
        let _ = NotchRecentTrayBarItem(identifier: .init("simulator.notchRecentTray"))
        let _ = NotchAppVolumeBarItem(identifier: .init("simulator.notchAppVolume"))
        let keepAwake = NotchKeepAwakeBarItem(identifier: .init("simulator.notchKeepAwake"))
        precondition(keepAwake.activate(durationMinutes: 30) && keepAwake.isAwakeActive, "Keep Awake must start")
        precondition(NotchKeepAwakeBarItem(identifier: .init("simulator.notchKeepAwake.rebuilt")).isAwakeActive, "Keep Awake must survive a layout change")
        keepAwake.deactivate()
        precondition(!keepAwake.isAwakeActive, "Keep Awake must stop")
        KeepAwakeChecks.run()
        let _ = NotchRunawayAlertBarItem(identifier: .init("simulator.notchRunawayAlert"))
        let runawaySampler = RunawayAppSampler()
        _ = runawaySampler.sampleTopApps(limit: 4)
        let _ = AudioOutputBarItem(identifier: .init("simulator.audioOutput"))

        // Meeting & Screen-Share Mode: local URL extraction, unsafe scheme rejection, and clean instantiation
        precondition(ItemType.notchMeetingMode.isNotchWidget)
        let zoomLink = MeetingLinkExtractor.extract(url: nil, location: "Join https://us02web.zoom.us/j/1234567890.", notes: nil)
        precondition(zoomLink?.provider == "Zoom" && zoomLink?.url.host == "us02web.zoom.us")
        let meetLink = MeetingLinkExtractor.extract(url: nil, location: nil, notes: "Call at https://meet.google.com/abc-defg-hij")
        precondition(meetLink?.provider == "Meet")
        let teamsLink = MeetingLinkExtractor.extract(url: URL(string: "https://teams.microsoft.com/l/meetup-join/19%3ameeting"), location: nil, notes: nil)
        precondition(teamsLink?.provider == "Teams")
        let unsafeLink = MeetingLinkExtractor.extract(url: URL(string: "file:///etc/passwd"), location: "javascript:alert(1)", notes: "https://example.org/not-a-meeting")
        precondition(unsafeLink == nil, "MeetingLinkExtractor must reject non-http(s) and non-meeting URLs")
        let _ = NotchMeetingModeBarItem(identifier: .init("simulator.notchMeetingMode"))

        // Nested group children must strip notchZone
        let nestedNotch = StudioStore.shared.safeItems([
            ["type": "group", "notchZone": "leftWing", "items": [
                ["type": "staticButton", "title": "Child", "notchZone": "rightWing"]
            ]]
        ])
        precondition(nestedNotch.first?["notchZone"] as? String == "leftWing")
        precondition((nestedNotch.first?["items"] as? [[String: Any]])?.first?["notchZone"] == nil,
                     "StudioStore must strip notchZone from nested group children")

        AppSettings.setSimulatorModeForSessionOnly("bottom")

        panel.show(row,keepStrip:false,touchBar:nativeBar)
        precondition(row.bounds.width == panel.frame.width-20,"Full bar: \(row.frame) in \(String(describing:row.superview?.frame)), panel \(panel.frame)")

        // Expanded slider inside simulator
        var sliderBackCount = 0
        let simSlider = ExpandedNativeSliderTouchBarItem(
            identifier: .init("simulator.expandedSlider"),
            slider: NSSlider(frame: .zero),
            minimumSymbol: "speaker.fill",
            maximumSymbol: "speaker.wave.3.fill",
            onBack: { sliderBackCount += 1 }
        )
        let sliderBar = NSTouchBar()
        sliderBar.templateItems = [simSlider]
        sliderBar.defaultItemIdentifiers = [simSlider.identifier]
        panel.show(simSlider.view, keepStrip: false, touchBar: sliderBar)
        precondition(panel.isVisible && simSlider.view.bounds.width > 100)
        simSlider.backButton.performClick(nil)
        precondition(sliderBackCount == 1, "Expanded slider Back button must work inside simulator")

        // Pending click cancellation on clear() and exact clickCount semantics
        let multiItem = CustomButtonTouchBarItem(identifier: .init("simulator.multi"), title: "Multi")
        var multiSingle = 0
        var multiDouble = 0
        multiItem.actions = [
            ItemAction(trigger: .singleTap) { multiSingle += 1 },
            ItemAction(trigger: .doubleTap) { multiDouble += 1 }
        ]
        let multiRow = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 30))
        multiRow.addSubview(multiItem.view)
        multiItem.view.frame = NSRect(x: 0, y: 0, width: 100, height: 30)
        panel.show(multiRow, keepStrip: false, touchBar: nil)
        // Preview-only Studio mode must swallow clicks without firing live widget actions
        AppSettings.enableSimulatorForSessionOnly()
        AppSettings.setSimulatorModeForSessionOnly("notch")
        panel.setStudioKeepOpen(true)
        precondition(panel.isPreviewOnlyMode, "Studio keep-open preview must enter preview-only mode")
        click(.leftMouseDown, 9.0, clickCount: 1, targetView: multiItem.view)
        click(.leftMouseUp, 9.05, clickCount: 1, targetView: multiItem.view)
        RunLoop.current.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.05))
        precondition(multiSingle == 0 && multiDouble == 0, "Clicks during Studio preview mode must never fire widget actions")
        precondition(multiItem.view.accessibilityPerformPress(), "VoiceOver should still get an answer while editing")
        multiItem.view.accessibilityCustomActions()?.forEach { _ = $0.handler?() }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        precondition(multiSingle == 0 && multiDouble == 0, "VoiceOver must never run a widget while Studio shows an edit")
        panel.setStudioKeepOpen(false)
        precondition(!panel.isPreviewOnlyMode, "Leaving Studio preview must restore normal interactive mode")
        AppSettings.clearSessionOverrides()
        AppSettings.setSimulatorModeForSessionOnly("bottom")
        panel.show(multiRow, keepStrip: false, touchBar: nil)

        click(.leftMouseDown, 10, clickCount: 2, targetView: multiItem.view)
        click(.leftMouseUp, 10.05, clickCount: 2, targetView: multiItem.view)
        click(.leftMouseDown, 10.1, clickCount: 3, targetView: multiItem.view)
        click(.leftMouseUp, 10.15, clickCount: 3, targetView: multiItem.view)
        precondition(multiDouble == 1 && multiSingle == 0, "3rd rapid click must not re-fire doubleTap")
        click(.leftMouseDown, 11, clickCount: 1, targetView: multiItem.view)
        click(.leftMouseUp, 11.05, clickCount: 1, targetView: multiItem.view)
        panel.clear()
        RunLoop.current.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.12))
        precondition(multiSingle == 0, "Pending simulator click must be cancelled when simulator clears")

        // Simulator submenu (.group) must not inherit JSON button actions, and session-only simulator flag must not touch UserDefaults
        let savedSimDefault = UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.simulator")
        let savedEnabledDefault = UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.touchBarEnabled")
        AppSettings.enableSimulatorForSessionOnly()
        defer { AppSettings.clearSessionOverrides() }
        precondition(AppSettings.simulatorEnabled && AppSettings.touchBarEnabled)
        precondition((UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.simulator") as? Bool) == (savedSimDefault as? Bool),
                     "Session-only simulator override must not overwrite UserDefaults")
        precondition((UserDefaults.standard.object(forKey: "nz.caylum.touchbarstudio.touchBarEnabled") as? Bool) == (savedEnabledDefault as? Bool),
                     "Session-only touchBarEnabled override must not overwrite UserDefaults")
        let groupJSON = #"[{"type":"group","title":"Folder","studioId":"grp-1","action":"openUrl","url":"https://example.org","actions":[{"trigger":"singleTap","action":"openUrl","url":"https://example.org"}],"items":[{"type":"staticButton","title":"Child"}]}]"#.data(using: .utf8)!
        let groupDef = groupJSON.barItemDefinitions()![0]
        let controller = TouchBarController.shared
        let createdGroup = controller.createItem(forIdentifier: .init("simulator.group"), definition: groupDef) as? CustomButtonTouchBarItem
        precondition(createdGroup != nil && createdGroup!.actions.count == 1,
                     "Simulator .group button must only have its submenu action, never inherited JSON actions")
        let priorItems = controller.jsonItems
        controller.createAndUpdatePreset(newJsonItems: [groupDef])
        createdGroup?.callActions(for: .singleTap)
        precondition(controller.studioGroupPath == ["grp-1"] && controller.jsonItems.count == 2,
                     "Tapping a simulator group should enter its submenu with a leading Back button")
        controller.leaveSubmenu()
        precondition(controller.studioGroupPath.isEmpty && controller.jsonItems.count == 1,
                     "Leaving a simulator submenu should restore the parent layout")
        let draft = [["type":"staticButton", "title":"Draft"]]
        precondition(!controller.previewEditorLayout(draft), "Only a notch accepts editor previews")
        AppSettings.setSimulatorModeForSessionOnly("notch")
        precondition(controller.previewEditorLayout(draft))
        controller.enterSubmenu([groupDef], studioId: "preview-group")
        controller.leaveSubmenu()
        controller.enterSubmenu([groupDef], studioId: "nested-preview")
        RunLoop.current.run(until: Date().addingTimeInterval(3.35))
        precondition(controller.navigationStack.isEmpty && controller.studioGroupPath.isEmpty,
                     "Back must never restore a draft after a preview ends")
        precondition(controller.previewEditorLayout(draft))
        controller.createAndUpdatePreset(newJsonItems: [groupDef, groupDef])
        controller.endEditorPreview()
        precondition(controller.jsonItems.count == 2, "An applied layout supersedes the preview timer")
        print("PASS: notch previews restore after submenu navigation and respect an applied layout.")
        let timerJSON: [[String: Any]] = [["type": "pomodoro", "workTime": 600, "restTime": 300]]
        controller.createAndUpdatePreset(newJsonItems: try! JSONSerialization.data(withJSONObject: timerJSON).barItemDefinitions()!)
        let running = controller.items.values.first as! PomodoroBarItem
        func isRunning(_ item: PomodoroBarItem) -> Bool { item.notchReadout.detail != "Click to start" }
        precondition(!isRunning(running))
        running.actions.first { $0.trigger == .singleTap }.map { _ in running.callActions(for: .singleTap) }
        precondition(isRunning(running), "The timer should be running")
        precondition(controller.previewEditorLayout([timerJSON[0].merging(["studioId": "editor-id"]) { $1 }]))
        let previewed = controller.items.values.first as! PomodoroBarItem
        precondition(previewed !== running && isRunning(previewed), "A preview must show the timer that is already running")
        // One inside a group counts on its own, in the group and in Studio's look inside it.
        let nested: [[String: Any]] = timerJSON + [["type": "group", "title": "More", "items": timerJSON]]
        let saved = try! JSONSerialization.data(withJSONObject: nested).barItemDefinitions()!
        controller.createAndUpdatePreset(newJsonItems: saved)
        func timer() -> PomodoroBarItem { controller.items.values.compactMap { $0 as? PomodoroBarItem }.first! }
        let openGroup = controller.items.values.first { controller.itemDefinitions[$0.identifier]?.studioId == nil && !($0 is PomodoroBarItem) } as! CustomButtonTouchBarItem
        openGroup.callActions(for: .singleTap)
        precondition(controller.jsonItems.count == 2 && !isRunning(timer()), "A timer in a group must not share the one outside it")
        timer().callActions(for: .singleTap)
        precondition(isRunning(timer()))
        controller.leaveSubmenu()
        timer().callActions(for: .singleTap)
        precondition(!isRunning(timer()), "The one outside still answers to itself")
        precondition(controller.previewEditorLayout(timerJSON, isGroup: true, groupPlace: [0]))
        precondition(isRunning(timer()), "Studio shows the group's own timer")
        timer().callActions(for: .singleTap)
        controller.createAndUpdatePreset(newJsonItems: saved)
        timer().callActions(for: .singleTap)
        precondition(controller.previewEditorLayout([timerJSON[0].merging(["studioId": "editor-id"]) { $1 }]) && isRunning(timer()), "Looking inside a group must not change which timer is which")
        precondition(controller.previewEditorLayout([["type": "sleep"], timerJSON[0].merging(["studioId": "editor-id", "notchZone": "rightWing"]) { $1 }]))
        precondition(isRunning((controller.items.values.first { $0 is PomodoroBarItem } as! PomodoroBarItem)), "It is still running once it has been moved")
        previewed.callActions(for: .singleTap)
        controller.endEditorPreview()
        print("PASS: VoiceOver never runs a previewed widget, and a preview keeps a running timer.")
        AppSettings.setSimulatorModeForSessionOnly("bottom")
        controller.createAndUpdatePreset(newJsonItems: priorItems)
        controller.clearSimulatorIfPresent()

        precondition(SessionDesktop.addedIndex(before:["A","Fullscreen"],after:["A","B","Fullscreen"]) == 1)
        precondition(SessionDesktop.addedIndex(before:["Desktop"],after:["Desktop 1","Desktop 2"]) == 1)
        precondition(SessionDesktop.addedIndex(before:["Desktop","Safari"],after:["Desktop 1","Desktop 2","Safari"]) == 1)
        precondition(SessionDesktop.addedIndex(before:["Desktop"],after:["Desktop 1","Desktop 1"]) == nil)
        precondition(SessionDesktop.addedIndex(before:["A",""],after:["A","","B"]) == nil)
        precondition(SessionDesktop.addedIndex(before:["A"],after:["A","A"]) == nil)
        precondition(SessionDesktop.addedIndex(before:["A"],after:["A","B","C"]) == nil)
        precondition(SessionDesktop.isAddDesktopLabel("Add Desktop"))
        precondition(SessionDesktop.isAddDesktopLabel("add desktop"))
        precondition(!SessionDesktop.isAddDesktopLabel("Desktop 1"))
        precondition(!SessionDesktop.isAddDesktopLabel("Remove Desktop"))
        precondition(SessionDesktop.isNewWindowMenuItemTitle("New Window"))
        precondition(SessionDesktop.isNewWindowMenuItemTitle("New Finder Window"))
        precondition(SessionDesktop.isNewWindowMenuItemTitle("New Viewer Window"))
        precondition(!SessionDesktop.isNewWindowMenuItemTitle("New Private Window"))
        precondition(!SessionDesktop.isNewWindowMenuItemTitle("New Incognito Window"))
        precondition(!SessionDesktop.isNewWindowMenuItemTitle("New Message"))
        precondition(!SessionDesktop.isNewWindowMenuItemTitle("New Event"))
        precondition(!SessionDesktop.isNewWindowMenuItemTitle("New Tab"))
        precondition(LaunchSession.parse(["apps":[],"websites":[],"shortcut":"","newDesktop":true]) != nil)
        precondition(LaunchSession.parse(["apps":[],"websites":[],"shortcut":"","newDesktop":1]) == nil)

        // NotchApprovalHold ref-counting (nested begin/end and underflow safety)
        precondition(!NotchApprovalHold.isActive, "NotchApprovalHold must start inactive")
        NotchApprovalHold.begin()
        precondition(NotchApprovalHold.isActive, "NotchApprovalHold must be active after first begin()")
        NotchApprovalHold.begin()
        precondition(NotchApprovalHold.isActive, "NotchApprovalHold must stay active after nested begin()")
        NotchApprovalHold.end()
        precondition(NotchApprovalHold.isActive, "NotchApprovalHold must stay active until all holds end")
        NotchApprovalHold.end()
        precondition(!NotchApprovalHold.isActive, "NotchApprovalHold must become inactive after matching end()")
        NotchApprovalHold.end()
        precondition(!NotchApprovalHold.isActive, "Extra NotchApprovalHold.end() must not underflow")
        NotchApprovalHold.begin()
        precondition(NotchApprovalHold.isActive, "NotchApprovalHold must activate immediately after extra end()")
        NotchApprovalHold.end()
        precondition(!NotchApprovalHold.isActive)

        // NotchCollapsePolicy deterministic resolution & activity tier ordering
        precondition(NotchActivityKind.idleBar < .quickPopover &&
                     NotchActivityKind.quickPopover < .clipboardAndFiles &&
                     NotchActivityKind.clipboardAndFiles < .textInput &&
                     NotchActivityKind.textInput < .cameraPreview,
                     "NotchActivityKind Comparable order must match increasing collapseDelay")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext()) == .collapseAfter(0.85),
                     "Bare idle notch outside pointer must collapse after 0.85s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .quickPopover)) == .collapseAfter(1.6),
                     "Quick popover outside pointer must collapse after 1.6s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .clipboardAndFiles)) == .collapseAfter(3.2),
                     "Clipboard / File Shelf popover outside pointer must collapse after 3.2s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .textInput)) == .collapseAfter(5.0),
                     "Text input popover outside pointer must collapse after 5.0s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .cameraPreview)) == .collapseAfter(8.0),
                     "Camera preview popover outside pointer must collapse after 8.0s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(hasRecentFileActivity: true)) == .collapseAfter(3.2),
                     "Recent file activity on bare bar must extend collapse delay to 3.2s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(wasSummonedByHotkeyRecently: true)) == .collapseAfter(2.5),
                     "Recent hotkey summon on bare bar must give at least 2.5s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .textInput, wasSummonedByHotkeyRecently: true)) == .collapseAfter(5.0),
                     "Recent hotkey summon must not shorten a longer popover activity delay")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .quickPopover, hasRecentFileActivity: true)) == .collapseAfter(3.2),
                     "Recent file activity must extend a quick popover delay to 3.2s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(explicitRevealRemaining: 3.0)) == .collapseAfter(3.0),
                     "Explicit reveal remaining time must raise bare collapse delay to 3.0s")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .cameraPreview, explicitRevealRemaining: 3.0)) == .collapseAfter(8.0),
                     "Explicit reveal remaining time must not shorten a longer camera preview delay")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isPinned: true, activePopoverActivity: .cameraPreview)) == .hold,
                     "Hold conditions must override camera preview collapse delay")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isPointerInsideInteractiveSurface: true, activePopoverActivity: .cameraPreview)) == .hold,
                     "Pointer inside interactive surface must override camera preview collapse delay")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isPointerInsideInteractiveSurface: true, activePopoverActivity: .idleBar)) == .hold,
                     "Pointer inside interactive surface must hold notch open")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isPinned: true)) == .hold,
                     "Pinned notch must hold open")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(heldOpenForStudio: true)) == .hold,
                     "Studio keep-open hold must prevent collapse")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isHoldingForApproval: true)) == .hold,
                     "Approval hold must prevent collapse")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isTrackingControl: true)) == .hold,
                     "Tracking a control must hold notch open")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isExpandedSlider: true)) == .hold,
                     "Expanded slider must hold notch open")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isActivelyTyping: true)) == .hold,
                     "Active typing must hold notch open")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(isFileDragActive: true)) == .hold,
                     "Active file drag must hold notch open")
        precondition(NotchCollapsePolicy.resolve(NotchCollapseContext(activePopoverActivity: .quickPopover, hasPendingPopover: true, explicitRevealRemaining: 3.0)) == .hold,
                     "Pending async popover must hold notch open")
        precondition(NotchCollapsePolicy.resolveBaseDelay(NotchCollapseContext(explicitRevealRemaining: 3.0)) == .collapseAfter(0.85),
                     "resolveBaseDelay must ignore explicitRevealRemaining so timer planning tracks categorical tiers")

        // NotchCollapsePolicy.nextTimerPlan deterministic state-machine checks
        // 1. Repeated mouse moves outside the notch never postpone a running 0.85s or 8.0s deadline
        precondition(NotchCollapsePolicy.nextTimerPlan(now: 0.0, baseDelay: 0.85, minimumDeadline: 0, existingDeadline: nil, existingBaseDelay: nil) == .arm(deadline: 0.85, baseDelay: 0.85),
                     "Initial idle arm must target now + 0.85s")
        for t in [0.2, 0.4, 0.6, 0.8] {
            precondition(NotchCollapsePolicy.nextTimerPlan(now: t, baseDelay: 0.85, minimumDeadline: 0, existingDeadline: 0.85, existingBaseDelay: 0.85) == .keepExisting(baseDelay: 0.85),
                         "Repeated mouse move at t=\(t) must keep existing 0.85s deadline")
            precondition(NotchCollapsePolicy.nextTimerPlan(now: t, baseDelay: 8.0, minimumDeadline: 0, existingDeadline: 8.0, existingBaseDelay: 8.0) == .keepExisting(baseDelay: 8.0),
                         "Repeated mouse move at t=\(t) must keep existing 8.0s deadline")
        }
        // 2. Explicit 3.0s reveal is never shortened by mouse moves, and extends when minimumDeadline increases to 5.0s
        precondition(NotchCollapsePolicy.nextTimerPlan(now: 0.2, baseDelay: 0.85, minimumDeadline: 3.0, existingDeadline: 3.0, existingBaseDelay: 0.85) == .keepExisting(baseDelay: 0.85),
                     "Mouse move at t=0.2 must not shorten or postpone an explicit 3.0s reveal")
        precondition(NotchCollapsePolicy.nextTimerPlan(now: 0.2, baseDelay: 0.85, minimumDeadline: 5.0, existingDeadline: 3.0, existingBaseDelay: 0.85) == .arm(deadline: 5.0, baseDelay: 0.85),
                     "New reveal pushing minimumDeadline to 5.0s must extend existing 3.0s deadline")
        // 3. Opening a .quickPopover (1.6s) at t=2.0 during a 3.0s reveal arms deadline 3.6s
        precondition(NotchCollapsePolicy.nextTimerPlan(now: 2.0, baseDelay: 1.6, minimumDeadline: 3.0, existingDeadline: 3.0, existingBaseDelay: 0.85) == .arm(deadline: 3.6, baseDelay: 1.6),
                     "Opening .quickPopover at t=2.0 during a 3.0s reveal must arm deadline 3.6s with baseDelay 1.6s")
        // 4. Closing a .cameraPreview (8.0s) popover at t=1.0 tightens to 1.85s, then mouse moves keep it
        precondition(NotchCollapsePolicy.nextTimerPlan(now: 1.0, baseDelay: 0.85, minimumDeadline: 0, existingDeadline: 8.0, existingBaseDelay: 8.0) == .arm(deadline: 1.85, baseDelay: 0.85),
                     "Closing .cameraPreview at t=1.0 must tighten deadline from 8.0s to 1.85s")
        for t in [1.2, 1.4] {
            precondition(NotchCollapsePolicy.nextTimerPlan(now: t, baseDelay: 0.85, minimumDeadline: 0, existingDeadline: 1.85, existingBaseDelay: 0.85) == .keepExisting(baseDelay: 0.85),
                         "Mouse move at t=\(t) after tightening must keep existing 1.85s deadline")
        }

        // NotchPopoverRegistry unit tests on an isolated instance (shared singleton remains clean)
        final class MockShownPopover: NSPopover {
            var mockShown: Bool
            var didClose = false
            init(isShown: Bool = true) {
                self.mockShown = isShown
                super.init()
            }
            required init?(coder: NSCoder) { fatalError("unused") }
            override var isShown: Bool { mockShown }
            override func close() {
                mockShown = false
                didClose = true
            }
        }
        let registry = NotchPopoverRegistry()
        precondition(!registry.hasPendingPopover, "Fresh registry must have no pending popovers")
        registry.beginPendingPopover()
        precondition(registry.hasPendingPopover, "beginPendingPopover must activate pending hold")
        registry.beginPendingPopover()
        registry.endPendingPopover()
        precondition(registry.hasPendingPopover, "Nested pending popover hold must stay active until balanced")
        registry.endPendingPopover()
        precondition(!registry.hasPendingPopover, "Balanced endPendingPopover must clear pending hold")
        registry.endPendingPopover()
        precondition(!registry.hasPendingPopover, "Extra endPendingPopover must not underflow")
        registry.beginPendingPopover()
        precondition(registry.hasPendingPopover, "beginPendingPopover must activate immediately after extra end")
        registry.endPendingPopover()
        precondition(!registry.hasPendingPopover)

        // Typing grace requires a shown popover and expires at 2.5s
        registry.recordTypingActivity()
        let typingAfterNone = CFAbsoluteTimeGetCurrent()
        precondition(!registry.isActivelyTyping(now: typingAfterNone),
                     "isActivelyTyping must be false when no popover is shown")
        precondition(registry.remainingTypingHold(now: typingAfterNone) == nil,
                     "remainingTypingHold must be nil when no popover is shown")

        let scratchpadPopover = MockShownPopover(isShown: true)
        registry.register(scratchpadPopover, activity: .textInput)
        let typingStart = CFAbsoluteTimeGetCurrent()
        registry.recordTypingActivity()
        let typingEnd = CFAbsoluteTimeGetCurrent()
        precondition(registry.isActivelyTyping(now: typingEnd),
                     "isActivelyTyping must be true immediately after typing with a shown popover")
        precondition(registry.isActivelyTyping(now: typingStart + 2.4),
                     "isActivelyTyping must remain true before 2.5s boundary")
        precondition(!registry.isActivelyTyping(now: typingEnd + 2.5),
                     "isActivelyTyping must expire at 2.5s boundary")
        precondition(registry.remainingTypingHold(now: typingEnd + 2.5) == nil,
                     "remainingTypingHold must be nil at or past 2.5s boundary")

        // Unregistering the last shown popover clears lastTypingAt so typing does not leak
        registry.unregister(scratchpadPopover)
        let quickPopover = MockShownPopover(isShown: true)
        registry.register(quickPopover, activity: .quickPopover)
        precondition(!registry.isActivelyTyping(now: typingEnd),
                     "Unregistering the last shown popover must clear lastTypingAt")

        // Read-only getters must not delete live popovers that temporarily report isShown == false
        quickPopover.mockShown = false
        precondition(!registry.hasShownPopover && registry.longestActiveActivity == nil,
                     "Hidden popover must not count as shown")
        quickPopover.mockShown = true
        precondition(registry.hasShownPopover && registry.longestActiveActivity == .quickPopover,
                     "Read-only getters must not evict live non-nil popovers")
        registry.unregister(quickPopover)
        precondition(!registry.hasShownPopover)

        // closeAllPopovers() must clear hasShownPopover & isActivelyTyping and invoke close() on shown popovers
        let closeTarget = MockShownPopover(isShown: true)
        registry.register(closeTarget, activity: .textInput)
        registry.recordTypingActivity()
        let closeTypingAt = CFAbsoluteTimeGetCurrent()
        precondition(registry.hasShownPopover && registry.isActivelyTyping(now: closeTypingAt),
                     "Registered shown popover with recent typing must report shown and actively typing")
        registry.closeAllPopovers()
        precondition(closeTarget.didClose && !closeTarget.isShown,
                     "closeAllPopovers() must invoke close() on shown popovers")
        precondition(!registry.hasShownPopover,
                     "closeAllPopovers() must clear hasShownPopover")
        precondition(!registry.isActivelyTyping(now: closeTypingAt),
                     "closeAllPopovers() must clear isActivelyTyping")

        // File activity grace expires at 6.0s
        let fileStart = CFAbsoluteTimeGetCurrent()
        registry.recordFileActivity()
        let fileEnd = CFAbsoluteTimeGetCurrent()
        precondition(registry.hasRecentFileActivity(now: fileEnd),
                     "hasRecentFileActivity must be true immediately after file activity")
        precondition(registry.hasRecentFileActivity(now: fileStart + 5.9),
                     "hasRecentFileActivity must remain true before 6.0s boundary")
        precondition(!registry.hasRecentFileActivity(now: fileEnd + 6.0),
                     "hasRecentFileActivity must expire at 6.0s boundary")

        // 1. NotchPopoverRegistry single-popover exclusivity & re-entrant unregister safety
        final class ReentrantMockPopover: NSPopover {
            var mockShown = true
            var didClose = false
            var onClose: (() -> Void)?
            override var isShown: Bool { mockShown }
            override func close() {
                mockShown = false
                didClose = true
                onClose?()
            }
        }
        let firstPop = ReentrantMockPopover()
        let secondPop = ReentrantMockPopover()
        firstPop.onClose = { [weak registry, weak firstPop] in
            if let firstPop { registry?.unregister(firstPop) }
        }
        registry.register(firstPop, activity: .textInput)
        precondition(registry.hasShownPopover && registry.longestActiveActivity == .textInput)
        registry.register(secondPop, activity: .quickPopover)
        precondition(firstPop.didClose && !firstPop.isShown,
                     "Registering a second popover must close the previously shown popover")
        precondition(secondPop.isShown && registry.hasShownPopover && registry.longestActiveActivity == .quickPopover,
                     "Re-entrant unregister from closing the first popover must preserve the newly registered popover")
        registry.unregister(secondPop)

        // 2. BrimColorFormat WCAG 2.1 contrast ratio & badge thresholds
        let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let maxContrast = BrimColorFormat.contrastRatio(white, black)
        precondition(abs(maxContrast - 21.0) < 0.05, "White on black contrast must be 21:1, got \(maxContrast)")
        precondition(BrimColorFormat.wcagBadge(for: maxContrast).label == "AAA")
        precondition(BrimColorFormat.wcagBadge(for: 4.6).label == "AA")
        precondition(BrimColorFormat.wcagBadge(for: 3.2).label == "AA Large")
        precondition(BrimColorFormat.wcagBadge(for: 2.1).label == "Fail")
        // Verify WCAG 2.1 0.04045 sRGB threshold (channel = 0.04 stays linear: 0.04 / 12.92)
        let darkGray = NSColor(srgbRed: 0.04, green: 0.04, blue: 0.04, alpha: 1)
        let expectedLum = 0.04 / 12.92
        precondition(abs(BrimColorFormat.relativeLuminance(of: darkGray) - expectedLum) < 1e-6,
                     "relativeLuminance must use WCAG 2.1 0.04045 linear threshold")

        // 3. BrimQuickConverter CSS px <-> rem / em (default 16px and custom 10px root)
        let savedRootPx = BrimQuickConverter.cssRootPx
        defer { BrimQuickConverter.cssRootPx = savedRootPx }
        BrimQuickConverter.cssRootPx = 16
        let pxToRem16 = BrimQuickConverter.evaluate("24px to rem")
        precondition(pxToRem16?.result.contains("1.5") == true, "24px at 16px root must be 1.5 rem, got \(pxToRem16?.result ?? "nil")")
        let remToPx16 = BrimQuickConverter.evaluate("2rem to px")
        precondition(remToPx16?.result.contains("32") == true, "2rem at 16px root must be 32 px, got \(remToPx16?.result ?? "nil")")
        BrimQuickConverter.cssRootPx = 10
        let pxToRem10 = BrimQuickConverter.evaluate("25px to rem")
        precondition(pxToRem10?.result.contains("2.5") == true, "25px at 10px root must be 2.5 rem, got \(pxToRem10?.result ?? "nil")")

        // 4. NotchClipSmartActions URL tracking parameter stripping
        let dirtyURL = "https://example.com/post?id=42&utm_source=twitter&utm_medium=social&fbclid=abc123&gclid=xyz&keep=yes#section"
        let cleanedURL = NotchClipSmartActions.strippingTrackingParams(from: dirtyURL)
        precondition(cleanedURL == "https://example.com/post?id=42&keep=yes#section",
                     "Tracking params must be stripped while preserving non-tracking query & fragment, got \(cleanedURL ?? "nil")")
        precondition(NotchClipSmartActions.strippingTrackingParams(from: "https://example.com/clean?id=7") == nil,
                     "Clean URL without tracking params should return nil")

        // 5. RunawayAppSampler sustained CPU threshold & gap continuity reset
        let s0 = RunawayAppSampler.updateSustainedStart(previousStart: nil, lastSampleAt: nil, now: 100.0, isOverThreshold: true)
        precondition(s0 == 100.0 && !RunawayAppSampler.isSustained(since: s0, now: 105.0),
                     "Single spike at 5s must not be marked sustained before 12s")
        let s1 = RunawayAppSampler.updateSustainedStart(previousStart: s0, lastSampleAt: 105.0, now: 113.0, isOverThreshold: true)
        precondition(s1 == 100.0 && RunawayAppSampler.isSustained(since: s1, now: 113.0),
                     "Continuous spike across 13s must be marked sustained")
        let sAfterGap = RunawayAppSampler.updateSustainedStart(previousStart: s1, lastSampleAt: 113.0, now: 200.0, isOverThreshold: true)
        precondition(sAfterGap == 200.0 && !RunawayAppSampler.isSustained(since: sAfterGap, now: 200.0),
                     "Spike after >30s idle gap must reset sustained start timestamp")
        let sDropped = RunawayAppSampler.updateSustainedStart(previousStart: s1, lastSampleAt: 113.0, now: 115.0, isOverThreshold: false)
        precondition(sDropped == nil, "Dropping below threshold must clear sustained start")

        // 6. WindowSnapBarItem thirds (zero-gap at width=1001), two-thirds, and nextDisplay
        let oddVisible = CGRect(x: 0, y: 25, width: 1001, height: 900)
        let left3 = WindowSnapBarItem.computeTargetFrame(action: .leftThird, currentSize: .zero, visibleFrame: oddVisible)
        let mid3 = WindowSnapBarItem.computeTargetFrame(action: .centerThird, currentSize: .zero, visibleFrame: oddVisible)
        let right3 = WindowSnapBarItem.computeTargetFrame(action: .rightThird, currentSize: .zero, visibleFrame: oddVisible)
        precondition(left3.maxX == mid3.minX && mid3.maxX == right3.minX && right3.maxX == oddVisible.maxX,
                     "Thirds must tile visible frame with zero gaps: \(left3), \(mid3), \(right3)")
        let left23 = WindowSnapBarItem.computeTargetFrame(action: .leftTwoThirds, currentSize: .zero, visibleFrame: oddVisible)
        let right23 = WindowSnapBarItem.computeTargetFrame(action: .rightTwoThirds, currentSize: .zero, visibleFrame: oddVisible)
        precondition(left23.maxX == right3.minX && right23.minX == left3.maxX && right23.maxX == oddVisible.maxX,
                     "Two-thirds presets must align cleanly with third boundaries")
        let srcDisplay = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let dstDisplay = CGRect(x: 1440, y: 0, width: 2560, height: 1415)
        let moved = WindowSnapBarItem.computeNextDisplayFrame(
            currentFrame: CGRect(x: 144, y: 125, width: 720, height: 437.5),
            sourceVisible: srcDisplay,
            destinationVisible: dstDisplay
        )
        precondition(moved.minX >= dstDisplay.minX && moved.maxX <= dstDisplay.maxX &&
                     moved.minY >= dstDisplay.minY && moved.maxY <= dstDisplay.maxY &&
                     abs(moved.width - 1280) <= 1,
                     "nextDisplay must move and proportionally scale window inside destination visible frame: \(moved)")
        // Moves a window of another app when one is given, because an app cannot do this to itself.
        if let app = ProcessInfo.processInfo.environment["BRIM_SNAP_PID"].flatMap(pid_t.init) {
            for action in [WindowSnapBarItem.SnapAction.leftHalf, .rightThird, .center] {
                var result: Bool?
                WindowSnapBarItem.checkSnap(of: app, action: action) { result = $0 }
                let limit = Date().addingTimeInterval(5)
                while result == nil, Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
                precondition(result == true, "Snapping must move the window: \(action)")
            }
            print("PASS: Window Snap moved another app's window.")
        }

        print("PASS: simulator placement, width presets (1004/861), strip clamping, expanded slider, submenu isolation, pending click cancellation, approval hold ref-counting, collapse policy engine, popover registry, widget unit checks (WCAG, CSS convert, URL strip, CPU guard, WindowSnap), and new Space detection.")
    }

    static func runNativeSliderChecks() {
        let selected = BrightnessDisplaySelection.builtInDisplay(from: [101, 202, 303]) { $0 == 202 }
        precondition(selected == 202, "Brightness selection should choose the active built-in display")
        precondition(BrightnessDisplaySelection.builtInDisplay(from: [101, 303]) { _ in false } == nil,
                     "Brightness selection should report no built-in display when none is present")

        _ = NSApplication.shared
        checkSimulator()
        NotchPieceChecks.run()
        let fakeSlider = NSSlider(frame: .zero)
        var backCount = 0
        let item = ExpandedNativeSliderTouchBarItem(
            identifier: .init("test.expandedSlider"),
            slider: fakeSlider,
            minimumSymbol: "sun.min.fill",
            maximumSymbol: "sun.max.fill",
            onBack: { backCount += 1 }
        )
        item.view.layoutSubtreeIfNeeded()
        precondition(item.sliderRow.arrangedSubviews.count == 3,
                     "Expanded slider should contain minimum endpoint, slider, and maximum endpoint")
        precondition(item.sliderRow.arrangedSubviews[0] is NSImageView &&
                     item.sliderRow.arrangedSubviews[1] === fakeSlider &&
                     item.sliderRow.arrangedSubviews[2] is NSImageView,
                     "Expanded slider endpoints should flank the native slider")
        precondition(abs(item.sliderRow.frame.midX - StudioLayout.width / 2) < 1,
                     "Expanded slider should be centered in the full-width Touch Bar item")
        precondition(item.backButton.frame.minX >= 11,
                     "Expanded slider Back button should remain at the leading edge")
        item.backButton.performClick(nil)
        precondition(backCount == 1, "Expanded slider Back button should invoke its callback once")
        print("PASS: built-in display selection, no-display handling, centered slider endpoints and Back callback.")
    }

    static func run(path: String) throws {
        _ = NSApplication.shared
        TouchBarController.registerNavigationControls(dismiss:{},back:{})
        let data = try Data(contentsOf:URL(fileURLWithPath:path))
        let fixtures = try JSONSerialization.jsonObject(with:data) as! [[String:Any]]
        var activeCount = 0
        let disabled: Set<String> = ["appleScriptTitledButton","shellScriptTitledButton","memoryButton","activeAppButton","swipe"]
        for fixture in fixtures {
            let key = fixture["key"] as! String
            let items = fixture["items"] as! [[String:Any]]
            let safe = StudioStore.shared.safeItems(items)
            precondition(safe.isEmpty == disabled.contains(key),"Unexpected filtering: \(key)")
            if safe.isEmpty { continue }
            precondition(StudioStore.shared.validates(items), "The editor must be able to save every palette control: \(key)")
            let encoded = try JSONSerialization.data(withJSONObject:safe)
            let definitions = encoded.barItemDefinitions()
            precondition(definitions?.count == 1,"Could not decode \(key)")
            if case let .staticButton(title) = definitions![0].type { precondition(title != "unknown","Unknown control: \(key)") }
            let shortcuts: [String:(Int,[String])] = ["spotlight":(49,["command"]),"captureArea":(21,["command","shift"]),
                                                      "missionControl":(126,["control"]),"appWindows":(125,["control"])]
            if let expected = shortcuts[key] {
                guard let button = definitions?.first, let action = button.actions.first,
                      case let .modifiedKeyPress(code, modifiers) = action.value,
                      case let .image(source)? = button.additionalParameters[.image] else { fatalError("Missing shortcut action or image: \(key)") }
                precondition(code == expected.0 && modifiers == expected.1 && source.image != nil)
            }
            if key == "systemMonitor" {
                guard case let .systemMonitor(metrics) = definitions![0].type else { preconditionFailure("System Monitor should decode to its native type") }
                precondition(metrics == ["cpu","gpu","memory","temperature"], "System Monitor defaults should retain fixed metric order")
            }
            activeCount += 1
        }
        precondition(Data("[invalid".utf8).barItemDefinitions() == nil)
        precondition(Data([0xff,0xfe]).barItemDefinitions() == nil)
        let custom = Data("[{\"type\":\"volumeUp\",\"title\":\"Louder\",\"align\":\"right\"}]".utf8).barItemDefinitions()![0]
        precondition(custom.align == .right)
        runSystemMetricsChecks()
        print("PASS: \(fixtures.count) palette defaults audited; \(activeCount) retained controls decode, all offered controls are supported.")
        guard CommandLine.arguments.contains("--include-widgets") else { return }
        _ = NSApplication.shared
        let time = TimeTouchBarItem(identifier:.init("test.time"),formatTemplate:"HH:mm")
        precondition(time.title.count == 5 && time.title.contains(":"))
        let battery = BatteryBarItem(identifier:.init("test.battery"))
        precondition(!battery.title.isEmpty)
        let timer = PomodoroBarItem(identifier:.init("test.timer"),workTime:1500,restTime:300)
        precondition(timer.title == "Focus" && timer.image != nil)
        let cpu = CPUBarItem(identifier:.init("test.cpu"),refreshInterval:60)
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        precondition(cpu.title.contains("%"))
        runSystemMetricsChecks()
        let board = BoardTemperatureBarItem(identifier:.init("test.board"))
        precondition(board.title == "Board —" && board.image != nil)
        precondition(SystemMetrics.monitorSubscriberCount == 0, "Unavailable board-only item must not start hardware sampling")
        let emptyMonitor = SystemMonitorBarItem(identifier:.init("test.empty-system-monitor"),metrics:[])
        precondition(emptyMonitor.title.isEmpty && emptyMonitor.image != nil)
        precondition(SystemMetrics.monitorSubscriberCount == 0 && !SystemMetrics.isSampling,
                     "An icon-only System Monitor does not start the shared sampler")
        let ram = RAMUsageBarItem(identifier:.init("test.ram"))
        let gpu = GPUUsageBarItem(identifier:.init("test.gpu"))
        let temperature = CPUTemperatureBarItem(identifier:.init("test.cpu-temperature"))
        precondition(SystemMetrics.monitorSubscriberCount == 3, "RAM, GPU, and CPU temperature items should share one active sampler")
        precondition(SystemMetrics.monitorSubscriberCount(for: .ram) == 1 && SystemMetrics.monitorSubscriberCount(for: .gpu) == 1 && SystemMetrics.monitorSubscriberCount(for: .cpuTemperature) == 1)
        let combined = SystemMonitorBarItem(identifier:.init("test.system-monitor"),metrics:["temperature","memory","gpu","cpu"])
        let iconOnly = SystemMonitorBarItem(identifier:.init("test.system-monitor-empty"),metrics:[])
        let gpuOnly = SystemMonitorBarItem(identifier:.init("test.system-monitor-gpu-only"),metrics:["gpu"])
        precondition(SystemMetrics.monitorSubscriberCount == 8, "The combined and GPU-only controls subscribe only for their selected readings")
        precondition(SystemMetrics.monitorSubscriberCount(for:.cpu) == 1)
        precondition(SystemMetrics.monitorSubscriberCount(for:.gpu) == 3)
        precondition(SystemMetrics.monitorSubscriberCount(for:.ram) == 2 && SystemMetrics.monitorSubscriberCount(for:.cpuTemperature) == 2)
        RunLoop.current.run(until:Date().addingTimeInterval(2.2))
        precondition(ram.title == "—" || ram.title.range(of: #"^(100|[0-9]{1,2})%$"#, options: .regularExpression) != nil, "RAM widget should show a percentage without a text prefix")
        precondition(gpu.title == "—" || gpu.title.range(of: #"^(100|[0-9]{1,2})%$"#, options: .regularExpression) != nil, "GPU widget must show a bounded percentage or unavailable without a prefix")
        precondition(temperature.title == "—" || temperature.title.range(of: #"^(130|[0-9]{1,2})°C$"#, options: .regularExpression) != nil, "CPU temperature must show a bounded Tp/Te reading or unavailable without a prefix")
        precondition(combined.title.range(of:#"^((100|[0-9]{1,2})%|—)( · ((100|[0-9]{1,2})%|—)){2} · ((130|[0-9]{1,2})°C|—)$"#,options:.regularExpression) != nil,
                     "System Monitor shows one icon and selected readings in CPU, GPU, memory, temperature order")
        precondition(combined.view.toolTip?.contains("CPU usage") == true && combined.view.toolTip?.contains("Memory usage") == true)
        precondition(iconOnly.title.isEmpty && iconOnly.image != nil)
        precondition(combined.studioNaturalContentWidth > max(ram.studioNaturalContentWidth,gpu.studioNaturalContentWidth),
                     "The combined view should grow to fit all selected values")
        precondition(board.title == "Board —", "No unidentified temperature sensor may be presented as motherboard temperature")
        precondition(ram.studioNaturalContentWidth > 0 && gpu.studioNaturalContentWidth > 0 && temperature.studioNaturalContentWidth > 0 && board.studioNaturalContentWidth > 0)
        print("SYSTEM METRIC SELF-TEST: RAM \(ram.title), GPU \(gpu.title), CPU temperature \(temperature.title), \(board.title); combined \(combined.title)")
        let slider = VolumeViewController(identifier:.init("test.volume"))
        precondition((0...100).contains(slider.sliderItem.doubleValue))
        print("PASS: RAM, GPU, and CPU temperature widgets read local metrics through the shared sampler; board sensor absence stays explicit; metric format and live widths pass.")
        print("PASS: clock, battery, CPU, focus timer and volume slider initialize with local data; malformed input returns an error without crashing.")
        print("NOT TESTED: physical taps, keyboard delivery, hardware changes, external services, Automation and private system toggles.")
    }

    private static func runSystemMetricsChecks() {
        let cleaned = StudioStore.shared.safeItems([
            ["type":"resolveNumericDial"], ["type":"lightroomDial"],
            ["type":"group", "items":[
                ["type":"staticButton","matchAppId":"com.blackmagic-design.DaVinciResolve"],
                ["type":"staticButton","matchAppId":"com.adobe.LightroomClassicCC7"],
                ["type":"play"]
            ]]
        ])
        precondition(cleaned.count == 1)
        let retained = cleaned.first?["items"] as? [[String:Any]]
        precondition(retained?.count == 1 && retained?.first?["type"] as? String == "play")
        let legacy = Data("[{\"type\":\"cpu\"},{\"type\":\"ramUsage\"},{\"type\":\"gpuUsage\"},{\"type\":\"cpuTemperature\"}]".utf8).barItemDefinitions()
        precondition(legacy?.count == 4)
        if let legacy {
            precondition(legacy.map { $0.type.identifierBase } == [
                "com.toxblh.mtmr.cpu.","com.toxblh.mtmr.ramUsage.","com.toxblh.mtmr.gpuUsage.","com.toxblh.mtmr.cpuTemperature.",
            ], "Existing separate metric definitions must continue to decode")
        }
        let appWidgets = Data("[{\"type\":\"appButton\",\"bundleId\":\"com.apple.Safari\",\"showLabel\":true},{\"type\":\"appBlock\",\"apps\":[\"com.apple.Safari\",\"com.apple.Notes\"],\"autoResize\":true},{\"type\":\"windowSnap\",\"mode\":\"strip\"},{\"type\":\"micMute\"},{\"type\":\"audioOutput\"},{\"type\":\"quickShortcut\",\"shortcut\":\"Focus\",\"title\":\"Focus\"}]".utf8).barItemDefinitions()
        precondition(appWidgets?.count == 6, "App, App Block, WindowSnap, MicMute, AudioOutput, and QuickShortcut widgets should decode")
        if let appWidgets {
            precondition(appWidgets.map { $0.type.identifierBase } == [
                "com.toxblh.mtmr.appButton.", "com.toxblh.mtmr.appBlock.",
                "com.toxblh.mtmr.windowSnap.", "com.toxblh.mtmr.micMute.",
                "com.toxblh.mtmr.audioOutput.", "com.toxblh.mtmr.quickShortcut."
            ])
        }
        let monitor = Data("[{\"type\":\"systemMonitor\",\"metrics\":[\"temperature\",\"gpu\"]}]".utf8).barItemDefinitions()
        if let decoded = monitor?.first?.type {
            if case let .systemMonitor(metrics) = decoded {
                precondition(metrics == ["gpu","temperature"], "System Monitor selections decode in fixed display order")
            } else { preconditionFailure("System Monitor definition should decode") }
        } else { preconditionFailure("System Monitor definition should decode") }
        precondition(SystemMetrics.cpuPercent(previous:[2,5,8,1],current:[4,7,12,1]) == 50)
        precondition(SystemMetrics.cpuPercent(previous:[UInt32.max,0,0,0],current:[0,0,0,0]) == 100)
        precondition(SystemMetrics.cpuPercent(previous:[1,2,3,4],current:[1,2,3,4]) == nil)
        precondition(SystemMetrics.cpuPercent(previous:[1,2,3],current:[2,3,4]) == nil)
        precondition(SystemMetrics.cpuUsageLabel(57.3) == "57%")
        precondition(SystemMetrics.cpuUsageLabel(57.5) == "58%")
        precondition(SystemMetrics.cpuUsageLabel(99.6) == "100%")
        precondition(SystemMetrics.cpuUsageLabel(nil) == "—")
        precondition(SystemMetrics.cpuUsageLabel(.nan) == "—" && SystemMetrics.cpuUsageLabel(.infinity) == "—")
        precondition(SystemMetrics.cpuUsageLabel(-1) == "—" && SystemMetrics.cpuUsageLabel(101) == "—")
        precondition(SystemMetrics.ramPercent(used: nil, total: 100) == nil)
        precondition(SystemMetrics.ramPercent(used: 0, total: 100) == 0)
        precondition(SystemMetrics.ramPercent(used: 1, total: 4) == 25)
        precondition(SystemMetrics.ramPercent(used: 200, total: 100) == 100)
        precondition(SystemMetrics.ramPercent(used: 1, total: 0) == nil)
        precondition(SystemMetrics.gpuPercent(nil) == nil)
        precondition(SystemMetrics.gpuPercent(.nan) == nil && SystemMetrics.gpuPercent(.infinity) == nil)
        precondition(SystemMetrics.gpuPercent(-1) == nil && SystemMetrics.gpuPercent(101) == nil)
        precondition(SystemMetrics.gpuPercent(0) == 0 && SystemMetrics.gpuPercent(100) == 100)
        precondition(SystemMetrics.unsupportedBoardLabel == "Board —")
        precondition(SystemMetrics.cpuTemperatureLabel(nil) == "CPU —")
        precondition(SystemMetrics.cpuTemperatureLabel(.nan) == "CPU —" && SystemMetrics.cpuTemperatureLabel(.infinity) == "CPU —")
        precondition(SystemMetrics.cpuTemperatureLabel(0) == "CPU —", "uninitialized zero must remain unavailable")
        precondition(SystemMetrics.cpuTemperatureLabel(-1) == "CPU —" && SystemMetrics.cpuTemperatureLabel(131) == "CPU —")
        precondition(SystemMetrics.cpuTemperatureLabel(56.7) == "CPU 57°C")
        precondition(SystemMetrics.ramUsedBytes(internalPages: 100, purgeablePages: 20, wiredPages: 30, compressedPages: 10, pageSize: 4096) == 491_520)
        precondition(SystemMetrics.ramUsedBytes(internalPages: 10, purgeablePages: 11, wiredPages: 0, compressedPages: 0, pageSize: 4096) == nil)
        precondition(SystemMetrics.ramUsedBytes(internalPages: 1, purgeablePages: 0, wiredPages: 0, compressedPages: 0, pageSize: 0) == nil)
        print("PASS: system metric calculations clamp invalid data and show explicit unavailable sensor values.")
    }

    static func renderNativeAudit(to outputPath: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let outputURL = URL(fileURLWithPath: outputPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        } catch {
            print("FAIL: could not create native audit directory \(outputPath): \(error.localizedDescription)")
            return
        }

        let darkAqua = NSAppearance(named: .darkAqua)
        let originalPalette = NotchPalette.current
        let originalNotchStyle = AppSettings.simulatorNotchStyle
        let originalLook = AppSettings.notchLook
        AppSettings.notchLook = NotchLook.classic.rawValue
        let originalSimWidth = UserDefaults.standard.object(forKey: "studio.simulatorWidth")
        defer {
            NotchPalette.current = originalPalette
            AppSettings.simulatorNotchStyle = originalNotchStyle
            AppSettings.notchLook = originalLook
            if let originalSimWidth {
                UserDefaults.standard.set(originalSimWidth, forKey: "studio.simulatorWidth")
            } else {
                UserDefaults.standard.removeObject(forKey: "studio.simulatorWidth")
            }
            AppSettings.clearSessionOverrides()
        }

        let hostWindow = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 1000, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.appearance = darkAqua
        hostWindow.isOpaque = false
        hostWindow.backgroundColor = .clear
        hostWindow.hasShadow = false
        hostWindow.ignoresMouseEvents = true
        hostWindow.orderBack(nil)
        defer { hostWindow.close() }

        func makeSymbol(_ name: String, pointSize: CGFloat = 13, weight: NSFont.Weight = .medium) -> NSImage? {
            let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            let image = NSImage(systemSymbolName: name, accessibilityDescription: name)?.withSymbolConfiguration(config)
            image?.isTemplate = true
            return image
        }

        func writeBitmapPNG(_ rep: NSBitmapImageRep, to url: URL, wallpaper: NSColor? = nil) -> Bool {
            let finalRep: NSBitmapImageRep
            if let wallpaper {
                let width = rep.pixelsWide
                let height = rep.pixelsHigh
                guard let composited = NSBitmapImageRep(
                    bitmapDataPlanes: nil,
                    pixelsWide: width,
                    pixelsHigh: height,
                    bitsPerSample: 8,
                    samplesPerPixel: 4,
                    hasAlpha: true,
                    isPlanar: false,
                    colorSpaceName: .deviceRGB,
                    bytesPerRow: 0,
                    bitsPerPixel: 0
                ), let ctx = NSGraphicsContext(bitmapImageRep: composited) else {
                    print("FAIL: could not allocate composited bitmap for \(url.lastPathComponent)")
                    return false
                }
                composited.size = rep.size
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = ctx
                wallpaper.setFill()
                NSRect(origin: .zero, size: rep.size).fill()
                if let cgImage = rep.cgImage {
                    ctx.cgContext.draw(cgImage, in: NSRect(origin: .zero, size: rep.size))
                }
                NSGraphicsContext.restoreGraphicsState()
                finalRep = composited
            } else {
                finalRep = rep
            }
            guard let pngData = finalRep.representation(using: .png, properties: [:]) else {
                print("FAIL: PNG encoding failed for \(url.lastPathComponent)")
                return false
            }
            do {
                try pngData.write(to: url)
                return true
            } catch {
                print("FAIL: could not write \(url.lastPathComponent): \(error.localizedDescription)")
                return false
            }
        }

        func saveViewPNG(_ view: NSView, to url: URL, background: NSColor? = nil) -> Bool {
            let renderView: NSView
            if let background {
                let padding: CGFloat = 14
                let targetSize = view.bounds.size
                let containerSize = NSSize(
                    width: ceil(targetSize.width) + padding * 2,
                    height: ceil(targetSize.height) + padding * 2
                )
                let backing = NSView(frame: NSRect(origin: .zero, size: containerSize))
                backing.wantsLayer = true
                backing.layer?.backgroundColor = NSColor.clear.cgColor

                let card = NSView(frame: NSRect(x: padding, y: padding, width: ceil(targetSize.width), height: ceil(targetSize.height)))
                card.wantsLayer = true
                card.layer?.backgroundColor = background.cgColor
                card.layer?.cornerRadius = NotchPopoverStyle.containerRadius
                card.layer?.masksToBounds = true
                card.layer?.borderWidth = 0.5
                card.layer?.borderColor = NSColor(white: 1.0, alpha: 0.14).cgColor

                view.translatesAutoresizingMaskIntoConstraints = true
                view.frame = NSRect(origin: .zero, size: targetSize)
                card.addSubview(view)
                backing.addSubview(card)
                renderView = backing
            } else {
                renderView = view
            }

            let canvasSize = NSSize(width: max(1, ceil(renderView.bounds.width)), height: max(1, ceil(renderView.bounds.height)))
            renderView.frame = NSRect(origin: .zero, size: canvasSize)
            renderView.appearance = darkAqua
            renderView.wantsLayer = true

            hostWindow.setContentSize(canvasSize)
            hostWindow.contentView = renderView
            renderView.needsLayout = true
            renderView.layoutSubtreeIfNeeded()
            CATransaction.flush()
            renderView.displayIfNeeded()
            hostWindow.displayIfNeeded()

            guard let rep = renderView.bitmapImageRepForCachingDisplay(in: renderView.bounds) else {
                print("FAIL: bitmapImageRepForCachingDisplay returned nil for \(url.lastPathComponent)")
                return false
            }
            renderView.cacheDisplay(in: renderView.bounds, to: rep)
            return writeBitmapPNG(rep, to: url)
        }

        func captureNotchWithProductionSimulator(
            paletteID: String,
            notchStyleRaw: String,
            selectWingClipboard: Bool,
            to url: URL
        ) -> Bool {
            NotchPalette.current = NotchPalette.resolve(["palette": paletteID])
            AppSettings.enableSimulatorForSessionOnly()
            AppSettings.setSimulatorModeForSessionOnly("notch")
            AppSettings.simulatorNotchStyle = notchStyleRaw
            // Use the default 1085 logical width so scale == 1.0 and requested widths match 1:1.
            UserDefaults.standard.set(Int(StudioLayout.width), forKey: "studio.simulatorWidth")

            let simulator = StudioSimulator()
            simulator.appearance = darkAqua
            defer {
                simulator.clear()
                simulator.close()
            }

            var retainedItems: [NSTouchBarItem] = []
            var selectedClipboardItem: NotchClipboardBarItem?

            if notchStyleRaw == "notch" {
                let profileItem = NotchProfileBarItem(identifier: .init("audit.wing.profile.\(paletteID)"))
                let fileShelfItem = NotchFileShelfBarItem(identifier: .init("audit.wing.shelf.\(paletteID)"))
                let airDropItem = NotchAirDropBarItem(identifier: .init("audit.wing.airdrop.\(paletteID)"))
                let clipboardItem = NotchClipboardBarItem(identifier: .init("audit.wing.clipboard.\(paletteID)"))
                selectedClipboardItem = clipboardItem
                retainedItems.append(contentsOf: [profileItem, fileShelfItem, airDropItem, clipboardItem])
                simulator.setWingItems(left: [profileItem, fileShelfItem], right: [airDropItem, clipboardItem])
            } else {
                simulator.setWingItems(left: [], right: [])
            }

            func makeIconControl(_ id: String, symbol: String, label: String) -> CustomButtonTouchBarItem {
                let item = CustomButtonTouchBarItem(identifier: .init("audit.main.\(paletteID).\(id)"), title: "")
                item.image = makeSymbol(symbol, pointSize: 13, weight: .semibold)
                item.view.setAccessibilityLabel(label)
                return item
            }

            let prevItem = makeIconControl("prev", symbol: "backward.fill", label: "Previous Track")
            let playItem = makeIconControl("play", symbol: "play.fill", label: "Play or Pause")
            let nextItem = makeIconControl("next", symbol: "forward.fill", label: "Next Track")

            let nowPlayingItem = CustomButtonTouchBarItem(identifier: .init("audit.main.\(paletteID).nowPlaying"), title: "Midnight City · M83")
            nowPlayingItem.image = makeSymbol("music.note", pointSize: 12, weight: .medium)

            let appMixerItem = NotchAppVolumeBarItem(identifier: .init("audit.main.\(paletteID).mixer"))
            let keepAwakeItem = NotchKeepAwakeBarItem(identifier: .init("audit.main.\(paletteID).keepAwake"))

            let cpuTempItem = CustomButtonTouchBarItem(identifier: .init("audit.main.\(paletteID).cpuTemp"), title: "54°C")
            cpuTempItem.image = makeSymbol("thermometer.medium", pointSize: 12, weight: .medium)
            cpuTempItem.isNotchStatusDisplay = true

            let clockItem = TimeTouchBarItem(identifier: .init("audit.main.\(paletteID).clock"), formatTemplate: "HH:mm")
            clockItem.isNotchStatusDisplay = true

            let mainItems: [CustomButtonTouchBarItem] = [
                prevItem, playItem, nextItem, nowPlayingItem, appMixerItem, keepAwakeItem, cpuTempItem, clockItem
            ]
            retainedItems.append(contentsOf: mainItems)

            // Realistic item definitions fed through the production StudioLayout.frames provider.
            // Prev/Play/Next deliberately request narrow 24pt widths to prove >= 30pt widening in StudioSimulator.
            let defPayload: [[String: Any]] = [
                ["type": "staticButton", "title": "", "width": 24, "align": "left"],
                ["type": "staticButton", "title": "", "width": 24, "align": "left"],
                ["type": "staticButton", "title": "", "width": 24, "align": "left"],
                ["type": "staticButton", "title": "Midnight City · M83", "width": 160, "align": "left"],
                ["type": "staticButton", "title": "Mixer", "width": 88, "align": "left"],
                ["type": "staticButton", "title": "Awake", "width": 86, "align": "left"],
                ["type": "staticButton", "title": "54°C", "width": 74, "align": "left"],
                ["type": "timeButton", "formatTemplate": "HH:mm", "align": "right"],
            ]
            guard let defData = try? JSONSerialization.data(withJSONObject: defPayload),
                  let mainDefs = defData.barItemDefinitions(),
                  mainDefs.count == mainItems.count else {
                print("FAIL: could not decode main-row audit definitions for \(url.lastPathComponent)")
                return false
            }

            let initialFrames = StudioLayout.frames(mainDefs)
            let positioned = StudioPositionedView(
                views: mainItems.map { $0.view },
                frames: initialFrames,
                frameProvider: { preferred in StudioLayout.frames(mainDefs, preferredContentWidths: preferred) }
            )

            // Exercise genuine StudioSimulator expansion, layoutContents, assignVisualRoles,
            // StudioPositionedView.layout (with window is StudioSimulator == true), and CustomButtonCell drawing.
            simulator.expandNotch(animated: false)
            simulator.show(positioned, keepStrip: false)
            simulator.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            simulator.orderBack(nil)

            let controller = TouchBarController.shared
            var registeredClipboardID: NSTouchBarItem.Identifier?
            var previousItem: NSTouchBarItem?
            var previousDef: BarItemDefinition?
            defer {
                if let registeredClipboardID {
                    controller.items[registeredClipboardID] = previousItem
                    controller.itemDefinitions[registeredClipboardID] = previousDef
                }
            }

            if selectWingClipboard, let clipboardItem = selectedClipboardItem {
                let studioId = "audit.selected.clipboard.\(paletteID)"
                let regId = clipboardItem.identifier
                registeredClipboardID = regId
                previousItem = controller.items[regId]
                previousDef = controller.itemDefinitions[regId]
                controller.items[regId] = clipboardItem
                controller.itemDefinitions[regId] = BarItemDefinition(
                    type: .staticButton(title: "Clipboard"),
                    actions: [],
                    action: .none,
                    legacyLongAction: .none,
                    additionalParameters: [.studioId: .studioId(studioId)],
                    notchZone: "rightWing"
                )
                simulator.setStudioKeepOpen(true)
                simulator.highlightStudioSelection(studioId)
            }

            return withExtendedLifetime(retainedItems) {
                guard let rootSurface = simulator.contentView else {
                    print("FAIL: StudioSimulator contentView is nil for \(url.lastPathComponent)")
                    return false
                }
                rootSurface.needsLayout = true
                rootSurface.layoutSubtreeIfNeeded()
                CATransaction.flush()
                rootSurface.displayIfNeeded()
                simulator.displayIfNeeded()

                precondition(prevItem.view.window === simulator && playItem.view.window === simulator && nextItem.view.window === simulator,
                             "Audit transport controls must render inside a real StudioSimulator window")
                precondition(prevItem.view.frame.width >= 30.0,
                             "Previous button rendered below 30pt minimum: \(prevItem.view.frame.width)")
                precondition(playItem.view.frame.width >= 30.0,
                             "Play button rendered below 30pt minimum: \(playItem.view.frame.width)")
                precondition(nextItem.view.frame.width >= 30.0,
                             "Next button rendered below 30pt minimum: \(nextItem.view.frame.width)")
                precondition(positioned.bounds.width - clockItem.view.frame.maxX <= 2.0,
                             "Right-aligned clock drifted from right inner edge: maxX=\(clockItem.view.frame.maxX), bounds=\(positioned.bounds.width)")
                precondition(clockItem.view.frame.minX - cpuTempItem.view.frame.maxX > 40.0,
                             "Right-aligned clock must preserve >40pt gap from left/center cluster: gap=\(clockItem.view.frame.minX - cpuTempItem.view.frame.maxX)")

                guard let rep = rootSurface.bitmapImageRepForCachingDisplay(in: rootSurface.bounds) else {
                    print("FAIL: bitmapImageRepForCachingDisplay returned nil for \(url.lastPathComponent)")
                    return false
                }
                rootSurface.cacheDisplay(in: rootSurface.bounds, to: rep)
                let neutralWallpaper = NSColor(srgbRed: 0.08, green: 0.085, blue: 0.10, alpha: 1.0)
                return writeBitmapPNG(rep, to: url, wallpaper: neutralWallpaper)
            }
        }

        func popoverView(for vc: NSViewController) -> NSView {
            let view = vc.view
            let preferred = vc.preferredContentSize
            let targetSize: NSSize
            if preferred.width > 1, preferred.height > 1 {
                targetSize = preferred
            } else if view.frame.width > 1, view.frame.height > 1 {
                targetSize = view.frame.size
            } else {
                targetSize = view.fittingSize
            }
            view.frame = NSRect(origin: .zero, size: NSSize(width: max(1, ceil(targetSize.width)), height: max(1, ceil(targetSize.height))))
            return view
        }

        var rendered: [String] = []
        let popoverBackdrop = NSColor(srgbRed: 0x1d / 255.0, green: 0x1d / 255.0, blue: 0x21 / 255.0, alpha: 1.0)

        // Render 1 — Native Notch Shells rendered through real StudioSimulator (5 PNGs)
        let notchSpecs: [(file: String, palette: String, styleRaw: String, selectWingClipboard: Bool)] = [
            ("native-notch-tide.png", "tide", "notch", false),
            ("native-notch-iris.png", "iris", "notch", false),
            ("native-notch-daybreak.png", "daybreak", "notch", false),
            ("native-notch-floating-tide.png", "tide", "pill", false),
            ("native-notch-selected-tide.png", "tide", "notch", true),
        ]
        for spec in notchSpecs {
            let ok = captureNotchWithProductionSimulator(
                paletteID: spec.palette,
                notchStyleRaw: spec.styleRaw,
                selectWingClipboard: spec.selectWingClipboard,
                to: outputURL.appendingPathComponent(spec.file)
            )
            if ok {
                rendered.append(spec.file)
            }
        }

        for palette in NotchPalette.all {
            NotchPalette.current = palette
            let folder = palette.id == "tide" ? outputURL : outputURL.appendingPathComponent(palette.id)
            try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let shelfVC = NotchShelfQuickLookPopoverVC(
                item: .text(
                    id: UUID(),
                    value: "Brim Release Notes\n\n• Refined concentric radii across shells & popovers\n• Cluster-preserving icon minimum-width protection\n• Dark Aqua typography and contrast pass",
                    displayName: "release-notes.txt"
                ),
                initialMode: .preview,
                onCopy: {},
                onAirDrop: {},
                onRemove: {},
                onDismiss: {}
            )
            if saveViewPNG(popoverView(for: shelfVC), to: folder.appendingPathComponent("popover-file-shelf.png"), background: popoverBackdrop) {
                rendered.append("popover-file-shelf.png")
            }

            let scratchpadKey = "brim.audit.scratchpad.\(UUID().uuidString)"
            let scratchpadVC = NotchScratchpadPopoverViewController(defaultsKey: scratchpadKey)
            if saveViewPNG(popoverView(for: scratchpadVC), to: folder.appendingPathComponent("popover-scratchpad.png"), background: popoverBackdrop) {
                rendered.append("popover-scratchpad.png")
            }
            UserDefaults.standard.removeObject(forKey: scratchpadKey)

            let now = Date()
            let sampleRecentFiles: [NotchRecentFile] = [
                NotchRecentFile(url: URL(fileURLWithPath: "/tmp/Screenshot 2026-12-24 at 10.14.22.png"), name: "Screenshot 2026-12-24 at 10.14.22.png", date: now.addingTimeInterval(-120), isScreenshot: true, isImage: true),
                NotchRecentFile(url: URL(fileURLWithPath: "/tmp/Brim-Design-Spec.pdf"), name: "Brim-Design-Spec.pdf", date: now.addingTimeInterval(-1800), isScreenshot: false, isImage: false),
                NotchRecentFile(url: URL(fileURLWithPath: "/tmp/palette-tokens.json"), name: "palette-tokens.json", date: now.addingTimeInterval(-5400), isScreenshot: false, isImage: false),
            ]
            let recentTrayVC = NotchRecentTrayPopoverViewController(files: sampleRecentFiles, onDismiss: {})
            if saveViewPNG(popoverView(for: recentTrayVC), to: folder.appendingPathComponent("popover-recent-tray.png"), background: popoverBackdrop) {
                rendered.append("popover-recent-tray.png")
            }

            let colorPickerVC = ColorPickerPopoverViewController(
                selectedFormat: "HEX",
                historyHex: ["#83F5D6", "#DAC0FF", "#FFBD7E", "#12494C"],
                initialStatus: nil,
                onPickColor: {},
                onSelectFormat: { _ in },
                onCopyHex: { $0 },
                onClearHistory: {}
            )
            if saveViewPNG(popoverView(for: colorPickerVC), to: folder.appendingPathComponent("popover-color-picker.png"), background: popoverBackdrop) {
                rendered.append("popover-color-picker.png")
            }

            let converterVC = QuickConvertPopoverViewController(onEscape: {})
            if saveViewPNG(popoverView(for: converterVC), to: folder.appendingPathComponent("popover-quick-converter.png"), background: popoverBackdrop) {
                rendered.append("popover-quick-converter.png")
            }

            let fixtures = [
                ("clipboard", NotchClipboardBarItem.auditPopover()),
                ("app-mixer", NotchAppVolumeBarItem.auditPopover()),
                ("audio-output", AudioOutputBarItem.auditPopover()),
                ("cpu-guard", NotchRunawayAlertBarItem.auditPopover()),
                ("keep-awake", NotchKeepAwakeBarItem.auditPopover()),
                ("meeting-mode", NotchMeetingModeBarItem.auditPopover())
            ]
            for (name, controller) in fixtures {
                let file = "popover-\(name).png"
                precondition(saveViewPNG(popoverView(for: controller), to: folder.appendingPathComponent(file), background: popoverBackdrop))
                rendered.append(file)
            }
        }
        precondition(rendered.count == notchSpecs.count + 11 * NotchPalette.all.count)
        print("NATIVE AUDIT RENDERED: \(rendered.count) PNGs")
    }
}

#endif
