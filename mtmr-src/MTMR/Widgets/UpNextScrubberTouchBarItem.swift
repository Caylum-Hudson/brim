//
//  UpNextScrubberTouchBarItems.swift
//  MTMR
//
//  Created by Connor Meehan on 13/7/20.
//  Copyright © 2020 Anton Palgunov. All rights reserved.
// 
//

import Cocoa
import EventKit

class UpNextScrubberTouchBarItem: NSCustomTouchBarItem {
    // Dependencies
    private let scrollView = NSScrollView()
    private var activity: NSBackgroundActivityScheduler? // Update scheduler
    private let interval: TimeInterval
    private var eventSources: [IUpNextSource] = []
    private var items: [UpNextItem] = []
    private var activeObserver: NSObjectProtocol?

    // Settings
    private var futureSearchCutoff: Double
    private var pastSearchCutoff: Double
    private var maxToShow: Int
    private var widthConstraint: NSLayoutConstraint?
    private var autoResize: Bool = false

    private var calendarSource: UpNextCalenderSource?
    private var reminderSource: UpNextReminderSource?

    init(identifier: NSTouchBarItem.Identifier, interval: TimeInterval, from: Double, to: Double, maxToShow: Int, autoResize: Bool) {
        self.interval = interval
        pastSearchCutoff = from * 3600
        futureSearchCutoff = to * 3600
        self.maxToShow = max(1, maxToShow)
        self.autoResize = autoResize
        super.init(identifier: identifier)
        view = scrollView

        let refresh: () -> Void = { [weak self] in self?.updateView() }
        let cal = UpNextCalenderSource(updateCallback: refresh)
        self.calendarSource = cal
        self.eventSources.append(cal)
        let reminders = UpNextReminderSource(updateCallback: refresh)
        self.reminderSource = reminders
        self.eventSources.append(reminders)

        activeObserver = NotificationCenter.default.addObserver(
            forName: BrimActivityGate.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateView()
            self?.startUpdates()
        }
        startUpdates()
        updateView()
    }

    /// Runs only while someone can see the events, then starts again when the notch opens.
    private func startUpdates() {
        guard activity == nil else { return }
        let activity = NSBackgroundActivityScheduler(identifier: "\(identifier.rawValue).updateCheck")
        activity.interval = max(15, interval)
        activity.repeats = true
        activity.qualityOfService = .utility
        activity.schedule { [weak self] (completion: NSBackgroundActivityScheduler.CompletionHandler) in
            if BrimActivityGate.shared.shouldPoll() {
                self?.updateView()
            } else {
                DispatchQueue.main.async { self?.stopUpdates() }
            }
            completion(.finished)
        }
        self.activity = activity
    }

    private func stopUpdates() {
        // It may have opened again in the meantime.
        guard !BrimActivityGate.shared.shouldPoll() else { return }
        activity?.invalidate()
        activity = nil
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        activity?.invalidate()
        eventSources.removeAll()
        items.removeAll()
    }

    private func updateView() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.updateView() }
            return
        }
        // Access can have been turned on or off in System Settings since the last look.
        calendarSource?.refreshPermission()
        reminderSource?.refreshPermission()
        let events = getUpcomingEvents().sorted { $0.startDate < $1.startDate }
        if events.isEmpty, let cal = calendarSource {
            showPrompt(UpNextCalenderSource.emptyState(for: UpNextCalenderSource.authorizationStatus()), for: cal)
            return
        }
        promptItem = nil
        items = events.prefix(maxToShow).map { event in
            let item = UpNextItem(event: event)
            item.backgroundColor = getBackgroundColor(event: event)
            item.actions.append(ItemAction(trigger: .singleTap) { [weak self] in
                self?.handleTap(event: event)
            })
            return item
        }
        reloadData()
        updateSize()
    }

    private var promptItem: CustomButtonTouchBarItem?

    /// What stands in for the events: how to get at the calendar, or that nothing is on.
    private func showPrompt(_ state: UpNextCalenderSource.EmptyState, for cal: UpNextCalenderSource) {
        let title: String, label: String, tip: String, action: () -> Void
        switch state {
        case .notAsked:
            title = "Connect Calendar"
            label = title
            tip = "Click to grant Calendar access for Up Next"
            action = { [weak cal] in cal?.requestPermissionOnUserAction() }
        case .accessOff:
            title = "Turn On Calendar"
            label = "Calendar access is off. Open Calendar settings"
            tip = "Calendar access is off. Click to turn it on in System Settings"
            action = { StudioPermissions.openPrivacySettings("Calendars") }
        case .noEvents:
            title = "No upcoming events"
            label = "No upcoming events. Open Calendar"
            tip = "Nothing coming up. Click to open Calendar"
            action = { Self.openApp(UpNextCalenderSource.bundleIdentifier) }
        }
        let prompt = CustomButtonTouchBarItem(
            identifier: NSTouchBarItem.Identifier("\(identifier.rawValue).prompt"),
            title: " \(title) "
        )
        // Without its icon, the empty message fits the widget's usual width.
        if state != .noEvents {
            prompt.image = StudioControlStyle.image(
                "upnext",
                fallback: NSImage(systemSymbolName: "calendar.badge.plus", accessibilityDescription: label)
            )
        }
        prompt.view.toolTip = tip
        prompt.view.setAccessibilityLabel(label)
        prompt.actions.append(ItemAction(trigger: .singleTap, action))
        let stackView = NSStackView(views: [prompt.view])
        stackView.spacing = 5
        stackView.orientation = .horizontal
        items = []
        promptItem = prompt
        showOnGlass(stackView, [prompt])
        scrollView.documentView = stackView
        updateSize()
    }

