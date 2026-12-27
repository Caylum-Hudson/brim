//
//  TouchBar.swift
//  MTMR
//
//  Created by Anton Palgunov on 18/03/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import IOKit.pwr_mgt

struct ExactItem {
    let identifier: NSTouchBarItem.Identifier
    let presetItem: BarItemDefinition
}

/// Coalesce workspace notifications on the main queue. Read the actual frontmost
/// application when the delay expires, since launch events can precede activation.
final class StudioFocusDebouncer {
    private var pending: DispatchWorkItem?

    func schedule(_ refresh: @escaping () -> Void) {
        cancel()
        let work = DispatchWorkItem(block:refresh)
        pending = work
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(90), execute:work)
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    deinit { cancel() }
}

extension ItemType {
    var identifierBase: String {
        switch self {
        case .staticButton(title: _):
            return "com.toxblh.mtmr.staticButton."
        case .appleScriptTitledButton(source: _):
            return "com.toxblh.mtmr.appleScriptButton."
        case .shellScriptTitledButton(source: _):
            return "com.toxblh.mtmr.shellScriptButton."
        case .timeButton(formatTemplate: _, timeZone: _, locale: _):
            return "com.toxblh.mtmr.timeButton."
        case .battery:
            return "com.toxblh.mtmr.battery."
        case .cpu(refreshInterval: _):
            return "com.toxblh.mtmr.cpu."
        case .ramUsage:
            return "com.toxblh.mtmr.ramUsage."
        case .gpuUsage:
            return "com.toxblh.mtmr.gpuUsage."
        case .boardTemperature:
            return "com.toxblh.mtmr.boardTemperature."
        case .cpuTemperature:
            return "com.toxblh.mtmr.cpuTemperature."
        case .systemMonitor(metrics: _):
            return "com.toxblh.mtmr.systemMonitor."
        case .resolveColorDial(parameter: let parameter, channel: let channel, sensitivity: _):
            return "com.toxblh.mtmr.resolveColorDial.\(parameter).\(channel)."
        case .resolveNumericDial(title:_,step:_,binding:_):
            return "com.toxblh.mtmr.resolveNumericDial."
        case .resolveTimelineJog(sensitivity: _):
            return "com.toxblh.mtmr.resolveTimelineJog."
        case .dock(autoResize: _, filter: _):
            return "com.toxblh.mtmr.dock"
        case .appButton(bundleId: _, showLabel: _, title: _):
            return "com.toxblh.mtmr.appButton."
        case .appBlock(apps: _, autoResize: _):
            return "com.toxblh.mtmr.appBlock."
        case .windowSnap(mode: _):
            return "com.toxblh.mtmr.windowSnap."
        case .micMute:
            return "com.toxblh.mtmr.micMute."
        case .audioOutput:
            return "com.toxblh.mtmr.audioOutput."
        case .quickShortcut(shortcut: _, title: _):
            return "com.toxblh.mtmr.quickShortcut."
        case .sleep:
            return "com.toxblh.mtmr.sleep."
        case .volume:
            return "com.toxblh.mtmr.volume"
        case .brightness(refreshInterval: _):
            return "com.toxblh.mtmr.brightness"
        case .weather(interval: _, units: _, api_key: _, icon_type: _, city: _):
            return "com.toxblh.mtmr.weather"
        case .yandexWeather(interval: _):
            return "com.toxblh.mtmr.yandexWeather"
        case .currency(interval: _, from: _, to: _, full: _):
            return "com.toxblh.mtmr.currency"
        case .inputsource:
            return "com.toxblh.mtmr.inputsource."
        case .music(interval: _):
            return "com.toxblh.mtmr.music."
        case .group(items: _):
            return "com.toxblh.mtmr.groupBar."
        case .nightShift:
            return "com.toxblh.mtmr.nightShift."
        case .dnd:
            return "com.toxblh.mtmr.dnd."
        case .pomodoro(interval: _):
            return PomodoroBarItem.identifier
        case .network(flip: _):
            return NetworkBarItem.identifier
        case .darkMode:
            return DarkModeBarItem.identifier
        case .swipe(direction: _, fingers: _, minOffset: _, sourceApple: _, sourceBash: _):
            return "com.toxblh.mtmr.swipe."
        case .upnext(from: _, to: _, maxToShow: _, autoResize: _, interval: _):
            return "com.connorgmeehan.mtmrup.next."
        case .notchProfile:
            return "com.toxblh.mtmr.notchProfile."
        case .notchPin:
            return "com.toxblh.mtmr.notchPin."
        case .notchFileShelf:
            return "com.toxblh.mtmr.notchFileShelf."
        case .notchAirDrop:
            return "com.toxblh.mtmr.notchAirDrop."
        case .notchScratchpad:
            return "com.toxblh.mtmr.notchScratchpad."
        case .notchMirror:
            return "com.toxblh.mtmr.notchMirror."
        case .notchClipboard:
            return "com.toxblh.mtmr.notchClipboard."
        case .notchMiniMedia:
            return "com.toxblh.mtmr.notchMiniMedia."
        case .notchRecentTray:
            return "com.toxblh.mtmr.notchRecentTray."
        case .notchAppVolume:
            return "com.toxblh.mtmr.notchAppVolume."
        case .notchKeepAwake:
            return "com.toxblh.mtmr.notchKeepAwake."
        case .notchRunawayAlert:
            return "com.toxblh.mtmr.notchRunawayAlert."
        case .notchMeetingMode:
            return "com.toxblh.mtmr.notchMeetingMode."
        case .notchColorPicker:
            return "com.toxblh.mtmr.notchColorPicker."
        case .notchConvert:
            return "com.toxblh.mtmr.notchConvert."
        }
    }

    var isNotchWidget: Bool {
        switch self {
        case .notchProfile, .notchPin, .notchFileShelf, .notchAirDrop,
             .notchScratchpad, .notchMirror, .notchClipboard, .notchMiniMedia,
             .notchRecentTray, .notchAppVolume, .notchKeepAwake, .notchRunawayAlert,
             .notchMeetingMode:
            return true
        default:
            return false
        }
    }
}

extension NSTouchBarItem.Identifier {
    static let controlStripItem = NSTouchBarItem.Identifier("com.toxblh.mtmr.controlStrip")
}

class TouchBarController: NSObject, NSTouchBarDelegate {
    static let shared = TouchBarController()

    var touchBar: NSTouchBar!

