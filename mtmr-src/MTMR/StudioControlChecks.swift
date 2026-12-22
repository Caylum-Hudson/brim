import Cocoa
import ApplicationServices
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
            case "studioActive", "selectHighlight":
                replyHandler(true, nil)
            case "palette":
                guard let id = body["id"] as? String, body["reveal"] as? Bool == true,
                      NotchPalette.all.contains(where: { $0.id == id }) else { replyHandler(false,nil); return }
                paletteRequests.append(id)
                replyHandler(true,nil)
            case "begin":
                guard let lanes = body["lanes"] as? [[Double]], !lanes.isEmpty else {
                    replyHandler(false,nil); return
                }
                dragID = body["id"] as? String
                replyHandler(true,nil)
            case "finish" where dragID != nil && dragID == body["id"] as? String:
                dragID = nil
                replyHandler(["zone":"rightWing","index":0,"fraction":0.4,"count":0] as [String:Any],nil)
            case "preview":
                let items = body["items"] as? [[String:Any]] ?? []
                validPreview = store.validates(items) && items.contains {
                    $0["notchZone"] as? String == "rightWing" && $0["title"] as? String == "Study"
                }
                replyHandler(["shown":validPreview],nil)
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
                if (!document.querySelector('.studio-shell') || !document.querySelector('.tutorial-modal')) return false;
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
        // Exercise React's real controls in the isolated editor without starting a session.
        var sessionResult: Bool?
        web.callAsyncJavaScript("""
            const wait = () => new Promise(resolve => setTimeout(resolve, 80));
            const deviceBtns = document.querySelectorAll('.tutorial-modal .device-card');
            if (deviceBtns.length !== 2) return false;
            document.querySelector('[aria-label="Close tutorial"]').click();
            await wait();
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
            // Notch mode removes the duplicate bar/wings preview while keeping the Notch layout toolbar.
            if (document.querySelectorAll('.settings-device-grid .device-card').length !== 2) return false;
            document.querySelectorAll('.settings-device-grid .device-card')[1].click();
            await wait();
            tabs[0].click();
            await wait();
            if (document.querySelector('.notch-wings-toggle') || document.querySelector('[aria-label="Add File shelf"]') || !document.querySelector('.touchbar-frame')) return false;
            tabs[3].click();
            await wait();
            document.querySelectorAll('.settings-device-grid .device-card')[0].click();
            await wait();
            await wait();
            tabs[0].click();
            await wait();
            if (!document.querySelector('.notch-wings-toggle') || !document.querySelector('[aria-label="Add File shelf"]') || document.querySelector('.touchbar-frame') || document.querySelector('.notch-preview-container')) return false;
            const key = document.querySelector('[aria-label="Add Study mode"]').closest('article').querySelector('.widget-face');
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
            if (document.querySelector('.notch-wings-toggle').getAttribute('aria-pressed') !== 'true') return false;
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
                !!document.querySelector('[aria-label="Add Work mode"]');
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
        precondition(dropCheck.validPreview, "Dropped Study key must produce a valid native preview")
        print("PASS: WebKit drags Study onto a simulated wing, validates the native preview, opens settings and edits its links.")
        print("PASS: bundled editor renders in WebKit, status fetch succeeds, removed routes return 404.")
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
        print("PASS: status-only polling omits workspace data; Pomodoro deadline math tolerates delayed timer ticks.")
        runResolveColorAndJogPolicyChecks()
        runResolveNumericPolicyChecks()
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
        precondition(panel.overflowingWings == ["right"])
        let mid = first.view.convert(NSPoint(x:first.view.frame.width + 3,y:14), to:nil)
        let location = origin.convertPoint(fromScreen: panel.convertPoint(toScreen: mid))
        let release = NSEvent.mouseEvent(with:.leftMouseUp,location:location,modifierFlags:[],
            timestamp:1,windowNumber:origin.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:0)!
        panel.beginEditorDrag(lanes:[[0,1]])
        let target = panel.finishEditorDrag(release: release)
        precondition(target?["zone"] as? String == "leftWing" && target?["index"] as? Int == 1,
                     "Release from another window must insert between the two native controls")
        panel.beginEditorDrag(lanes:[[0,1]])
        precondition(panel.finishEditorDrag(cancelled: true) == nil && panel.finishEditorDrag(release: release) == nil)
        print("PASS: AppKit cross-window release coordinates, between-widget insertion, overflow and cancellation.")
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

        // Notch File Shelf add/dedup/max-6 cap & ItemType.notchFileShelf.isNotchWidget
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
        precondition(shelf.items.count == NotchFileShelfView.maxItems && shelf.items.count == 6,
                     "NotchFileShelfView must cap stored items at 6")
        precondition(shelf.items.first?.displayName == "item-3" && shelf.items.last?.displayName == "item-8",
                     "NotchFileShelfView must evict oldest items past max capacity")

        // Notch utility wing items instantiate cleanly and clipboard ignores concealed pasteboard types
        let profile = NotchProfileBarItem(identifier: .init("simulator.notchProfile"))
        let menuIcon = BrimIcon.template(size: 20)
        precondition(menuIcon.isTemplate && menuIcon.isValid && profile.image?.isTemplate == true)
        precondition(profile.image?.size.width == 19 && menuIcon.size.width == 20)
        precondition(profile.greetingAngle == 0)
        profile.greet()
        let _ = NotchPinBarItem(identifier: .init("simulator.notchPin"))
        let _ = NotchScratchpadBarItem(identifier: .init("simulator.notchScratchpad"))
        let _ = NotchMirrorBarItem(identifier: .init("simulator.notchMirror"))
        let clipItem = NotchClipboardBarItem(identifier: .init("simulator.notchClipboard"))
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
        precondition(keepAwake.activate(durationMinutes: 30) && keepAwake.isAwakeActive, "NotchKeepAwakeBarItem must acquire IOPMAssertion")
        keepAwake.deactivate()
        precondition(!keepAwake.isAwakeActive, "NotchKeepAwakeBarItem must release IOPMAssertion cleanly")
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
        print("PASS: simulator placement, width presets (1004/861), strip clamping, expanded slider, submenu isolation, pending click cancellation, and new Space detection.")
    }

    static func runNativeSliderChecks() {
        let selected = BrightnessDisplaySelection.builtInDisplay(from: [101, 202, 303]) { $0 == 202 }
        precondition(selected == 202, "Brightness selection should choose the active built-in display")
        precondition(BrightnessDisplaySelection.builtInDisplay(from: [101, 303]) { _ in false } == nil,
                     "Brightness selection should report no built-in display when none is present")

        _ = NSApplication.shared
        checkSimulator()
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
}

#endif