#if STUDIO_SELF_TEST
    var debugPrompt: CustomButtonTouchBarItem? { promptItem }
    func debugRefresh() { updateView() }
    /// Shows a state without giving the widget a real calendar to read.
    func debugShowPrompt(_ state: UpNextCalenderSource.EmptyState) { calendarSource.map { showPrompt(state, for: $0) } }
#endif

    private func reloadData() {
        let stackView = NSStackView(views: items.compactMap { $0.view })
        stackView.spacing = 5
        stackView.orientation = .horizontal
        showOnGlass(stackView, items)
        let visibleRect = self.scrollView.documentVisibleRect
        self.scrollView.documentView = stackView
        stackView.scroll(visibleRect.origin)
    }

    /// On Liquid Glass every event is a module of its own, on Control Center's grid.
    private func showOnGlass(_ stack: NSStackView, _ items: [CustomButtonTouchBarItem]) {
        guard NotchGlass.isBuilding else { return }
        stack.spacing = NotchGlass.gap
        stack.heightAnchor.constraint(equalToConstant: NotchGlass.unit).isActive = true
        for item in items {
            item.view.widthAnchor.constraint(equalToConstant: NotchGlass.size(of: item.notchReadout).ideal).isActive = true
            item.view.heightAnchor.constraint(equalToConstant: NotchGlass.unit).isActive = true
        }
        scrollView.drawsBackground = false
    }

    func updateSize() {
        if self.autoResize {
            self.widthConstraint?.isActive = false

            let width = max(64, self.scrollView.documentView?.fittingSize.width ?? 64)
            let constraint = self.scrollView.widthAnchor.constraint(equalToConstant: width)
            constraint.priority = .defaultHigh
            constraint.isActive = true
            self.widthConstraint = constraint
        }
    }

    private func getUpcomingEvents() -> [UpNextEventModel] {
        var upcomingEvents: [UpNextEventModel] = []
        let dateLowerBounds = Date(timeIntervalSinceNow: self.pastSearchCutoff)
        let dateUpperBounds = Date(timeIntervalSinceNow: self.futureSearchCutoff)

        for eventSource in self.eventSources where eventSource.hasPermission {
            let events = eventSource.getUpcomingEvents(dateLowerBounds: dateLowerBounds, dateUpperBounds: dateUpperBounds)
            upcomingEvents.append(contentsOf: events)
        }
        return upcomingEvents
    }

    private func handleTap(event: UpNextEventModel) {
        // Hold Shift to open Calendar/Reminders instead of joining directly.
        let forceOpenApp = NSEvent.modifierFlags.contains(.shift)
        if !forceOpenApp, let joinURL = event.meetingURL {
            NSWorkspace.shared.open(joinURL)
            return
        }
        switchToApp(event: event)
    }

    public func switchToApp(event: UpNextEventModel) {
        let bundleIdentifier: String
        switch event.sourceType {
        case .iCalendar:
            bundleIdentifier = UpNextCalenderSource.bundleIdentifier
        case .reminders:
            bundleIdentifier = UpNextReminderSource.bundleIdentifier
        }

        Self.openApp(bundleIdentifier)
    }

    private static func openApp(_ bundleIdentifier: String) {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    func getBackgroundColor(startDate: Date) -> NSColor {
        let distance = startDate.timeIntervalSinceReferenceDate / 60 - Date().timeIntervalSinceReferenceDate / 60
        if distance < 0 {
            return NSColor.systemBlue
        } else if distance < 30 {
            return NSColor.systemRed
        }
        return NSColor.clear
    }

    private func getBackgroundColor(event: UpNextEventModel) -> NSColor {
        let distance = event.startDate.timeIntervalSinceReferenceDate / 60 - Date().timeIntervalSinceReferenceDate / 60
        switch event.sourceType {
        case .reminders:
            if distance < 0 {
                return NSColor.systemOrange.withAlphaComponent(0.75)
            }
            return NSColor.systemIndigo.withAlphaComponent(0.45)
        case .iCalendar:
            if event.meetingURL != nil && distance <= 15 && distance >= -60 {
                return NSColor.systemGreen.withAlphaComponent(0.78)
            }
            return getBackgroundColor(startDate: event.startDate)
        }
    }
}

