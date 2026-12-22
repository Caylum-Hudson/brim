//
//  NotchMeetingModeItem.swift
//  MTMR
//
//  Feature #4: Meeting & Screen-Share Mode (0% Idle CPU, Zero Account Linking)
//  - Next Meeting + 1-Click Join from local macOS EventKit (no OAuth, no polling)
//  - Auto Call Detection via event-driven CoreAudio mic & CoreMediaIO camera listeners
//  - 1-Click Screen-Share Safe Mode (hide Desktop icons + enable Do Not Disturb, auto-restores)
//

import Cocoa
import CoreAudio
import CoreMediaIO
import EventKit

// MARK: - Styling Helpers

private var meetingAccent: NSColor { NotchPalette.current.rim }

private func meetingAttributedTitle(_ text: String, color: NSColor = NSColor(white: 1.0, alpha: 0.94)) -> NSAttributedString {
    let attrs: [NSAttributedString.Key: Any] = [
        .foregroundColor: color,
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .baselineOffset: 0.5,
    ]
    let attributed = NSMutableAttributedString(string: text, attributes: attrs)
    attributed.setAlignment(.center, range: NSRange(location: 0, length: attributed.length))
    return attributed
}

private func meetingSymbol(_ name: String, description: String, size: CGFloat = 14, color: NSColor? = nil) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: description) else { return nil }
    if let color {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let img = base.withSymbolConfiguration(cfg) ?? base
        img.isTemplate = false
        return img
    }
    base.size = NSSize(width: size, height: size)
    base.isTemplate = true
    return base
}

// MARK: - Meeting Link Extractor (Pure Local Regex / DataDetector)

struct ExtractedMeetingLink: Equatable {
    let url: URL
    let provider: String
}

enum MeetingLinkExtractor {
    private static let providers: [(suffix: String, name: String)] = [
        ("zoom.us", "Zoom"),
        ("zoomgov.com", "Zoom"),
        ("meet.google.com", "Meet"),
        ("teams.microsoft.com", "Teams"),
        ("teams.live.com", "Teams"),
        ("webex.com", "Webex"),
        ("facetime.apple.com", "FaceTime"),
        ("discord.gg", "Discord"),
        ("discord.com", "Discord"),
        ("whereby.com", "Whereby"),
        ("meet.jit.si", "Jitsi"),
        ("around.co", "Around"),
        ("gather.town", "Gather"),
        ("app.slack.com", "Huddle"),
        ("cal.com", "Cal"),
    ]

    static func providerName(for url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        for entry in providers {
            if host == entry.suffix || host.hasSuffix("." + entry.suffix) {
                return entry.name
            }
        }
        return nil
    }

    static func extract(url: URL?, location: String?, notes: String?) -> ExtractedMeetingLink? {
        var candidates: [URL] = []
        if let url, let safe = StudioStore.allowedURL(url.absoluteString) {
            candidates.append(safe)
        }
        for field in [location, notes] {
            guard let text = field, !text.isEmpty else { continue }
            candidates.append(contentsOf: urlsInText(text))
        }

        for candidate in candidates {
            if let provider = providerName(for: candidate) {
                return ExtractedMeetingLink(url: candidate, provider: provider)
            }
        }
        return nil
    }

    private static func urlsInText(_ text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(location: 0, length: (text as NSString).length)
        var found: [URL] = []
        detector.enumerateMatches(in: text, options: [], range: range) { result, _, _ in
            guard let url = result?.url,
                  let safe = StudioStore.allowedURL(url.absoluteString) else { return }
            found.append(safe)
        }
        return found
    }
}

// MARK: - Event-Driven Call Hardware Monitor (CoreAudio + CoreMediaIO, 0% Idle CPU)

struct CallHardwareState: Equatable {
    let isMicRunning: Bool
    let isMicMuted: Bool
    let isCameraRunning: Bool

    var isOnCall: Bool { isMicRunning || isCameraRunning }
}

final class MeetingHardwareMonitor {
    private static let audioQueue = DispatchQueue(label: "nz.caylum.brim.meetingHardware", qos: .utility)