    private var lastFocusConfigurationSignature: String?
    var jsonItems: [BarItemDefinition] = []
    struct StudioNavigationSnapshot {
        let items: [BarItemDefinition]
        let groupPath: [String]
        let timerPlace: String
    }
    var navigationStack: [StudioNavigationSnapshot] = []
    private(set) var studioGroupPath: [String] = []
    /// The groups that are open, by their order in the layout, such as "group-0.group-1.".
    /// Timers inside a group count from there, so none shares a countdown with one outside it.
    private var timerPlace = ""
    private var groupPlaces: [NSTouchBarItem.Identifier: String] = [:]
    func resetStudioNavigation() {
        navigationStack = []
        studioGroupPath = []
        timerPlace = ""
    }
    func enterSubmenu(_ items: [BarItemDefinition], studioId: String? = nil, timerPlace place: String? = nil) {
        guard AppSettings.touchBarEnabled else { return }
        navigationStack.append(StudioNavigationSnapshot(items:jsonItems,groupPath:studioGroupPath,timerPlace:timerPlace))
        timerPlace = place ?? timerPlace
        if let studioId { studioGroupPath.append(studioId) }
        let back = BarItemDefinition(type: .staticButton(title: "‹ Back"), actions: [Action(trigger:.singleTap,value:.custom(closure:{ [weak self] in self?.leaveSubmenu() }))], action:.none, legacyLongAction:.none, additionalParameters:[.align:.align(.left),.width:.width(54)])
        createAndUpdatePreset(newJsonItems:[back] + items, navigating: true)
    }
    func leaveSubmenu() {
        if let previous = navigationStack.popLast() {
            studioGroupPath = previous.groupPath
            timerPlace = previous.timerPlace
            createAndUpdatePreset(newJsonItems:previous.items, navigating: true)
        }
    }
    var itemDefinitions: [NSTouchBarItem.Identifier: BarItemDefinition] = [:]
    /// The timers of the layout in use, in order.
    private var timerKeys: [String] = []
    private var pomodoroPersistenceKeys: [NSTouchBarItem.Identifier: String] = [:]
    var items: [NSTouchBarItem.Identifier: NSTouchBarItem] = [:]
    var leftIdentifiers: [NSTouchBarItem.Identifier] = []
    var centerIdentifiers: [NSTouchBarItem.Identifier] = []
    var rightIdentifiers: [NSTouchBarItem.Identifier] = []
    var leftWingIdentifiers: [NSTouchBarItem.Identifier] = []
    var rightWingIdentifiers: [NSTouchBarItem.Identifier] = []
    private(set) var leftWingItems: [NSTouchBarItem] = []
    private(set) var rightWingItems: [NSTouchBarItem] = []
    var basicViewIdentifier = NSTouchBarItem.Identifier("com.toxblh.mtmr.scrollView.".appending(UUID().uuidString))
    var basicView: BasicView?
    private var simulatorInstance: StudioSimulator?
    private var simulator: StudioSimulator {
        if let existing = simulatorInstance { return existing }
        let panel = StudioSimulator()
        panel.openSlider = { [weak self] volume in
            self?.presentExpandedNativeSlider(kind: volume ? .volume : .brightness(refreshInterval: 1))
        }
        panel.onHide = { [weak self] in self?.setEnabled(false) }
        simulatorInstance = panel
        return panel
    }

    func showPalette(_ palette: NotchPalette) {
        guard NotchPalette.current.id != palette.id else { return }
        NotchPalette.current = palette
        simulatorInstance?.refreshPalette()
    }

    /// Rebuilds the row for the new look, then opens the notch for a moment to show it.
    func showLook(reveal: Bool = true) {
        guard AppSettings.touchBarEnabled, AppSettings.simulatorEnabled, AppSettings.simulatorMode == "notch" else { return }
        basicView = nil
        updateActiveApp()
        if reveal { simulatorInstance?.revealEditorPreview(animated: true) }
    }

    var editorNotch: StudioSimulator? {
        guard AppSettings.touchBarEnabled, AppSettings.simulatorEnabled,
              AppSettings.simulatorMode == "notch" else { return nil }
        return simulatorInstance
    }

    // Never write a preview to the workspace. A new preset (including Apply
    // & Save or a profile switch) supersedes the pending restoration.
    private var editorPreviewID: UUID?
    private var isLoadingEditorPreview = false
    var isPreviewingEditorLayout: Bool { editorPreviewID != nil }

    /// Studio is showing what is inside one group. It has a single row and no sides.
    private(set) var previewsGroup = false
    private var previewTimerPlace = ""
    /// The preview is only looked at: widgets that would ask, go online or start something are still tiles.
    private var showsStills = false
    /// Brim's own side widgets, shown until a layout has some. They have nothing to set.
    private(set) var defaultWidgetIds: Set<String> = []