private class UpNextItem: CustomButtonTouchBarItem {
    static let df: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private let eventTitle: String
    private let time: String
    private let symbol: String

    /// The event's name over its time, as a Liquid Glass capsule says things.
    override var notchReadout: NotchReadout {
        guard NotchGlass.isOn else { return super.notchReadout }
        var readout = baseReadout()
        readout.symbol = symbol
        readout.image = nil
        readout.name = time
        readout.kind = .value(eventTitle)
        return readout
    }

    init(event: UpNextEventModel) {
        eventTitle = event.title
        time = UpNextItem.df.string(from: event.startDate)
        symbol = event.sourceType == .reminders ? "checklist" : event.meetingURL != nil ? "video.fill" : "calendar"
        let identifier = UpNextItem.getIdentifier(event: event)
        let title = UpNextItem.getTitle(event: event)
        super.init(identifier: NSTouchBarItem.Identifier(rawValue: identifier), title: title)

        switch event.sourceType {
        case .reminders:
            let sym = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Reminder")
            sym?.size = NSSize(width: 16, height: 16)
            sym?.isTemplate = true
            image = sym
            view.toolTip = "Reminder: \(event.title) (click to open Reminders)"
            view.setAccessibilityLabel("Reminder: \(event.title)")
        case .iCalendar:
            if let joinURL = event.meetingURL {
                let sym = NSImage(systemSymbolName: "video.fill", accessibilityDescription: "Join Meeting")
                sym?.size = NSSize(width: 16, height: 16)
                sym?.isTemplate = true
                image = sym
                view.toolTip = "Click to join \(event.title) (\(joinURL.host ?? "meeting")) · ⇧-click to open Calendar"
                view.setAccessibilityLabel("Join \(event.title)")
            } else {
                image = StudioControlStyle.image(
                    "upnext",
                    fallback: NSImage(systemSymbolName: "calendar.badge.clock", accessibilityDescription: "Calendar")
                )
                view.toolTip = "Calendar event: \(event.title) (click to open Calendar)"
                view.setAccessibilityLabel("Calendar: \(event.title)")
            }
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func getTitle(event: UpNextEventModel) -> String {
        let startDateString = UpNextItem.df.string(from: event.startDate)
        switch event.sourceType {
        case .reminders:
            return " Task: \(event.title) · \(startDateString) "
        case .iCalendar:
            if event.meetingURL != nil {
                let mins = event.startDate.timeIntervalSinceNow / 60
                if mins <= 15 && mins >= -60 {
                    return " Join: \(event.title) "
                }
            }
            return " \(event.title) - \(startDateString) "
        }
    }

    private static func getIdentifier(event: UpNextEventModel) -> String {
        let prefix: String
        switch event.sourceType {
        case .iCalendar:
            prefix = "com.mtmr.iCalendarEvent"
        case .reminders:
            prefix = "com.mtmr.iReminder"
        }
        return "\(prefix).\(UUID().uuidString)"
    }
}

enum UpNextSourceType {
    case iCalendar
    case reminders
}

struct UpNextEventModel {
    let title: String
    let startDate: Date
    let sourceType: UpNextSourceType
    let meetingURL: URL?

    init(title: String, startDate: Date, sourceType: UpNextSourceType, meetingURL: URL? = nil) {
        self.title = title
        self.startDate = startDate
        self.sourceType = sourceType
        self.meetingURL = meetingURL
    }
}

// MARK: - Meeting Link Detection

private enum UpNextMeetingLinkParser {
    private static let meetingHosts: [String] = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com",
        "webex.com", "facetime.apple.com", "whereby.com", "around.co",
        "meet.jit.si", "cal.com", "app.gather.town", "riverside.fm",
    ]

    private static let linkDetector: NSDataDetector? = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func extractMeetingURL(from event: EKEvent) -> URL? {
        if let url = event.url, isMeetingURL(url) {
            return url
        }
        let candidates = [event.location, event.notes].compactMap { $0 }
        for text in candidates where !text.isEmpty {
            let range = NSRange(location: 0, length: (text as NSString).length)
            if let matches = linkDetector?.matches(in: text, options: [], range: range) {
                for match in matches {
                    if let url = match.url, isMeetingURL(url) {
                        return url
                    }
                }
            }
        }
        return nil
    }

    private static func isMeetingURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" || scheme == "zoommtg" else {
            return false
        }
        if scheme == "zoommtg" { return true }
        guard let host = url.host?.lowercased() else { return false }
        return meetingHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

// MARK: - Event Sources (Lazy EventKit)

protocol IUpNextSource {
    static var bundleIdentifier: String { get }
    var hasPermission: Bool { get }
    var updateCallback: () -> Void { get set }