    var onChange: ((CallHardwareState) -> Void)?
    private var defaultInputListener: AudioObjectPropertyListenerBlock?
    private var observedDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var runningListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var savedVolumeBeforeMute: Float32 = 1.0
    private var savedVolumeDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)

    init() {
        installSystemInputListener()
        rebindInputDeviceListeners()
    }

    deinit {
        removeAllListeners()
    }

    func readStateAsync(completion: @escaping (CallHardwareState) -> Void) {
        Self.audioQueue.async { [weak self] in
            let state = self?.readStateSync() ?? CallHardwareState(isMicRunning: false, isMicMuted: false, isCameraRunning: false)
            DispatchQueue.main.async { completion(state) }
        }
    }

    func toggleMicMute(completion: @escaping (CallHardwareState) -> Void) {
        Self.audioQueue.async { [weak self] in
            guard let self else { return }
            if let deviceID = Self.defaultInputDeviceID() {
                var handled = false
                if let muted = Self.readMuteProperty(deviceID: deviceID),
                   Self.setMuteProperty(deviceID: deviceID, muted: !muted) {
                    handled = true
                }
                if !handled, let vol = Self.readVolumeScalar(deviceID: deviceID) {
                    if vol > 0.001 {
                        self.savedVolumeBeforeMute = vol
                        self.savedVolumeDeviceID = deviceID
                        _ = Self.setVolumeScalar(deviceID: deviceID, volume: 0.0)
                    } else {
                        let restore = (self.savedVolumeDeviceID == deviceID && self.savedVolumeBeforeMute > 0.001)
                            ? self.savedVolumeBeforeMute : 1.0
                        _ = Self.setVolumeScalar(deviceID: deviceID, volume: restore)
                    }
                }
            }
            let state = self.readStateSync()
            DispatchQueue.main.async { completion(state) }
        }
    }

    private func notifyChange() {
        let state = readStateSync()
        DispatchQueue.main.async { [weak self] in
            self?.onChange?(state)
        }
    }

    private func readStateSync() -> CallHardwareState {
        let micDevice = Self.defaultInputDeviceID()
        let micRunning = micDevice.map { Self.isAudioDeviceRunningSomewhere($0) } ?? false
        let micMuted: Bool
        if let dev = micDevice {
            if let m = Self.readMuteProperty(deviceID: dev) {
                micMuted = m
            } else if let v = Self.readVolumeScalar(deviceID: dev) {
                if v > 0.001 {
                    savedVolumeBeforeMute = v
                    savedVolumeDeviceID = dev
                }
                micMuted = v <= 0.001
            } else {
                micMuted = false
            }
        } else {
            micMuted = false
        }
        let camRunning = Self.isAnyCameraRunningSomewhere()
        return CallHardwareState(isMicRunning: micRunning, isMicMuted: micMuted, isCameraRunning: camRunning)
    }

    private func installSystemInputListener() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.rebindInputDeviceListeners()
            self?.notifyChange()
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.audioQueue, block) == noErr {
            defaultInputListener = block
        }
    }

    private func rebindInputDeviceListeners() {
        removeDeviceListeners()
        guard let deviceID = Self.defaultInputDeviceID() else { return }
        observedDeviceID = deviceID

        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let runBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.notifyChange()
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &runAddr, Self.audioQueue, runBlock) == noErr {
            runningListener = runBlock
        }

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &muteAddr) {
            let muteBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.notifyChange()
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, Self.audioQueue, muteBlock) == noErr {
                muteListener = muteBlock
            }
        }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &volAddr) {
            let volBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.notifyChange()
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, Self.audioQueue, volBlock) == noErr {
                volumeListener = volBlock
            }
        }
    }

    private func removeDeviceListeners() {
        let dev = observedDeviceID
        guard dev != AudioObjectID(kAudioObjectUnknown) else { return }
        if let block = runningListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.audioQueue, block)
            runningListener = nil
        }
        if let block = muteListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.audioQueue, block)
            muteListener = nil
        }
        if let block = volumeListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.audioQueue, block)
            volumeListener = nil
        }
        observedDeviceID = AudioObjectID(kAudioObjectUnknown)
    }

    private func removeAllListeners() {
        removeDeviceListeners()
        if let block = defaultInputListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.audioQueue, block)
            defaultInputListener = nil
        }
    }

    // MARK: CoreAudio / CoreMediaIO Queries

    private static func defaultInputDeviceID() -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
              dev != AudioObjectID(kAudioObjectUnknown) else { return nil }
        return dev
    }

    private static func isAudioDeviceRunningSomewhere(_ deviceID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    private static func readMuteProperty(deviceID: AudioObjectID) -> Bool? {
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
                return muted != 0
            }
        }
        return nil
    }

    @discardableResult
    private static func setMuteProperty(deviceID: AudioObjectID, muted: Bool) -> Bool {
        var success = false
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(deviceID, &addr),
                  AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr,
                  settable.boolValue else { continue }
            var value: UInt32 = muted ? 1 : 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &value) == noErr {
                success = true
                if element == kAudioObjectPropertyElementMain { break }
            }
        }
        return success
    }

    private static func readVolumeScalar(deviceID: AudioObjectID) -> Float32? {
        for element in [kAudioObjectPropertyElementMain, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var vol: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                return vol
            }
        }
        return nil
    }

    @discardableResult
    private static func setVolumeScalar(deviceID: AudioObjectID, volume: Float32) -> Bool {
        var success = false
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(deviceID, &addr),
                  AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr,
                  settable.boolValue else { continue }
            var val = min(1, max(0, volume))
            let size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &val) == noErr {
                success = true
            }
        }
        return success
    }

    private static func isAnyCameraRunningSomewhere() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        var usedSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return false }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, dataSize, &usedSize, &devices) == noErr else {
            return false
        }
        var runAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for dev in devices {
            guard CMIOObjectHasProperty(dev, &runAddr) else { continue }
            var running: UInt32 = 0
            var rUsed: UInt32 = 0
            if CMIOObjectGetPropertyData(dev, &runAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &rUsed, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }
}