    /// `groupPlace` says which group is open, each by its order among the groups beside it.
    func previewEditorLayout(_ items: [[String:Any]], persistent: Bool = false, isGroup: Bool = false, groupPlace: [Int] = [], defaults: Set<String> = [], stills: Bool = false) -> Bool {
        // A group left open on the notch must not keep Studio out.
        if persistent, editorNotch?.heldOpenForStudio == true { resetStudioNavigation() }
        let items = StudioStore.withoutUnusableDockFilters(items)
        guard let panel = editorNotch, navigationStack.isEmpty,
              StudioStore.shared.validates(items),
              let data = try? JSONSerialization.data(withJSONObject: items),
              data.count <= 10_000_000, let definitions = data.barItemDefinitions(),
              (!definitions.isEmpty || persistent) else { return false }
        isLoadingEditorPreview = true
        previewsGroup = isGroup
        showsStills = stills
        previewTimerPlace = groupPlace.map { "group-\($0)." }.joined()
        defaultWidgetIds = defaults
        panel.isRebuildingLayout = true
        createAndUpdatePreset(newJsonItems: definitions)
        panel.isRebuildingLayout = false
        isLoadingEditorPreview = false
        let id = UUID()
        editorPreviewID = id
        if persistent && panel.heldOpenForStudio {
            panel.refreshStudioOpenLayout()
        } else {
            panel.revealEditorPreview()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.editorPreviewID == id else { return }
                self.endEditorPreview()
            }
        }
        return true
    }

    var groupStudioIds: Set<String> {
        Set(itemDefinitions.values.compactMap { definition in
            if case .group = definition.type { return definition.studioId }
            return nil
        })
    }

    /// A widget picked up in Studio, made only to see how it will look and how much room it needs.
    func carriedItem(_ json: [String: Any]) -> (item: NSTouchBarItem?, identity: NotchIdentity)? {
        guard StudioStore.shared.validates([json]), let data = try? JSONSerialization.data(withJSONObject: [json]),
              let definition = data.barItemDefinitions()?.first else { return nil }
        switch definition.type {
        // These ask for access, or go online, as soon as they exist.
        case .upnext, .weather, .yandexWeather, .currency: return (nil, definition.notchIdentity)
        default: return (createItem(forIdentifier: .init("studio.carried.\(UUID().uuidString)"), definition: definition), definition.notchIdentity)
        }
    }

    /// Maps a live view inside the simulator back to its Studio editor ID and zone.
    func studioIdentity(for targetView: NSView) -> (studioId: String, zone: String, rootView: NSView)? {
        func check(_ list: [NSTouchBarItem], zone: String) -> (String, String, NSView)? {
            for item in list {
                guard let v = item.view, targetView === v || targetView.isDescendant(of: v) else { continue }
                if let sid = itemDefinitions[item.identifier]?.studioId, !sid.isEmpty {
                    return (sid, zone, v)
                }
            }
            return nil
        }
        if let hit = check(leftWingItems, zone: "leftWing") { return hit }
        if let hit = check(rightWingItems, zone: "rightWing") { return hit }
        for (identifier, item) in items {
            guard !leftWingIdentifiers.contains(identifier),
                  !rightWingIdentifiers.contains(identifier),
                  let v = item.view,
                  targetView === v || targetView.isDescendant(of: v),
                  let sid = itemDefinitions[identifier]?.studioId, !sid.isEmpty else { continue }
            return (sid, "bar", v)
        }
        return nil
    }

    func itemView(forStudioId studioId: String) -> NSView? {
        for item in leftWingItems + rightWingItems {
            if itemDefinitions[item.identifier]?.studioId == studioId { return item.view }
        }
        for (identifier, item) in items {
            if itemDefinitions[identifier]?.studioId == studioId { return item.view }
        }
        return nil
    }

    func endEditorPreview() {
        guard editorPreviewID != nil else { return }
        editorPreviewID = nil
        resetStudioNavigation()
        reloadStandardConfig()
    }

    func setSimulator(_ enabled: Bool) {
        guard enabled != AppSettings.simulatorEnabled else { return }
        cancelExpandedNativeSlider(restorePreviousBar: false)
        if AppSettings.simulatorEnabled {
            simulatorInstance?.clear()
        } else {
            if let bar = touchBar { dismissSystemModal(bar) }
            DFRElementSetControlStripPresenceForIdentifier(.controlStripItem, false)
        }
        AppSettings.simulatorEnabled = enabled
        if enabled { AppSettings.touchBarEnabled = true }
        resetStudioNavigation()
        reloadStandardConfig()
        setupControlStripPresence()
        simulatorInstance?.syncHotKey()
        (NSApp.delegate as? AppDelegate)?.createMenu()
        DesignerWindowController.shared.notchAvailabilityChanged()
    }

    func applySimulatorPreferences(animateReveal: Bool = false) {
        defer {
            (NSApp.delegate as? AppDelegate)?.createMenu()
            DesignerWindowController.shared.notchAvailabilityChanged()
        }
        guard AppSettings.simulatorEnabled, AppSettings.touchBarEnabled else {
            simulatorInstance?.clear()
            return
        }
        simulatorInstance?.applyConfiguration(animateReveal: animateReveal)
    }

    private var expandedNativeSliderItem: NSTouchBarItem?
    private var expandedNativeSliderController: NSCustomTouchBarItem?
    private var barBeforeExpandedNativeSlider: NSTouchBar?
    var expandedBrightnessStatus: String? {
        (expandedNativeSliderController as? BrightnessViewController)?.lastBrightnessStatus
    }

    var blacklistAppIdentifiers: [String] = []
    var frontmostApplicationIdentifier: String? {
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private override init() {
        super.init()
        Self.registerNavigationControls(dismiss: { [weak self] in self?.dismissTouchBar() }, back: { [weak self] in self?.leaveSubmenu() })

        blacklistAppIdentifiers = AppSettings.blacklistedAppIds

        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeApplicationChanged), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeApplicationChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeApplicationChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)

        reloadStandardConfig()
    }

    static func registerNavigationControls(dismiss: @escaping () -> Void, back: @escaping () -> Void) {
        SupportedTypesHolder.sharedInstance.register(
            typename: "exitTouchbar",
            item: .staticButton(title: "exit"),
            actions: [
                Action(trigger: .singleTap, value: .custom(closure: dismiss))
            ],
            legacyAction: .none,
            legacyLongAction: .none
        )

        SupportedTypesHolder.sharedInstance.register(typename: "close") { _ in
            var parameters: [GeneralParameters.CodingKeys: GeneralParameter] = [.width: .width(30)]
            if let closeImage = NSImage(named: NSImage.stopProgressFreestandingTemplateName) {
                parameters[.image] = .image(source: closeImage)
            }
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .custom(closure: back))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: parameters)
        }

    }

    func createAndUpdatePreset(newJsonItems: [BarItemDefinition], navigating: Bool = false) {
        if !navigating, editorPreviewID != nil {
            editorPreviewID = nil
            resetStudioNavigation()
        }
        if !isLoadingEditorPreview {
            previewsGroup = false
            showsStills = false
        }
        cancelExpandedNativeSlider(restorePreviousBar: false)
        if !AppSettings.simulatorEnabled, let oldBar = self.touchBar {
            dismissSystemModal(oldBar)
        }
        touchBar = NSTouchBar()
        basicView = nil
        items = [:]
        jsonItems = newJsonItems
        itemDefinitions = [:]
        pomodoroPersistenceKeys = [:]
        groupPlaces = [:]
        leftIdentifiers = []
        centerIdentifiers = []
        rightIdentifiers = []
        leftWingIdentifiers = []
        rightWingIdentifiers = []
        if navigationStack.isEmpty {
            leftWingItems = []
            rightWingItems = []
        }

        loadItemDefinitions(jsonItems: jsonItems)

        updateActiveApp()
        syncLiveWidgets()
    }

    /// Set at launch. Self-tests leave it off so they never read the clipboard.
    static var runsLiveWidgets = false

    /// Clipboard history and Keep Awake outlive layout changes. This stops them
    /// once neither the current layout nor any saved one includes their widget.
    func syncLiveWidgets() {
        guard Self.runsLiveWidgets, !showsStills else { return }
        var showsClipboard = false
        var showsKeepAwake = false
        for definition in itemDefinitions.values {
            if case .notchClipboard = definition.type { showsClipboard = true }
            if case .notchKeepAwake = definition.type { showsKeepAwake = true }
        }
        let usesClipboard = showsClipboard || StudioStore.shared.savedLayoutsContain("notchClipboard")
        if usesClipboard && AppSettings.touchBarEnabled && !NotchClipboardHistory.shared.waitsForFirstOpen {
            NotchClipboardHistory.shared.startWatching()
        } else {
            NotchClipboardHistory.shared.stopWatching(forgetting: !usesClipboard)
        }
        if showsKeepAwake {
            if !isLoadingEditorPreview, !isPreviewingEditorLayout { KeepAwakeSession.shared.widgetDidAppear() }
        } else if !StudioStore.shared.savedLayoutsContain("notchKeepAwake") {
            KeepAwakeSession.shared.widgetWasRemoved()
        }
    }

    func didItemsChange(prevItems: [NSTouchBarItem.Identifier: NSTouchBarItem]) -> Bool {
        Set(items.keys) != Set(prevItems.keys)
    }

    private func matchingIdentifiers() -> Set<NSTouchBarItem.Identifier> {
        var matched: Set<NSTouchBarItem.Identifier> = []
        let frontApp = frontmostApplicationIdentifier
        for (identifier, definition) in itemDefinitions {
            if case let .matchAppId(regexString)? = definition.additionalParameters[.matchAppId] {
                guard let frontApp,
                      let regex = StudioStore.safeRegex(regexString) else { continue }
                let range = NSRange(location: 0, length: frontApp.utf16.count)
                guard regex.firstMatch(in: frontApp, range: range) != nil else { continue }
            }
            matched.insert(identifier)
        }
        return matched
    }

    func prepareTouchBar() {
        let targetIdentifiers = matchingIdentifiers()
        if basicView != nil, targetIdentifiers == Set(items.keys) {
            return
        }

        createItems(matching: targetIdentifiers)

        basicViewIdentifier = NSTouchBarItem.Identifier("com.toxblh.mtmr.scrollView.".appending(UUID().uuidString))

        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [basicViewIdentifier]

        let orderedIdentifiers = leftIdentifiers + centerIdentifiers + rightIdentifiers
        let visibleIdentifiers = orderedIdentifiers.filter { items[$0] != nil }
        let definitions = visibleIdentifiers.compactMap { itemDefinitions[$0] }
        if AppSettings.simulatorEnabled || StudioLayout.precise(definitions) {
            let frames = preciseFrames(definitions)
            basicView = BasicView(identifier:basicViewIdentifier,items:visibleIdentifiers.compactMap { items[$0] },frames:frames,frameProvider:{ [weak self] preferredWidths in self?.preciseFrames(definitions,preferredContentWidths:preferredWidths) ?? frames })
            if let positionedView = basicView?.view as? StudioPositionedView {
                positionedView.isPlacedByHand = StudioLayout.precise(definitions)
                for (index, identifier) in visibleIdentifiers.enumerated() {
                    if let item = items[identifier] as? CustomButtonTouchBarItem {
                        positionedView.attachContentWidthItem(item, at:index)
                    }
                    if let definition = itemDefinitions[identifier] {
                        switch definition.type {
                        case .resolveColorDial(parameter:_,channel:_,sensitivity:_):
                            positionedView.attachFixedMinimumContentWidth(90,at:index)
                        case .resolveNumericDial(title:_,step:_,binding:_):
                            positionedView.attachFixedMinimumContentWidth(110,at:index)
                        case .resolveTimelineJog(sensitivity:_):
                            positionedView.attachFixedMinimumContentWidth(140,at:index)
                        default: break
                        }
                    }
                    guard let dock = items[identifier] as? AppScrubberTouchBarItem, dock.supportsAutoResize else { continue }
                    positionedView.attachAutoResizingDock(dock,at:index)
                }
            }
        } else {
            let centerItems = centerIdentifiers.compactMap({ (identifier) -> NSTouchBarItem? in
                items[identifier]
            })
            let centerScrollArea = NSTouchBarItem.Identifier("com.toxblh.mtmr.scrollArea.".appending(UUID().uuidString))
            let scrollArea = ScrollViewItem(identifier: centerScrollArea, items: centerItems)
            let leftItems = leftIdentifiers.compactMap({ (identifier) -> NSTouchBarItem? in
                items[identifier]
            })
            let rightItems = rightIdentifiers.compactMap({ (identifier) -> NSTouchBarItem? in
                items[identifier]
            })
            basicView = BasicView(identifier: basicViewIdentifier, items:leftItems + [scrollArea] + rightItems)
        }
        basicView?.legacyGesturesEnabled = AppSettings.multitouchGestures
    }

    func preciseFrames(_ definitions:[BarItemDefinition], preferredContentWidths: [Int: CGFloat] = [:]) -> [CGRect] {
        if !navigationStack.isEmpty && !definitions.isEmpty {
            let scale = (StudioLayout.width-62)/StudioLayout.width
            let childWidths = Dictionary(uniqueKeysWithValues: preferredContentWidths.compactMap { index, width in index > 0 ? (index - 1, width / scale) : nil })
            let children = StudioLayout.frames(Array(definitions.dropFirst()),preferredContentWidths:childWidths).map { frame in
                CGRect(x:62+frame.minX*scale,y:0,width:frame.width*scale,height:30)
            }
            return [CGRect(x:0,y:0,width:54,height:30)] + children
        }
        return StudioLayout.frames(definitions,preferredContentWidths:preferredContentWidths)
    }

    private let focusDebouncer = StudioFocusDebouncer()

    @objc func activeApplicationChanged(_: Notification) {
        focusDebouncer.schedule { [weak self] in self?.refreshFrontmostLayout() }
    }

    private func refreshFrontmostLayout() {
        // Typing a weather city brings Brim forward. That must not rebuild the bar under it.
        guard !isHeldByStudio, !OpenMeteoWeatherBarItem.isEnteringCity else { return }
        let bundleIdentifier = frontmostApplicationIdentifier
        guard let items = selectedRuntimeItems(bundleIdentifier:bundleIdentifier) else {
            updateActiveApp()
            return
        }
        let signature = focusConfigurationSignature(bundleIdentifier: bundleIdentifier)
        guard StudioFocusRefreshPolicy.shouldRefresh(previous: lastFocusConfigurationSignature, next: signature) else {
            // Dock items observe workspace activation themselves, so a focus
            // change with the same visible profile does not need a bar rebuild.
            updateActiveApp()
            return
        }

        lastFocusConfigurationSignature = signature
        resetStudioNavigation()
        createAndUpdatePreset(newJsonItems: items)
    }

    private func selectedRuntimeItems(bundleIdentifier: String?) -> [BarItemDefinition]? {
        StudioStore.shared.selectedItems(bundle: bundleIdentifier)
    }

    func setEnabled(_ enabled: Bool) {
        focusDebouncer.cancel()
        if !enabled { cancelExpandedNativeSlider(restorePreviousBar: false) }
        AppSettings.touchBarEnabled = enabled
        resetStudioNavigation()
        if !AppSettings.simulatorEnabled { DFRSystemModalShowsCloseBoxWhenFrontMost(!enabled) }
        if enabled {
            reloadStandardConfig()
        } else if AppSettings.simulatorEnabled {
            simulatorInstance?.clear()
        } else if let bar = touchBar {
            dismissSystemModal(bar)
        }
        updateControlStripPresence()
        syncLiveWidgets()
        (NSApp.delegate as? AppDelegate)?.createMenu()
        DesignerWindowController.shared.notchAvailabilityChanged()
    }

    func updateActiveApp() {
        if !AppSettings.simulatorEnabled { DFRSystemModalShowsCloseBoxWhenFrontMost(!AppSettings.touchBarEnabled) }
        guard AppSettings.touchBarEnabled else {
            if AppSettings.simulatorEnabled { simulatorInstance?.clear() }
            else if let bar = touchBar { dismissSystemModal(bar) }
            updateControlStripPresence()
            return
        }
        if !AppSettings.simulatorEnabled, let appIdentifier = frontmostApplicationIdentifier, blacklistAppIdentifiers.contains(appIdentifier) {
            cancelExpandedNativeSlider(restorePreviousBar: false)
            dismissTouchBar()
        } else {
            prepareTouchBar()
            if touchBarContainsAnyItems() || (isLoadingEditorPreview && AppSettings.simulatorEnabled) {
                presentTouchBar()
            } else {
                dismissTouchBar()
            }
        }
    }

    // Bounds assigned by AppKit, before submenu reservations.
    // The Control Strip is a separate native region outside this view.
    var simulatorRenderer: String? {
        guard AppSettings.simulatorEnabled, let panel = simulatorInstance, panel.isVisible else { return nil }
        return panel.renderer
    }

    var studioLayoutCapacity: [String: Any]? {
        guard AppSettings.touchBarEnabled, expandedNativeSliderItem == nil else { return nil }
        if !AppSettings.simulatorEnabled, let appIdentifier = frontmostApplicationIdentifier, blacklistAppIdentifiers.contains(appIdentifier) {
            return nil
        }
        if AppSettings.simulatorEnabled && simulatorInstance?.isVisible != true {
            return nil
        }
        guard let width = basicView?.view.bounds.width, width.isFinite, width > 0 else { return nil }
        return ["physicalWidth": width, "logicalWidth": StudioLayout.width,
                "keepControlStrip": AppSettings.showControlStripState]
    }

    func touchBarContainsAnyItems() -> Bool {
        return !items.isEmpty
    }

    /// Studio is in front and the notch belongs to the layout being edited. Saving, or another
    /// app coming forward, must not swap that for the layout in use. It returns when Studio lets go.
    private var isHeldByStudio: Bool { editorPreviewID != nil && simulatorInstance?.heldOpenForStudio == true }

    func reloadStandardConfig() {
        focusDebouncer.cancel()
        guard !isHeldByStudio else { return syncLiveWidgets() }
        if let items = selectedRuntimeItems(bundleIdentifier:frontmostApplicationIdentifier) {
            lastFocusConfigurationSignature = focusConfigurationSignature(bundleIdentifier: frontmostApplicationIdentifier)
            createAndUpdatePreset(newJsonItems:items)
            return
        }
        // A malformed layout must never redirect Studio to a separate MTMR installation.
        createAndUpdatePreset(newJsonItems: [])
    }

    private func focusConfigurationSignature(bundleIdentifier: String?) -> String? {
        let store = StudioStore.shared
        let profile = (store.workspace["profiles"] as? [String: [String: Any]])?[store.activeProfile]
        let sourceItems = profile?["items"] as? [[String:Any]] ?? []
        let isBlacklisted = bundleIdentifier.map { blacklistAppIdentifiers.contains($0) } ?? false
        return StudioFocusRefreshPolicy.signature(
            profileIdentifier: store.activeProfile,
            items: store.safeItems(sourceItems),
            bundleIdentifier: bundleIdentifier,
            blacklisted: isBlacklisted
        )
    }

    func loadItemDefinitions(jsonItems: [BarItemDefinition]) {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "HH-mm-ss"
        let time = dateFormatter.string(from: Date())

        let filteredItems: [BarItemDefinition]
        if AppSettings.simulatorEnabled {
            filteredItems = jsonItems
        } else {
            // Physical Touch Bar isolation: never load notch-only items or winged definitions.
            filteredItems = jsonItems.filter { $0.notchZone == nil && !$0.type.isNotchWidget }
        }

        let leftWingDefs = AppSettings.simulatorEnabled ? filteredItems.filter { $0.notchZone == "leftWing" } : []
        let rightWingDefs = AppSettings.simulatorEnabled ? filteredItems.filter { $0.notchZone == "rightWing" } : []
        let mainDefs = AppSettings.simulatorEnabled ? filteredItems.filter { $0.notchZone == nil } : filteredItems

        func makeIdentifier(for item: BarItemDefinition) -> NSTouchBarItem.Identifier {
            NSTouchBarItem.Identifier(item.type.identifierBase.appending(time + "--" + UUID().uuidString))
        }

        // Keep runtime identifiers ephemeral for Touch Bar change checks; timer persistence
        // uses a separate, profile-scoped identity. Studio gives every previewed widget an ID that
        // saved layouts do not have, so a preview finds the running timers by counting them:
        // the first is still the first wherever it has been moved to.
        let place = isLoadingEditorPreview ? previewTimerPlace : timerPlace
        var timers = 0, groups = 0
        var savedKeys: [String] = []
        func rememberTimer(_ item: BarItemDefinition, _ identifier: NSTouchBarItem.Identifier) {
            if case .group = item.type {
                groupPlaces[identifier] = "\(place)group-\(groups)."
                groups += 1
            }
            guard case .pomodoro(workTime: _, restTime: _) = item.type else { return }
            let own = "\(StudioStore.shared.activeProfile).\((isLoadingEditorPreview ? nil : item.studioId) ?? "\(place)position-\(timers)")"
            let key = isLoadingEditorPreview && place.isEmpty && timerKeys.indices.contains(timers) ? timerKeys[timers] : own
            timers += 1
            savedKeys.append(key)
            pomodoroPersistenceKeys[identifier] = key
        }
        defer { if !isLoadingEditorPreview, navigationStack.isEmpty { timerKeys = savedKeys } }

        for item in mainDefs {
            let identifier = makeIdentifier(for: item)
            rememberTimer(item, identifier)
            itemDefinitions[identifier] = item
            if item.align == .left {
                leftIdentifiers.append(identifier)
            }
            if item.align == .right {
                rightIdentifiers.append(identifier)
            }
            if item.align == .center {
                centerIdentifiers.append(identifier)
            }
        }

        for item in leftWingDefs {
            let identifier = makeIdentifier(for: item)
            rememberTimer(item, identifier)
            itemDefinitions[identifier] = item
            leftWingIdentifiers.append(identifier)
        }

        for item in rightWingDefs {
            let identifier = makeIdentifier(for: item)
            rememberTimer(item, identifier)
            itemDefinitions[identifier] = item
            rightWingIdentifiers.append(identifier)
        }
    }

    func createItems(matching targetIdentifiers: Set<NSTouchBarItem.Identifier>? = nil) {
        let allowed = targetIdentifiers ?? matchingIdentifiers()
        items = [:]

        for (identifier, definition) in itemDefinitions where allowed.contains(identifier) {
            let item = createItem(forIdentifier: identifier, definition: definition)
            items[identifier] = item
        }

        if AppSettings.simulatorEnabled {
            if previewsGroup {
                leftWingItems = []
                rightWingItems = []
            } else if leftWingIdentifiers.isEmpty && rightWingIdentifiers.isEmpty {
                if navigationStack.isEmpty || (leftWingItems.isEmpty && rightWingItems.isEmpty) {
                    let dateFormatter = DateFormatter()
                    dateFormatter.dateFormat = "HH-mm-ss"
                    let time = dateFormatter.string(from: Date())
                    leftWingItems = [
                        NotchProfileBarItem(identifier: NSTouchBarItem.Identifier("com.toxblh.mtmr.notchProfile.default.\(time)--\(UUID().uuidString)")),
                        NotchPinBarItem(identifier: NSTouchBarItem.Identifier("com.toxblh.mtmr.notchPin.default.\(time)--\(UUID().uuidString)"))
                    ]
                    rightWingItems = [
                        NotchFileShelfBarItem(identifier: NSTouchBarItem.Identifier("com.toxblh.mtmr.notchFileShelf.default.\(time)--\(UUID().uuidString)")),
                        NotchAirDropBarItem(identifier: NSTouchBarItem.Identifier("com.toxblh.mtmr.notchAirDrop.default.\(time)--\(UUID().uuidString)"))
                    ]
                }
            } else {
                leftWingItems = leftWingIdentifiers.compactMap { items[$0] }
                rightWingItems = rightWingIdentifiers.compactMap { items[$0] }
            }
            for item in leftWingItems {
                guard let item = item as? CustomButtonTouchBarItem, item.notchIdentity == nil else { continue }
                item.notchIdentity = (item is NotchPinBarItem ? ItemType.notchPin : .notchProfile).notchIdentity
            }
        } else {
            leftWingItems = []
            rightWingItems = []
        }
    }

    @objc func setupControlStripPresence() {
        if AppSettings.simulatorEnabled {
            DFRElementSetControlStripPresenceForIdentifier(.controlStripItem, false)
            return
        }
        DFRSystemModalShowsCloseBoxWhenFrontMost(!AppSettings.touchBarEnabled)
        let item = NSCustomTouchBarItem(identifier: .controlStripItem)
        item.view = NSButton(image: BrimIcon.template(size: 24), target: self, action: #selector(presentTouchBar))
        NSTouchBarItem.addSystemTrayItem(item)
        updateControlStripPresence()
    }

    func updateControlStripPresence() {
        if AppSettings.simulatorEnabled {
            DFRElementSetControlStripPresenceForIdentifier(.controlStripItem, false)
            return
        }
        let showMtmrButtonOnControlStrip = AppSettings.touchBarEnabled && touchBarContainsAnyItems()
        DFRElementSetControlStripPresenceForIdentifier(.controlStripItem, showMtmrButtonOnControlStrip)
    }

    @objc private func presentTouchBar() {
        guard AppSettings.touchBarEnabled else { return }
        if AppSettings.simulatorEnabled {
            simulator.setWingItems(left: leftWingItems, right: rightWingItems)
            if let expandedView = expandedNativeSliderItem?.view {
                simulator.show(expandedView, keepStrip: false, touchBar: nil)
            } else if let view = basicView?.view {
                let keepStrip = AppSettings.simulatorMode == "bottom" ? AppSettings.showControlStripState : false
                simulator.show(view, keepStrip: keepStrip, touchBar: touchBar)
            }
            return
        }
        if AppSettings.shouldUseCompactControlStripPresentation(
            keepControlStrip: AppSettings.showControlStripState,
            sliderExpanded: expandedNativeSliderItem != nil
        ) {
            presentSystemModal(touchBar, systemTrayItemIdentifier: .controlStripItem)
        } else {
            presentSystemModal(touchBar, placement: 1, systemTrayItemIdentifier: .controlStripItem)
        }
        // macOS can restore its modal close box during presentation. Reapply
        // the user's configured policy on the next main-loop turn so it does
        // not add an unconfigured leading control beside the user's widgets.
        DispatchQueue.main.async {
            if !AppSettings.simulatorEnabled { DFRSystemModalShowsCloseBoxWhenFrontMost(!AppSettings.touchBarEnabled) }
        }
        updateControlStripPresence()
    }

    @objc private func dismissTouchBar() {
        if AppSettings.simulatorEnabled { simulatorInstance?.clear(); return }
        if touchBarContainsAnyItems() {
            minimizeSystemModal(touchBar)
        }
        updateControlStripPresence()
    }

    func clearSimulatorIfPresent() {
        simulatorInstance?.clear()
    }

    @objc func resetControlStrip() {
        dismissTouchBar()
        updateActiveApp()
    }

    func touchBar(_: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        if let expandedNativeSliderItem, expandedNativeSliderItem.identifier == identifier {
            return expandedNativeSliderItem
        }
        if identifier == basicViewIdentifier {
            return basicView
        }

        return nil
    }

    func createItem(forIdentifier identifier: NSTouchBarItem.Identifier, definition item: BarItemDefinition) -> NSTouchBarItem? {
        var barItem: NSTouchBarItem!
        switch item.type {
        case _ where showsStills && !item.type.isQuietToMake:
            let still = item.type.still
            let tile = CustomButtonTouchBarItem(identifier: identifier, title: still.name)
            tile.image = NSImage(systemSymbolName: still.symbol, accessibilityDescription: still.name)
            barItem = tile
        case let .staticButton(title: title):
            barItem = CustomButtonTouchBarItem(identifier: identifier, title: title)
        case .appleScriptTitledButton:
            barItem = CustomButtonTouchBarItem(identifier:identifier,title:"Script disabled")
        case .shellScriptTitledButton:
            barItem = CustomButtonTouchBarItem(identifier:identifier,title:"Script disabled")
        case let .timeButton(formatTemplate: template, timeZone: timeZone, locale: locale):
            barItem = TimeTouchBarItem(identifier: identifier, formatTemplate: template, timeZone: timeZone, locale: locale)
        case .battery:
            barItem = BatteryBarItem(identifier: identifier)
        case let .cpu(refreshInterval: refreshInterval):
            barItem = CPUBarItem(identifier: identifier, refreshInterval: refreshInterval)
        case .ramUsage:
            barItem = RAMUsageBarItem(identifier: identifier)
        case .gpuUsage:
            barItem = GPUUsageBarItem(identifier: identifier)
        case .boardTemperature:
            barItem = BoardTemperatureBarItem(identifier: identifier)
        case .cpuTemperature:
            barItem = CPUTemperatureBarItem(identifier: identifier)
        case let .systemMonitor(metrics: metrics):
            barItem = SystemMonitorBarItem(identifier: identifier, metrics: metrics)
        case let .dock(autoResize: autoResize, filter: regexString):
            if let regexString = regexString {
                guard let regex = try? NSRegularExpression(pattern: regexString, options: []) else {
                    barItem = CustomButtonTouchBarItem(identifier: identifier, title: "Bad regex: '\(regexString)'")
                    break
                }
                barItem = AppScrubberTouchBarItem(identifier: identifier, autoResize: autoResize, filter: regex)
            } else {
                barItem = AppScrubberTouchBarItem(identifier: identifier, autoResize: autoResize)
            }
        case let .appButton(bundleId: bundleId, showLabel: showLabel, title: title):
            barItem = AppLauncherTouchBarItem(identifier: identifier, bundleIdentifier: bundleId, showLabel: showLabel, customTitle: title)
        case let .appBlock(apps: apps, autoResize: autoResize):
            if apps.isEmpty {
                let placeholder = CustomButtonTouchBarItem(identifier: identifier, title: "App block")
                placeholder.image = StudioControlStyle.image("appBlock", fallback: NSImage(systemSymbolName: "rectangle.grid.2x2", accessibilityDescription: "App block"))
                barItem = placeholder
            } else {
                barItem = AppScrubberTouchBarItem(identifier: identifier, autoResize: autoResize, explicitApps: apps)
            }
        case let .windowSnap(mode: mode):
            barItem = WindowSnapBarItem(identifier: identifier, mode: mode)
        case .micMute:
            barItem = MicMuteBarItem(identifier: identifier)
        case .audioOutput:
            barItem = AudioOutputBarItem(identifier: identifier)
        case let .quickShortcut(shortcut: shortcut, title: title):
            barItem = QuickShortcutBarItem(identifier: identifier, shortcut: shortcut, title: title)
        case .sleep:
            let button = CustomButtonTouchBarItem(identifier: identifier, title: "")
            button.image = StudioControlStyle.image("sleep", fallback: NSImage(systemSymbolName: "moon.zzz.fill", accessibilityDescription: "Sleep"))
            button.view.setAccessibilityLabel("Sleep Mac")
            button.view.toolTip = "Put Mac to sleep"
            button.actions.append(ItemAction(trigger: .singleTap) {
                let port = IOPMFindPowerManagement(kIOMainPortDefault)
                if port != 0 {
                    IOPMSleepSystem(port)
                    IOServiceClose(port)
                }
            })
            barItem = button
        case .volume where showsGlassSliders:
            barItem = VolumeViewController(identifier: identifier, glass: true)
        case let .brightness(refreshInterval: interval) where showsGlassSliders:
            barItem = BrightnessViewController(identifier: identifier, refreshInterval: interval, glass: true)
        case .volume:
            let button = CustomButtonTouchBarItem(identifier: identifier, title: "")
            button.image = item.additionalParameters[.image].flatMap { parameter in
                if case let .image(source) = parameter { return source.image }
                return nil
            } ?? sliderEntrySymbol("speaker.wave.2.fill", label: "Volume")
            button.actions.append(ItemAction(trigger: .singleTap) { [weak self] in
                self?.presentExpandedNativeSlider(kind: .volume)
            })
            barItem = button
        case let .brightness(refreshInterval: interval):
            let button = CustomButtonTouchBarItem(identifier: identifier, title: "")
            button.image = item.additionalParameters[.image].flatMap { parameter in
                if case let .image(source) = parameter { return source.image }
                return nil
            } ?? sliderEntrySymbol("sun.max.fill", label: "Brightness")
            button.actions.append(ItemAction(trigger: .singleTap) { [weak self] in
                self?.presentExpandedNativeSlider(kind: .brightness(refreshInterval: interval))
            })
            barItem = button
        case let .resolveColorDial(parameter:parameter,channel:channel,sensitivity:sensitivity):
            guard let parameter = ResolveColorDialParameter(rawValue:parameter),
                  let channel = ResolveColorDialChannel(rawValue:channel) else {
                barItem = CustomButtonTouchBarItem(identifier:identifier,title:"Invalid color dial")
                break
            }
            barItem = ResolveColorDialTouchBarItem(identifier:identifier,parameter:parameter.rawValue,channel:channel.rawValue,sensitivity:sensitivity)
        case let .resolveNumericDial(title:title,step:step,binding:binding):
            barItem = ResolveNumericDialTouchBarItem(identifier:identifier,title:title,step:step,binding:binding)
        case let .resolveTimelineJog(sensitivity:sensitivity):
            barItem = ResolveTimelineJogTouchBarItem(identifier:identifier,sensitivity:sensitivity)
        case let .weather(interval: interval, units: units, api_key: api_key, icon_type: icon_type, city: city):
            if api_key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                barItem = OpenMeteoWeatherBarItem(identifier: identifier, city: city, units: units, refreshInterval: interval, slot: item.studioId)
            } else {
                barItem = WeatherBarItem(identifier: identifier, interval: interval, units: units, api_key: api_key, icon_type: icon_type)
            }
        case let .yandexWeather(interval: interval):
            barItem = YandexWeatherBarItem(identifier: identifier, interval: interval)
        case let .currency(interval: interval, from: from, to: to, full: full):
            barItem = CurrencyBarItem(identifier: identifier, interval: interval, from: from, to: to, full: full)
        case .inputsource:
            barItem = InputSourceBarItem(identifier: identifier)
        case let .music(interval: interval, disableMarquee: disableMarquee):
            barItem = MusicBarItem(identifier: identifier, interval: interval, disableMarquee: disableMarquee)
        case let .group(items: items):
            if AppSettings.simulatorEnabled {
                let button = CustomButtonTouchBarItem(identifier:identifier,title:"Group")
                let place = groupPlaces[identifier]
                button.actions.append(ItemAction(trigger:.singleTap) { [weak self] in
                    self?.enterSubmenu(items,studioId:item.studioId,timerPlace:place)
                })
                barItem = button
            } else {
                barItem = GroupBarItem(identifier: identifier, items: items, studioId: item.studioId)
            }
        case .nightShift:
            barItem = NightShiftBarItem(identifier: identifier)
        case .dnd:
            barItem = DnDBarItem(identifier: identifier)
        case let .pomodoro(workTime: workTime, restTime: restTime):
            barItem = PomodoroBarItem(identifier: identifier, workTime: workTime, restTime: restTime, persistenceKey: pomodoroPersistenceKeys[identifier])
        case let .network(flip: flip, units: units):
            barItem = NetworkBarItem(identifier: identifier, flip: flip, units: units)
        case .darkMode:
            barItem = DarkModeBarItem(identifier: identifier)
        case .swipe:
            barItem = CustomButtonTouchBarItem(identifier:identifier,title:"Script disabled")
        case let .upnext(from: from, to: to, maxToShow: maxToShow, autoResize: autoResize, interval: interval):
            barItem = UpNextScrubberTouchBarItem(identifier: identifier, interval: interval, from: from, to: to, maxToShow: maxToShow, autoResize: autoResize)
        case .notchProfile:
            barItem = NotchProfileBarItem(identifier: identifier)
        case .notchPin:
            barItem = NotchPinBarItem(identifier: identifier)
        case .notchFileShelf:
            barItem = NotchFileShelfBarItem(identifier: identifier)
        case .notchAirDrop:
            barItem = NotchAirDropBarItem(identifier: identifier)
        case .notchScratchpad:
            barItem = NotchScratchpadBarItem(identifier: identifier)
        case .notchMirror:
            barItem = NotchMirrorBarItem(identifier: identifier)
        case .notchClipboard:
            barItem = NotchClipboardBarItem(identifier: identifier)
        case .notchMiniMedia:
            barItem = NotchMiniMediaBarItem(identifier: identifier)
        case .notchRecentTray:
            barItem = NotchRecentTrayBarItem(identifier: identifier)
        case .notchAppVolume:
            barItem = NotchAppVolumeBarItem(identifier: identifier)
        case .notchKeepAwake:
            barItem = NotchKeepAwakeBarItem(identifier: identifier)
        case .notchRunawayAlert:
            barItem = NotchRunawayAlertBarItem(identifier: identifier)
        case .notchMeetingMode:
            barItem = NotchMeetingModeBarItem(identifier: identifier)
        case .notchColorPicker:
            barItem = NotchColorPickerBarItem(identifier: identifier)
        case .notchConvert:
            barItem = NotchConvertBarItem(identifier: identifier)
        }

        let isGroup: Bool = {
            if case .group = item.type { return true }
            return false
        }()
        if !isGroup {
            if let action = self.action(forItem: item), let item = barItem as? CustomButtonTouchBarItem {
                item.actions.append(ItemAction(trigger: .singleTap, action))
            }
            if let longAction = self.longAction(forItem: item), let item = barItem as? CustomButtonTouchBarItem {
                item.actions.append(ItemAction(trigger: .longTap, longAction))
            }

            if let touchBarItem = barItem as? CustomButtonTouchBarItem {
                for action in item.actions {
                    touchBarItem.actions.append(ItemAction(trigger: action.trigger, self.closure(for: action)))
                }
            }
        }
        if item.tapsTransport, let button = barItem as? CustomButtonTouchBarItem { button.keepsNotchOpen = true }
        if case let .bordered(bordered)? = item.additionalParameters[.bordered], let item = barItem as? CustomButtonTouchBarItem {
            item.isBordered = bordered
        }
        if case let .background(color)? = item.additionalParameters[.background], let item = barItem as? CustomButtonTouchBarItem {
            item.backgroundColor = color
            item.notchFill = color
        }
        let autoFitMonitor: Bool = {
            guard case .systemMonitor(metrics: _) = item.type,
                  case let .autoFitContent(enabled)? = item.additionalParameters[.autoFitContent] else { return false }
            return enabled
        }()
        if !autoFitMonitor, case let .width(value)? = item.additionalParameters[.width], let widthBarItem = barItem as? CanSetWidth {
            widthBarItem.setWidth(value: value)
        }
        if case let .image(source)? = item.additionalParameters[.image], let item = barItem as? CustomButtonTouchBarItem {
            item.image = source.image
        }
        if case let .title(value)? = item.additionalParameters[.title] {
            switch item.type {
            case .appButton, .quickShortcut:
                // AppLauncherTouchBarItem and QuickShortcutBarItem manage their own sanitized, clipped, and optional titles.
                break
            default:
                if let item = barItem as? GroupBarItem {
                    item.collapsedRepresentationLabel = value
                } else if let item = barItem as? CustomButtonTouchBarItem {
                    item.title = value
                }
            }
        }
        (barItem as? CustomButtonTouchBarItem)?.notchIdentity = item.notchIdentity
        barItem?.view?.notchStandsAlone = item.notchTall
        barItem?.view?.notchKeepsPlace = item.notchAlone
        return barItem
    }

    func closure(for action: Action) -> (() -> Void)? {
        switch action.value {
        case let .hidKey(keycode: keycode):
            return { HIDPostAuxKey(keycode) }
        case let .keyPress(keycode: keycode):
            return { GenericKeyPress(keyCode: CGKeyCode(keycode)).send() }
        case let .modifiedKeyPress(keycode:keycode,modifiers:modifiers):
            return { GenericKeyPress(keyCode:CGKeyCode(keycode),modifiers:modifiers).send() }
        case .appleScript:
            return nil
        case .shellScript:
            return nil
        case let .openUrl(url: url):
            return {
                if let url = StudioStore.allowedURL(url), NSWorkspace.shared.open(url) {
                    #if DEBUG
                        print("URL was successfully opened")
                    #endif
                } else {
                    print("error", url)
                }
            }
        case let .custom(closure: closure):
            return closure
        case .none:
            return nil
        }
    }

    private enum ExpandedSliderKind {
        case volume
        case brightness(refreshInterval: Double)
    }

    /// Liquid Glass shows volume and brightness as Control Center does: the slider itself.
    private var showsGlassSliders: Bool { NotchGlass.isOn && AppSettings.simulatorEnabled && AppSettings.simulatorMode != "bottom" }

    private func presentExpandedNativeSlider(kind: ExpandedSliderKind) {
        guard AppSettings.touchBarEnabled, expandedNativeSliderItem == nil, let currentBar = touchBar else { return }
        let identifier = NSTouchBarItem.Identifier("com.toxblh.mtmr.expandedSlider.\(UUID().uuidString)")
        let sliderController: NSCustomTouchBarItem
        let minimumSymbol: String
        let maximumSymbol: String
        switch kind {
        case .volume:
            sliderController = VolumeViewController(identifier: identifier)
            minimumSymbol = "speaker.fill"
            maximumSymbol = "speaker.wave.3.fill"
        case let .brightness(refreshInterval):
            sliderController = BrightnessViewController(identifier: identifier, refreshInterval: refreshInterval)
            minimumSymbol = "sun.min.fill"
            maximumSymbol = "sun.max.fill"
        }

        let expandedItem = ExpandedNativeSliderTouchBarItem(
            identifier: identifier,
            slider: sliderController.view,
            minimumSymbol: minimumSymbol,
            maximumSymbol: maximumSymbol,
            onBack: { [weak self] in self?.cancelExpandedNativeSlider(restorePreviousBar: true) }
        )
        expandedNativeSliderItem = expandedItem
        expandedNativeSliderController = sliderController
        barBeforeExpandedNativeSlider = currentBar
        if !AppSettings.simulatorEnabled { minimizeSystemModal(currentBar) }

        let expandedBar = NSTouchBar()
        expandedBar.delegate = self
        expandedBar.defaultItemIdentifiers = [identifier]
        touchBar = expandedBar
        presentTouchBar()
    }

    private func sliderEntrySymbol(_ name: String, label: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        )
    }

    private func cancelExpandedNativeSlider(restorePreviousBar: Bool) {
        guard expandedNativeSliderItem != nil else { return }
        if !AppSettings.simulatorEnabled, let activeBar = touchBar { minimizeSystemModal(activeBar) }
        let previousBar = barBeforeExpandedNativeSlider
        expandedNativeSliderItem = nil
        expandedNativeSliderController = nil
        barBeforeExpandedNativeSlider = nil
        if restorePreviousBar, let previousBar {
            touchBar = previousBar
            presentTouchBar()
        } else if let previousBar {
            touchBar = previousBar
        }
    }

    func action(forItem item: BarItemDefinition) -> (() -> Void)? {
        switch item.legacyAction {
        case let .hidKey(keycode: keycode):
            return { HIDPostAuxKey(keycode) }
        case let .keyPress(keycode: keycode):
            return { GenericKeyPress(keyCode: CGKeyCode(keycode)).send() }
        case .appleScript:
            return nil
        case .shellScript:
            return nil
        case let .openUrl(url: url):
            return {
                if let url = StudioStore.allowedURL(url), NSWorkspace.shared.open(url) {
                    #if DEBUG
                        print("URL was successfully opened")
                    #endif
                } else {
                    print("error", url)
                }
            }
        case let .custom(closure: closure):
            return closure
        case .none:
            return nil
        }
    }

    func longAction(forItem item: BarItemDefinition) -> (() -> Void)? {
        switch item.legacyLongAction {
        case let .hidKey(keycode: keycode):
            return { HIDPostAuxKey(keycode) }
        case let .keyPress(keycode: keycode):
            return { GenericKeyPress(keyCode: CGKeyCode(keycode)).send() }
        case .appleScript:
            return nil
        case .shellScript:
            return nil
        case let .openUrl(url: url):
            return {
                if let url = StudioStore.allowedURL(url), NSWorkspace.shared.open(url) {
                    #if DEBUG
                        print("URL was successfully opened")
                    #endif
                } else {
                    print("error", url)
                }
            }
        case let .custom(closure: closure):
            return closure
        case .none:
            return nil
        }
    }
}