    init(updateCallback: @escaping () -> Void)
    func getUpcomingEvents(dateLowerBounds: Date, dateUpperBounds: Date) -> [UpNextEventModel]
}

class UpNextCalenderSource: IUpNextSource {
    static public let bundleIdentifier: String = "com.apple.iCal"

    public var hasPermission: Bool = false
    private var eventStore: EKEventStore?
    internal var updateCallback: () -> Void
    private var changeObserver: NSObjectProtocol?

    enum EmptyState { case notAsked, accessOff, noEvents }

    /// Tests stand in for this, so a check reads no real calendar.
    static var authorizationStatus: () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .event) }

    /// Reading events needs full access: write-only access, new in macOS 14, isn't enough.
    static func hasFullAccess(_ status: EKAuthorizationStatus) -> Bool {
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }

    static func emptyState(for status: EKAuthorizationStatus) -> EmptyState {
        if status == .notDetermined { return .notAsked }
        return hasFullAccess(status) ? .noEvents : .accessOff
    }

    required init(updateCallback: @escaping () -> Void = {}) {
        self.updateCallback = updateCallback
        refreshPermission()
    }

    func refreshPermission() {
        let granted = Self.hasFullAccess(Self.authorizationStatus())
        guard granted != hasPermission else { return }
        hasPermission = granted
        if granted { attachStoreIfNeeded() } else { releaseStore() }
    }

    var canRequestPermission: Bool {
        !hasPermission && Self.authorizationStatus() == .notDetermined
    }

    func requestPermissionOnUserAction() {
        guard canRequestPermission else { return }
        attachStoreIfNeeded()
        NotchApprovalHold.begin()
        let finish: (Bool) -> Void = { [weak self] granted in
            DispatchQueue.main.async {
                NotchApprovalHold.end()
                self?.hasPermission = granted
                if !granted { self?.releaseStore() }
                self?.handleUpdate()
            }
        }
        if #available(macOS 14, *) {
            eventStore?.requestFullAccessToEvents { granted, _ in finish(granted) }
        } else {
            eventStore?.requestAccess(to: .event) { granted, _ in finish(granted) }
        }
    }

    private func attachStoreIfNeeded() {
        guard eventStore == nil else { return }
        let store = EKEventStore()
        eventStore = store
        changeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.handleUpdate()
        }
    }

    private func releaseStore() {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
        eventStore = nil
    }

    deinit {
        releaseStore()
    }

    public func handleUpdate() {
        self.handleUpdate(note: Notification(name: Notification.Name("refresh view")))
    }

    public func handleUpdate(note: Notification) {
        self.updateCallback()
    }

    public func getUpcomingEvents(dateLowerBounds: Date, dateUpperBounds: Date) -> [UpNextEventModel] {
        guard hasPermission, let store = eventStore else { return [] }
        var upcomingEvents: [UpNextEventModel] = []
        let calendars = store.calendars(for: .event)
        let predicate = store.predicateForEvents(withStart: dateLowerBounds, end: dateUpperBounds, calendars: calendars)
        let events = store.events(matching: predicate)
        for event in events {
            guard let startDate = event.startDate else { continue }
            let title = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            upcomingEvents.append(UpNextEventModel(
                title: title.isEmpty ? "Untitled Event" : title,
                startDate: startDate,
                sourceType: .iCalendar,
                meetingURL: UpNextMeetingLinkParser.extractMeetingURL(from: event)
            ))
        }
        return upcomingEvents
    }
}