// MARK: - Screen-Share Safe Mode Controller (0% Idle CPU, Clean Restore)

final class ScreenShareSafeModeController {
    static let shared = ScreenShareSafeModeController()
    static let didChangeNotification = Notification.Name("BrimScreenShareSafeModeDidChange")

    private static let activeKey = "nz.caylum.brim.safeMode.active"
    private static let hidDesktopKey = "nz.caylum.brim.safeMode.hidDesktop"
    private static let priorDndKey = "nz.caylum.brim.safeMode.priorDnd"
    private let workQueue = DispatchQueue(label: "nz.caylum.brim.safeMode", qos: .userInitiated)

    private(set) var isActive: Bool = false

    private init() {
        isActive = UserDefaults.standard.bool(forKey: Self.activeKey)
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.restoreSynchronouslyIfNeeded()
        }
    }

    func toggle(completion: ((Bool) -> Void)? = nil) {
        if isActive {
            deactivate(completion: completion)
        } else {
            activate(completion: completion)
        }
    }

    func activate(completion: ((Bool) -> Void)? = nil) {
        guard !isActive else { completion?(true); return }
        let priorDnd = DoNotDisturb.isEnabled
        UserDefaults.standard.set(priorDnd, forKey: Self.priorDndKey)
        DoNotDisturb.isEnabled = true

        isActive = true
        UserDefaults.standard.set(true, forKey: Self.activeKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)

        workQueue.async {
            let currentlyShowingDesktop = Self.isFinderDesktopVisible()
            if currentlyShowingDesktop {
                UserDefaults.standard.set(true, forKey: Self.hidDesktopKey)
                Self.setFinderCreateDesktop(false)
            } else {
                UserDefaults.standard.set(false, forKey: Self.hidDesktopKey)
            }
            DispatchQueue.main.async {
                completion?(true)
            }
        }
    }

    func deactivate(completion: ((Bool) -> Void)? = nil) {
        guard isActive else { completion?(false); return }
        let priorDnd = UserDefaults.standard.bool(forKey: Self.priorDndKey)
        let hidDesktop = UserDefaults.standard.bool(forKey: Self.hidDesktopKey)

        DoNotDisturb.isEnabled = priorDnd
        isActive = false
        UserDefaults.standard.set(false, forKey: Self.activeKey)
        UserDefaults.standard.set(false, forKey: Self.hidDesktopKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)

        workQueue.async {
            if hidDesktop {
                Self.setFinderCreateDesktop(true)
            }
            DispatchQueue.main.async {
                completion?(false)
            }
        }
    }

    private func restoreSynchronouslyIfNeeded() {
        guard isActive else { return }
        let priorDnd = UserDefaults.standard.bool(forKey: Self.priorDndKey)
        let hidDesktop = UserDefaults.standard.bool(forKey: Self.hidDesktopKey)
        DoNotDisturb.isEnabled = priorDnd
        isActive = false
        UserDefaults.standard.set(false, forKey: Self.activeKey)
        UserDefaults.standard.set(false, forKey: Self.hidDesktopKey)
        if hidDesktop {
            Self.setFinderCreateDesktop(true)
        }
    }

    private static func isFinderDesktopVisible() -> Bool {
        var exists = DarwinBoolean(false)
        let val = CFPreferencesGetAppBooleanValue("CreateDesktop" as CFString, "com.apple.finder" as CFString, &exists)
        return exists.boolValue ? val : true
    }

    private static func setFinderCreateDesktop(_ visible: Bool) {
        let writeProc = Process()
        writeProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        writeProc.arguments = ["write", "com.apple.finder", "CreateDesktop", "-bool", visible ? "true" : "false"]
        writeProc.standardOutput = FileHandle.nullDevice
        writeProc.standardError = FileHandle.nullDevice
        try? writeProc.run()
        writeProc.waitUntilExit()

        let killProc = Process()
        killProc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        killProc.arguments = ["Finder"]
        killProc.standardOutput = FileHandle.nullDevice
        killProc.standardError = FileHandle.nullDevice
        try? killProc.run()
        killProc.waitUntilExit()
    }
}

// MARK: - Upcoming Meeting Snapshot