protocol CanSetWidth {
    func setWidth(value: CGFloat)
}

extension NSCustomTouchBarItem: CanSetWidth {
    func setWidth(value: CGFloat) {
        if let buttonItem = self as? CustomButtonTouchBarItem {
            buttonItem.setStudioConfiguredWidth(value)
            return
        }
        view.widthAnchor.constraint(equalToConstant: value).isActive = true
    }
}

extension NSPopoverTouchBarItem: CanSetWidth {
    func setWidth(value: CGFloat) {
        view?.widthAnchor.constraint(equalToConstant: value).isActive = true
    }
}

extension BarItemDefinition {
    var align: Align {
        if case let .align(result)? = additionalParameters[.align] {
            return result
        }
        return .center
    }
}

final class ExpandedNativeSliderTouchBarItem: NSCustomTouchBarItem {
    private let onBack: () -> Void
    private(set) var backButton: NSButton!
    private(set) var sliderRow: NSStackView!

    init(identifier: NSTouchBarItem.Identifier, slider: NSView?, minimumSymbol: String, maximumSymbol: String, onBack: @escaping () -> Void) {
        self.onBack = onBack
        super.init(identifier: identifier)

        backButton = NSButton(title: "Back", target: self, action: #selector(goBack))
        backButton.bezelStyle = .rounded
        backButton.setAccessibilityLabel("Back to Touch Bar")

        let minimum = endpointView(symbol: minimumSymbol, label: "Minimum")
        let maximum = endpointView(symbol: maximumSymbol, label: "Maximum")
        let slider = slider ?? NSSlider()
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 340).isActive = true

        sliderRow = NSStackView(views: [minimum, slider, maximum])
        sliderRow.orientation = .horizontal
        sliderRow.alignment = .centerY
        sliderRow.distribution = .fill
        sliderRow.spacing = 14
        sliderRow.translatesAutoresizingMaskIntoConstraints = false

        // Give the centered slider its own column, with Back anchored at the
        // leading edge of the full-width Touch Bar item.
        let fullWidthView = NSView(frame: CGRect(x: 0, y: 0, width: StudioLayout.width, height: 30))
        backButton.translatesAutoresizingMaskIntoConstraints = false
        sliderRow.translatesAutoresizingMaskIntoConstraints = false
        fullWidthView.addSubview(backButton)
        fullWidthView.addSubview(sliderRow)
        let preferredWidth = fullWidthView.widthAnchor.constraint(equalToConstant: StudioLayout.width)
        preferredWidth.priority = .defaultLow
        NSLayoutConstraint.activate([
            preferredWidth,
            fullWidthView.heightAnchor.constraint(equalToConstant: 30),
            backButton.leadingAnchor.constraint(equalTo: fullWidthView.leadingAnchor, constant: 12),
            backButton.centerYAnchor.constraint(equalTo: fullWidthView.centerYAnchor),
            sliderRow.centerXAnchor.constraint(equalTo: fullWidthView.centerXAnchor),
            sliderRow.centerYAnchor.constraint(equalTo: fullWidthView.centerYAnchor)
        ])
        view = fullWidthView
    }

    required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func endpointView(symbol: String, label: String) -> NSImageView {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        ) ?? NSImage()
        let imageView = NSImageView(image: image)
        imageView.imageScaling = .scaleProportionallyDown
        imageView.setAccessibilityLabel(label)
        imageView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 18).isActive = true
        return imageView
    }

    @objc private func goBack() { onBack() }
}

private extension ItemType {
    /// Making one of these reads nothing private, goes nowhere and starts nothing.
    var isQuietToMake: Bool {
        switch self {
        case .staticButton, .timeButton, .battery, .group, .sleep, .volume, .notchProfile, .notchPin: return true
        default: return false
        }
    }

    /// The name and picture of the tile that stands in for any other.
    var still: (name: String, symbol: String) {
        switch self {
        case .dock: return ("Dock", "dock.rectangle")
        case .appBlock: return ("Apps", "square.grid.2x2")
        case .windowSnap: return ("Snap", "rectangle.split.2x1")
        case .brightness: return ("Brightness", "sun.max.fill")
        case .upnext: return ("Up Next", "calendar")
        default: return (notchIdentity.name, notchIdentity.symbol.isEmpty ? "square.dashed" : notchIdentity.symbol)
        }
    }
}