/// Optional Reminders source — only activates when Reminders permission is already granted
/// (never triggers an unprompted permission dialog) and caches fetched reminders asynchronously.
final class UpNextReminderSource: IUpNextSource {
    static let bundleIdentifier: String = "com.apple.reminders"

    var hasPermission: Bool = false
    var updateCallback: () -> Void
    private var eventStore: EKEventStore?
    private var changeObserver: NSObjectProtocol?
    private let cacheLock = NSLock()
    private var cachedReminders: [UpNextEventModel] = []
    private var isFetching = false

    /// Tests stand in for these, so a check reads no real reminders.
    static var authorizationStatus: () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .reminder) }
    static var fetch: (EKEventStore, Date, Date, @escaping ([UpNextEventModel]) -> Void) -> Void =
        isSelfTestBuild ? { _, _, _, done in done([]) } : { fetchReminders(from: $0, $1, to: $2, done: $3) }

    required init(updateCallback: @escaping () -> Void = {}) {
        self.updateCallback = updateCallback
        refreshPermission()
    }

    /// Only reads the status, so it can never ask for access.
    func refreshPermission() {
        let granted = UpNextCalenderSource.hasFullAccess(Self.authorizationStatus())
        guard granted != hasPermission else { return }
        hasPermission = granted
        guard granted else { return releaseStore() }
        let store = EKEventStore()
        eventStore = store
        changeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refreshRemindersCache(dateLowerBounds: Date(timeIntervalSinceNow: -3600), dateUpperBounds: Date(timeIntervalSinceNow: 24 * 3600))
        }
    }

    private func releaseStore() {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
        eventStore = nil
        cacheLock.lock()
        cachedReminders = []
        // A fetch cut off with its store may never answer.
        isFetching = false
        cacheLock.unlock()
    }

    deinit {
        releaseStore()
    }

    func getUpcomingEvents(dateLowerBounds: Date, dateUpperBounds: Date) -> [UpNextEventModel] {
        guard hasPermission else { return [] }
        refreshRemindersCache(dateLowerBounds: dateLowerBounds, dateUpperBounds: dateUpperBounds)
        cacheLock.lock()
        let snapshot = cachedReminders.filter { $0.startDate >= dateLowerBounds && $0.startDate <= dateUpperBounds }
        cacheLock.unlock()
        return snapshot
    }

    private func refreshRemindersCache(dateLowerBounds: Date, dateUpperBounds: Date) {
        guard hasPermission, let store = eventStore else { return }
        cacheLock.lock()
        if isFetching {
            cacheLock.unlock()
            return
        }
        isFetching = true
        cacheLock.unlock()

        Self.fetch(store, dateLowerBounds, dateUpperBounds) { [weak self] mapped in
            guard let self else { return }
            self.cacheLock.lock()
            let changed = mapped.map(\.title) != self.cachedReminders.map(\.title)
                || mapped.map(\.startDate) != self.cachedReminders.map(\.startDate)
            self.cachedReminders = mapped
            self.isFetching = false
            self.cacheLock.unlock()
            if changed {
                DispatchQueue.main.async { [weak self] in
                    self?.updateCallback()
                }
            }
        }
    }

    private static func fetchReminders(from store: EKEventStore, _ start: Date, to end: Date, done: @escaping ([UpNextEventModel]) -> Void) {
        let calendars = store.calendars(for: .reminder)
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: start, ending: end, calendars: calendars)
        store.fetchReminders(matching: predicate) { reminders in
            let cal = Calendar.current
            done((reminders ?? []).compactMap { reminder in
                guard let components = reminder.dueDateComponents,
                      let dueDate = cal.date(from: components) else { return nil }
                let title = (reminder.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return UpNextEventModel(
                    title: title.isEmpty ? "Reminder" : title,
                    startDate: dueDate,
                    sourceType: .reminders
                )
            })
        }
    }
}