struct UpcomingMeeting {
    let title: String
    let startDate: Date
    let endDate: Date
    let link: ExtractedMeetingLink?
    let calendarColor: NSColor?

    var isInProgress: Bool {
        let now = Date()
        return now >= startDate && now < endDate
    }

    var minutesUntilStart: Int {
        Int(ceil(startDate.timeIntervalSinceNow / 60.0))
    }

    var isImminent: Bool {
        isInProgress || (minutesUntilStart >= 0 && minutesUntilStart <= 15)
    }
}

// MARK: - NotchMeetingModeBarItem

final class NotchMeetingModeBarItem: CustomButtonTouchBarItem, NSPopoverDelegate {
    private let eventStore = EKEventStore()
    private let calendarQueue = DispatchQueue(label: "nz.caylum.brim.meetingCalendar", qos: .utility)
    private let hardwareMonitor = MeetingHardwareMonitor()

    private var eventStoreObserver: NSObjectProtocol?
    private var openObserver: NSObjectProtocol?
    private var safeModeObserver: NSObjectProtocol?
    private var scheduledTransition: DispatchWorkItem?
    private var popover: NSPopover?
    private weak var popoverVC: MeetingModePopoverViewController?

    private var hardwareState = CallHardwareState(isMicRunning: false, isMicMuted: false, isCameraRunning: false)
    private var upcomingMeetings: [UpcomingMeeting] = []

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = meetingAttributedTitle("Meet")
        image = meetingSymbol("video.fill", description: "Meeting & Screen-Share Mode", size: 14)
        view.setAccessibilityLabel("Meeting and Screen-Share Mode")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.handleTap()
        })

        hardwareMonitor.onChange = { [weak self] state in
            guard let self else { return }
            self.hardwareState = state
            self.updateButtonSummary()
            self.popoverVC?.update(
                hardware: state,
                safeMode: ScreenShareSafeModeController.shared.isActive,
                calendarAuthorized: Self.isCalendarAuthorized(),
                meetings: self.upcomingMeetings
            )
        }
        hardwareMonitor.readStateAsync { [weak self] state in
            guard let self else { return }
            self.hardwareState = state
            self.updateButtonSummary()
        }

        eventStoreObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            self?.refreshCalendarIfAuthorized()
        }

        openObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAll()
        }

        safeModeObserver = NotificationCenter.default.addObserver(
            forName: ScreenShareSafeModeController.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.updateButtonSummary()
            self.popoverVC?.update(
                hardware: self.hardwareState,
                safeMode: ScreenShareSafeModeController.shared.isActive,
                calendarAuthorized: Self.isCalendarAuthorized(),
                meetings: self.upcomingMeetings
            )
        }

        refreshCalendarIfAuthorized()
        updateButtonSummary()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        scheduledTransition?.cancel()
        scheduledTransition = nil
        popover?.delegate = nil
        popover?.close()
        if let eventStoreObserver { NotificationCenter.default.removeObserver(eventStoreObserver) }
        if let openObserver { NotificationCenter.default.removeObserver(openObserver) }
        if let safeModeObserver { NotificationCenter.default.removeObserver(safeModeObserver) }
    }

    static func isCalendarAuthorized() -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            return status == .fullAccess || status == .authorized
        }
        return status == .authorized
    }

    func refreshAll() {
        hardwareMonitor.readStateAsync { [weak self] state in
            guard let self else { return }
            self.hardwareState = state
            self.updateButtonSummary()
            self.popoverVC?.update(
                hardware: state,
                safeMode: ScreenShareSafeModeController.shared.isActive,
                calendarAuthorized: Self.isCalendarAuthorized(),
                meetings: self.upcomingMeetings
            )
        }
        refreshCalendarIfAuthorized()
    }

    func refreshCalendarIfAuthorized() {
        guard Self.isCalendarAuthorized() else {
            upcomingMeetings = []
            scheduledTransition?.cancel()
            scheduledTransition = nil
            updateButtonSummary()
            return
        }
        calendarQueue.async { [weak self] in
            guard let self else { return }
            let now = Date()
            let endOfWindow = Calendar.current.date(byAdding: .hour, value: 18, to: now) ?? now.addingTimeInterval(64_800)
            let predicate = self.eventStore.predicateForEvents(withStart: now.addingTimeInterval(-3600), end: endOfWindow, calendars: nil)
            let events = self.eventStore.events(matching: predicate)
                .filter { !$0.isAllDay && $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }

            let mapped: [UpcomingMeeting] = events.prefix(4).map { ev in
                UpcomingMeeting(
                    title: (ev.title ?? "Untitled").trimmingCharacters(in: .whitespacesAndNewlines),
                    startDate: ev.startDate,
                    endDate: ev.endDate,
                    link: MeetingLinkExtractor.extract(url: ev.url, location: ev.location, notes: ev.notes),
                    calendarColor: ev.calendar?.color
                )
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.upcomingMeetings = mapped
                self.scheduleNextTransition(for: mapped)
                self.updateButtonSummary()
                self.popoverVC?.update(
                    hardware: self.hardwareState,
                    safeMode: ScreenShareSafeModeController.shared.isActive,
                    calendarAuthorized: true,
                    meetings: mapped
                )
            }
        }
    }

    /// Schedules a single one-shot DispatchWorkItem at the next meaningful boundary (15m before start, start, or end). Zero polling.
    private func scheduleNextTransition(for meetings: [UpcomingMeeting]) {
        scheduledTransition?.cancel()
        scheduledTransition = nil
        guard let next = meetings.first else { return }
        let now = Date()
        let boundaries = [
            next.startDate.addingTimeInterval(-15 * 60),
            next.startDate.addingTimeInterval(-5 * 60),
            next.startDate,
            next.endDate,
        ].filter { $0 > now.addingTimeInterval(1) }

        guard let target = boundaries.min() else { return }
        let delay = min(target.timeIntervalSinceNow + 1.0, 12 * 3600)
        let work = DispatchWorkItem { [weak self] in
            self?.refreshCalendarIfAuthorized()
        }
        scheduledTransition = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func requestCalendarAccess() {
        let handleGrant: (Bool) -> Void = { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                if granted {
                    self.refreshCalendarIfAuthorized()
                } else {
                    self.popoverVC?.showCalendarDeniedHint()
                }
            }
        }

        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToEvents { granted, _ in handleGrant(granted) }
        } else {
            eventStore.requestAccess(to: .event) { granted, _ in handleGrant(granted) }
        }
    }

    private func updateButtonSummary() {
        let safeMode = ScreenShareSafeModeController.shared.isActive
        let imminent = upcomingMeetings.first(where: { $0.isImminent })

        if safeMode {
            attributedTitle = meetingAttributedTitle("Safe", color: meetingAccent)
            image = meetingSymbol("shield.lefthalf.filled", description: "Screen-Share Safe Mode Active", size: 14, color: meetingAccent)
            backgroundColor = meetingAccent.withAlphaComponent(0.22)
            view.toolTip = "Screen-Share Safe Mode ON (Desktop hidden, DND active) — click to manage"
            return
        }

        if hardwareState.isOnCall {
            if hardwareState.isMicMuted {
                attributedTitle = meetingAttributedTitle("Muted", color: NSColor.systemRed)
                image = meetingSymbol("mic.slash.fill", description: "Call Muted", size: 14, color: NSColor.systemRed)
                backgroundColor = NSColor.systemRed.withAlphaComponent(0.22)
                view.toolTip = "On call — microphone muted. Click for call controls & Screen-Share Safe Mode."
            } else {
                attributedTitle = meetingAttributedTitle("On Call", color: NSColor.systemGreen)
                image = meetingSymbol("mic.fill", description: "On Call", size: 14, color: NSColor.systemGreen)
                backgroundColor = NSColor.systemGreen.withAlphaComponent(0.18)
                view.toolTip = "Active call detected — click to mute mic or enable Screen-Share Safe Mode."
            }
            return
        }

        if let next = imminent {
            let label: String
            if next.isInProgress {
                label = next.link != nil ? "Join Now" : "In Call"
            } else {
                label = next.link != nil ? "Join · \(max(1, next.minutesUntilStart))m" : "In \(max(1, next.minutesUntilStart))m"
            }
            attributedTitle = meetingAttributedTitle(label, color: meetingAccent)
            image = meetingSymbol("video.fill", description: "Upcoming Meeting", size: 14, color: meetingAccent)
            backgroundColor = meetingAccent.withAlphaComponent(0.18)
            view.toolTip = "\(next.title) — click to open Meeting panel (Option-click to join directly)"
            return
        }

        if let next = upcomingMeetings.first {
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm"
            attributedTitle = meetingAttributedTitle(fmt.string(from: next.startDate))
            image = meetingSymbol("calendar.badge.clock", description: "Next Meeting", size: 14)
            backgroundColor = nil
            view.toolTip = "Next: \(next.title) at \(fmt.string(from: next.startDate))"
            return
        }

        attributedTitle = meetingAttributedTitle("Meet")
        image = meetingSymbol("video", description: "Meeting and Screen-Share Mode", size: 14)
        backgroundColor = nil
        view.toolTip = "Meeting & Screen-Share Mode — upcoming calls, live mic controls & Safe Mode"
    }

    private func handleTap() {
        // Option-click directly joins an imminent meeting link if present
        if NSEvent.modifierFlags.contains(.option),
           let link = upcomingMeetings.first(where: { $0.isImminent })?.link {
            NSWorkspace.shared.open(link.url)
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else {
            ScreenShareSafeModeController.shared.toggle()
            return
        }

        refreshAll()
        let vc = MeetingModePopoverViewController(
            hardware: hardwareState,
            safeMode: ScreenShareSafeModeController.shared.isActive,
            calendarAuthorized: Self.isCalendarAuthorized(),
            meetings: upcomingMeetings,
            onToggleMicMute: { [weak self] in
                self?.hardwareMonitor.toggleMicMute { state in
                    self?.hardwareState = state
                    self?.updateButtonSummary()
                    self?.popoverVC?.update(
                        hardware: state,
                        safeMode: ScreenShareSafeModeController.shared.isActive,
                        calendarAuthorized: Self.isCalendarAuthorized(),
                        meetings: self?.upcomingMeetings ?? []
                    )
                }
            },
            onToggleSafeMode: { [weak self] in
                ScreenShareSafeModeController.shared.toggle { _ in
                    guard let self else { return }
                    self.updateButtonSummary()
                    self.popoverVC?.update(
                        hardware: self.hardwareState,
                        safeMode: ScreenShareSafeModeController.shared.isActive,
                        calendarAuthorized: Self.isCalendarAuthorized(),
                        meetings: self.upcomingMeetings
                    )
                }
            },
            onRequestCalendar: { [weak self] in
                self?.requestCalendarAccess()
            },
            onJoinMeeting: { [weak self] url in
                NSWorkspace.shared.open(url)
                self?.popover?.performClose(nil)
            }
        )

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        popover = pop
        popoverVC = vc
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        popoverVC = nil
        popover = nil
    }
}

// MARK: - Meeting Mode Popover UI

private final class MeetingModePopoverViewController: NSViewController {
    private var hardware: CallHardwareState
    private var safeMode: Bool
    private var calendarAuthorized: Bool
    private var meetings: [UpcomingMeeting]

    private let onToggleMicMute: () -> Void
    private let onToggleSafeMode: () -> Void
    private let onRequestCalendar: () -> Void
    private let onJoinMeeting: (URL) -> Void

    private let hardwareStatusLabel = NSTextField(labelWithString: "")
    private let micMuteButton = FirstMouseButton(title: "Mute Mic", target: nil, action: nil)
    private let safeModeButton = FirstMouseButton(title: "Enable Safe Mode", target: nil, action: nil)
    private let safeModeDetailLabel = NSTextField(labelWithString: "")
    private let meetingsStack = NSStackView()
    private let calendarHintLabel = NSTextField(labelWithString: "")

    init(
        hardware: CallHardwareState,
        safeMode: Bool,
        calendarAuthorized: Bool,
        meetings: [UpcomingMeeting],
        onToggleMicMute: @escaping () -> Void,
        onToggleSafeMode: @escaping () -> Void,
        onRequestCalendar: @escaping () -> Void,
        onJoinMeeting: @escaping (URL) -> Void
    ) {
        self.hardware = hardware
        self.safeMode = safeMode
        self.calendarAuthorized = calendarAuthorized
        self.meetings = meetings
        self.onToggleMicMute = onToggleMicMute
        self.onToggleSafeMode = onToggleSafeMode
        self.onRequestCalendar = onRequestCalendar
        self.onJoinMeeting = onJoinMeeting
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 336, height: 288))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.09, alpha: 1.0).cgColor

        let title = NSTextField(labelWithString: "Meeting & Screen-Share")
        title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        title.textColor = NSColor(white: 1.0, alpha: 0.94)
        title.translatesAutoresizingMaskIntoConstraints = false

        let badge = NSTextField(labelWithString: "Local · 0% idle")
        badge.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        badge.textColor = NSColor(white: 1.0, alpha: 0.45)
        badge.translatesAutoresizingMaskIntoConstraints = false

        // 1. Live Call Hardware Card
        let callCard = makeCard()
        hardwareStatusLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        hardwareStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        micMuteButton.target = self
        micMuteButton.action = #selector(toggleMic)
        micMuteButton.bezelStyle = .rounded
        micMuteButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        micMuteButton.translatesAutoresizingMaskIntoConstraints = false

        callCard.addSubview(hardwareStatusLabel)
        callCard.addSubview(micMuteButton)
        NSLayoutConstraint.activate([
            callCard.heightAnchor.constraint(equalToConstant: 40),
            hardwareStatusLabel.leadingAnchor.constraint(equalTo: callCard.leadingAnchor, constant: 10),
            hardwareStatusLabel.centerYAnchor.constraint(equalTo: callCard.centerYAnchor),
            micMuteButton.trailingAnchor.constraint(equalTo: callCard.trailingAnchor, constant: -8),
            micMuteButton.centerYAnchor.constraint(equalTo: callCard.centerYAnchor),
        ])

        // 2. Screen-Share Safe Mode Card
        let safeCard = makeCard()
        let safeTitle = NSTextField(labelWithString: "Screen-Share Safe Mode")
        safeTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        safeTitle.textColor = NSColor(white: 1.0, alpha: 0.92)
        safeTitle.translatesAutoresizingMaskIntoConstraints = false

        safeModeDetailLabel.font = NSFont.systemFont(ofSize: 10)
        safeModeDetailLabel.textColor = NSColor(white: 1.0, alpha: 0.55)
        safeModeDetailLabel.translatesAutoresizingMaskIntoConstraints = false

        safeModeButton.target = self
        safeModeButton.action = #selector(toggleSafe)
        safeModeButton.bezelStyle = .rounded
        safeModeButton.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        safeModeButton.translatesAutoresizingMaskIntoConstraints = false

        safeCard.addSubview(safeTitle)
        safeCard.addSubview(safeModeDetailLabel)
        safeCard.addSubview(safeModeButton)
        NSLayoutConstraint.activate([
            safeCard.heightAnchor.constraint(equalToConstant: 50),
            safeTitle.topAnchor.constraint(equalTo: safeCard.topAnchor, constant: 8),
            safeTitle.leadingAnchor.constraint(equalTo: safeCard.leadingAnchor, constant: 10),
            safeModeDetailLabel.topAnchor.constraint(equalTo: safeTitle.bottomAnchor, constant: 2),
            safeModeDetailLabel.leadingAnchor.constraint(equalTo: safeTitle.leadingAnchor),
            safeModeButton.trailingAnchor.constraint(equalTo: safeCard.trailingAnchor, constant: -8),
            safeModeButton.centerYAnchor.constraint(equalTo: safeCard.centerYAnchor),
        ])

        // 3. Up Next Meetings Section
        let upNextHeader = NSTextField(labelWithString: "UP NEXT (MACOS CALENDAR)")
        upNextHeader.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        upNextHeader.textColor = NSColor(white: 1.0, alpha: 0.45)
        upNextHeader.translatesAutoresizingMaskIntoConstraints = false

        meetingsStack.orientation = .vertical
        meetingsStack.alignment = .leading
        meetingsStack.spacing = 6
        meetingsStack.translatesAutoresizingMaskIntoConstraints = false

        calendarHintLabel.font = NSFont.systemFont(ofSize: 10)
        calendarHintLabel.textColor = NSColor.systemOrange
        calendarHintLabel.isHidden = true
        calendarHintLabel.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(title)
        root.addSubview(badge)
        root.addSubview(callCard)
        root.addSubview(safeCard)
        root.addSubview(upNextHeader)
        root.addSubview(meetingsStack)
        root.addSubview(calendarHintLabel)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            badge.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            badge.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),

            callCard.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),
            callCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            callCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            safeCard.topAnchor.constraint(equalTo: callCard.bottomAnchor, constant: 8),
            safeCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            safeCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            upNextHeader.topAnchor.constraint(equalTo: safeCard.bottomAnchor, constant: 12),
            upNextHeader.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),

            meetingsStack.topAnchor.constraint(equalTo: upNextHeader.bottomAnchor, constant: 6),
            meetingsStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            meetingsStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            calendarHintLabel.topAnchor.constraint(equalTo: meetingsStack.bottomAnchor, constant: 6),
            calendarHintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            calendarHintLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            calendarHintLabel.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -10),
        ])

        view = root
        refreshUI()
    }

    func update(hardware: CallHardwareState, safeMode: Bool, calendarAuthorized: Bool, meetings: [UpcomingMeeting]) {
        self.hardware = hardware
        self.safeMode = safeMode
        self.calendarAuthorized = calendarAuthorized
        self.meetings = meetings
        guard isViewLoaded else { return }
        refreshUI()
    }

    func showCalendarDeniedHint() {
        calendarHintLabel.stringValue = "Calendar access denied — enable in System Settings → Privacy → Calendars."
        calendarHintLabel.isHidden = false
    }

    private func refreshUI() {
        // Call hardware state
        var activeParts: [String] = []
        if hardware.isMicRunning { activeParts.append("Mic live") }
        if hardware.isCameraRunning { activeParts.append("Cam live") }
        if hardware.isMicMuted {
            hardwareStatusLabel.stringValue = activeParts.isEmpty ? "Mic muted" : "\(activeParts.joined(separator: " · ")) (Muted)"
            hardwareStatusLabel.textColor = NSColor.systemRed
            micMuteButton.title = "Unmute Mic"
            micMuteButton.contentTintColor = NSColor.systemRed
        } else if !activeParts.isEmpty {
            hardwareStatusLabel.stringValue = "● \(activeParts.joined(separator: " · "))"
            hardwareStatusLabel.textColor = NSColor.systemGreen
            micMuteButton.title = "Mute Mic"
            micMuteButton.contentTintColor = nil
        } else {
            hardwareStatusLabel.stringValue = "No active call · Mic idle"
            hardwareStatusLabel.textColor = NSColor(white: 1.0, alpha: 0.72)
            micMuteButton.title = "Mute Mic"
            micMuteButton.contentTintColor = nil
        }

        // Safe Mode state
        if safeMode {
            safeModeDetailLabel.stringValue = "Active — Desktop hidden · DND enabled"
            safeModeDetailLabel.textColor = meetingAccent
            safeModeButton.title = "Turn Off"
            safeModeButton.contentTintColor = NSColor.systemOrange
        } else {
            safeModeDetailLabel.stringValue = "Hides Desktop icons + enables DND"
            safeModeDetailLabel.textColor = NSColor(white: 1.0, alpha: 0.55)
            safeModeButton.title = "Turn On"
            safeModeButton.contentTintColor = meetingAccent
        }

        // Calendar list
        meetingsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if !calendarAuthorized {
            let row = makeCard()
            let note = NSTextField(labelWithString: "Reads local Calendar only · no login")
            note.font = NSFont.systemFont(ofSize: 10.5)
            note.textColor = NSColor(white: 1.0, alpha: 0.65)
            note.translatesAutoresizingMaskIntoConstraints = false

            let connectBtn = FirstMouseButton(title: "Connect", target: self, action: #selector(requestCal))
            connectBtn.bezelStyle = .rounded
            connectBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            connectBtn.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(note)
            row.addSubview(connectBtn)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 38),
                note.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
                note.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                connectBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
                connectBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])
            meetingsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: meetingsStack.widthAnchor).isActive = true
            return
        }

        if meetings.isEmpty {
            let empty = NSTextField(labelWithString: "No more meetings on your calendar today.")
            empty.font = NSFont.systemFont(ofSize: 11)
            empty.textColor = NSColor(white: 1.0, alpha: 0.50)
            meetingsStack.addArrangedSubview(empty)
            return
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        for (idx, meeting) in meetings.prefix(3).enumerated() {
            let row = makeCard()
            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3
            dot.layer?.backgroundColor = (meeting.calendarColor ?? meetingAccent).cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false

            let nameLabel = NSTextField(labelWithString: meeting.title.isEmpty ? "Untitled Event" : meeting.title)
            nameLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
            nameLabel.textColor = NSColor(white: 1.0, alpha: 0.94)
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.translatesAutoresizingMaskIntoConstraints = false

            let timeText: String
            if meeting.isInProgress {
                timeText = "Now · ends \(fmt.string(from: meeting.endDate))"
            } else if meeting.minutesUntilStart <= 60 {
                timeText = "In \(max(1, meeting.minutesUntilStart))m · \(fmt.string(from: meeting.startDate))"
            } else {
                timeText = "\(fmt.string(from: meeting.startDate)) – \(fmt.string(from: meeting.endDate))"
            }
            let subLabel = NSTextField(labelWithString: timeText)
            subLabel.font = NSFont.systemFont(ofSize: 10)
            subLabel.textColor = meeting.isImminent ? meetingAccent : NSColor(white: 1.0, alpha: 0.55)
            subLabel.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(dot)
            row.addSubview(nameLabel)
            row.addSubview(subLabel)

            var trailingAnchor = row.trailingAnchor
            var trailingConst: CGFloat = -10
            if let link = meeting.link {
                let joinBtn = FirstMouseButton(title: "Join \(link.provider)", target: self, action: #selector(joinTapped(_:)))
                joinBtn.tag = idx
                joinBtn.bezelStyle = .rounded
                joinBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
                joinBtn.contentTintColor = meetingAccent
                joinBtn.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(joinBtn)
                NSLayoutConstraint.activate([
                    joinBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
                    joinBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                ])
                trailingAnchor = joinBtn.leadingAnchor
                trailingConst = -8
            }

            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 42),
                dot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
                dot.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),

                nameLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
                nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
                nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: trailingConst),

                subLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
                subLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
                subLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: trailingConst),
            ])

            meetingsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: meetingsStack.widthAnchor).isActive = true
        }
    }

    private func makeCard() -> NSView {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.cornerRadius = 8
        card.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.055).cgColor
        return card
    }

    @objc private func toggleMic() { onToggleMicMute() }
    @objc private func toggleSafe() { onToggleSafeMode() }
    @objc private func requestCal() { onRequestCalendar() }

    @objc private func joinTapped(_ sender: NSButton) {
        guard meetings.indices.contains(sender.tag),
              let url = meetings[sender.tag].link?.url else { return }
        onJoinMeeting(url)
    }
}
