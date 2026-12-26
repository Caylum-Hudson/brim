//
//  NotchMeetingModeItem.swift
//  MTMR
//
//  Feature #4: Meeting & Screen-Share Mode (0% Idle CPU, Zero Account Linking)
//  - Next Meeting + 1-Click Join from local macOS EventKit (no OAuth, no polling)
//  - Auto Call Detection via event-driven CoreAudio mic & CoreMediaIO camera listeners
//  - 1-Click Screen-Share Safe Mode (hide Desktop icons, auto-restores)
//

import Carbon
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
        if url.scheme?.lowercased() == "zoommtg" {
            return "Zoom"
        }
        guard let host = url.host?.lowercased() else { return nil }
        for entry in providers {
            if host == entry.suffix || host.hasSuffix("." + entry.suffix) {
                return entry.name
            }
        }
        return nil
    }

    private static func validatedMeetingURL(_ url: URL) -> URL? {
        if url.scheme?.lowercased() == "zoommtg" {
            return url
        }
        return StudioStore.allowedURL(url.absoluteString)
    }

    static func extract(url: URL?, location: String?, notes: String?) -> ExtractedMeetingLink? {
        var candidates: [URL] = []
        if let url, let safe = validatedMeetingURL(url) {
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
                  let safe = validatedMeetingURL(url) else { return }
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
    private let listenerLock = NSLock()
    private var isInvalidated = false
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
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .brimMicMuteStateDidChange,
                    object: self,
                    userInfo: ["muted": state.isMicMuted]
                )
                completion(state)
            }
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
            listenerLock.lock()
            let invalidated = isInvalidated
            if !invalidated {
                defaultInputListener = block
            }
            listenerLock.unlock()
            if invalidated {
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.audioQueue, block)
            }
        }
    }

    private func rebindInputDeviceListeners() {
        removeDeviceListeners()
        listenerLock.lock()
        let alreadyInvalidated = isInvalidated
        listenerLock.unlock()
        guard !alreadyInvalidated else { return }

        guard let deviceID = Self.defaultInputDeviceID() else { return }

        var newRunning: AudioObjectPropertyListenerBlock?
        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let runBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.notifyChange()
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &runAddr, Self.audioQueue, runBlock) == noErr {
            newRunning = runBlock
        }

        var newMute: AudioObjectPropertyListenerBlock?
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
                newMute = muteBlock
            }
        }

        var newVolume: AudioObjectPropertyListenerBlock?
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
                newVolume = volBlock
            }
        }

        listenerLock.lock()
        let invalidatedDuringInstall = isInvalidated
        if !invalidatedDuringInstall {
            observedDeviceID = deviceID
            runningListener = newRunning
            muteListener = newMute
            volumeListener = newVolume
        }
        listenerLock.unlock()

        if invalidatedDuringInstall {
            if let block = newRunning {
                AudioObjectRemovePropertyListenerBlock(deviceID, &runAddr, Self.audioQueue, block)
            }
            if let block = newMute {
                AudioObjectRemovePropertyListenerBlock(deviceID, &muteAddr, Self.audioQueue, block)
            }
            if let block = newVolume {
                AudioObjectRemovePropertyListenerBlock(deviceID, &volAddr, Self.audioQueue, block)
            }
        }
    }

    private func removeDeviceListeners() {
        listenerLock.lock()
        let dev = observedDeviceID
        let runBlock = runningListener
        let muteBlock = muteListener
        let volBlock = volumeListener
        observedDeviceID = AudioObjectID(kAudioObjectUnknown)
        runningListener = nil
        muteListener = nil
        volumeListener = nil
        listenerLock.unlock()

        guard dev != AudioObjectID(kAudioObjectUnknown) else { return }
        if let block = runBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.audioQueue, block)
        }
        if let block = muteBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.audioQueue, block)
        }
        if let block = volBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(dev, &addr, Self.audioQueue, block)
        }
    }

    private func removeAllListeners() {
        listenerLock.lock()
        isInvalidated = true
        let defaultBlock = defaultInputListener
        defaultInputListener = nil
        listenerLock.unlock()

        removeDeviceListeners()
        if let block = defaultBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, Self.audioQueue, block)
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

// MARK: - Optional Auto-Pause / Resume Media (Spotify & Apple Music)

final class MeetingMediaPauser {
    static let shared = MeetingMediaPauser()
    static let enabledDefaultsKey = "brim.meetingMode.autoPauseMedia"
    static let didChangeNotification = Notification.Name("BrimMeetingMediaPauserDidChange")
    private static let players = [(id: "com.spotify.client", name: "Spotify"), (id: "com.apple.Music", name: "Music")]

    /// Tests stand in for these, so a check never scripts a real app.
    static var runningBundleIDs: () -> Set<String> =
        isSelfTestBuild ? { [] } : { Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }) }
    static var runScript: (String) -> (result: Bool, error: Int?) =
        isSelfTestBuild ? { _ in (false, nil) } : { runAppleScript($0) }

    private let scriptQueue = DispatchQueue(label: "nz.caylum.brim.meetingMedia", qos: .utility)
    private var pausedBundleIDs: Set<String> = []
    private var blockedBundleIDs: Set<String> = [] {
        didSet {
            if blockedBundleIDs != oldValue { NotificationCenter.default.post(name: Self.didChangeNotification, object: nil) }
        }
    }

    /// The players macOS doesn't let Brim control, for the hint in the pop-up.
    var blockedApps: [String] { Self.players.filter { blockedBundleIDs.contains($0.id) }.map { $0.name } }

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledDefaultsKey)
            if !newValue { blockedBundleIDs = [] }
        }
    }

    private init() {}

    func pausePlayingMediaIfEnabled() {
        guard isEnabled else { return }
        let runningIDs = Self.runningBundleIDs()
        let targets = Self.players.filter { runningIDs.contains($0.id) }
        guard !targets.isEmpty else { return }

        scriptQueue.async { [weak self] in
            for player in targets {
                let script = """
                tell application "\(player.name)"
                    if it is running and player state is playing then
                        pause
                        return true
                    end if
                end tell
                return false
                """
                let outcome = Self.runScript(script)
                DispatchQueue.main.async {
                    if outcome.result { self?.pausedBundleIDs.insert(player.id) }
                    self?.note(player.id, error: outcome.error)
                }
            }
        }
    }

    func resumePausedMediaIfNeeded() {
        let toResume = pausedBundleIDs
        pausedBundleIDs.removeAll()
        guard isEnabled, !toResume.isEmpty else { return }

        let runningIDs = Self.runningBundleIDs()
        let targets = Self.players.filter { toResume.contains($0.id) && runningIDs.contains($0.id) }
        guard !targets.isEmpty else { return }

        scriptQueue.async { [weak self] in
            for player in targets {
                let script = """
                tell application "\(player.name)"
                    if it is running and player state is paused then
                        play
                    end if
                end tell
                """
                let outcome = Self.runScript(script)
                DispatchQueue.main.async { self?.note(player.id, error: outcome.error) }
            }
        }
    }

    /// Only macOS refusing (-1743) is worth a hint, and only working clears it. Other errors stay quiet.
    private func note(_ bundleID: String, error: Int?) {
        if error == nil {
            blockedBundleIDs.remove(bundleID)
        } else if error == -1743, isEnabled {
            blockedBundleIDs.insert(bundleID)
        }
    }

    private static func runAppleScript(_ source: String) -> (result: Bool, error: Int?) {
        guard let appleScript = NSAppleScript(source: source) else { return (false, -1) }
        var errorDict: NSDictionary?
        let descriptor = appleScript.executeAndReturnError(&errorDict)
        if let errorDict {
            return (false, errorDict[NSAppleScript.errorNumber] as? Int ?? -1)
        }
        return (descriptor.booleanValue, nil)
    }
}

// MARK: - Optional Global Mic-Mute Hotkey (⌥⇧M, Opt-In via Carbon)

final class MeetingMicHotKeyManager {
    static let shared = MeetingMicHotKeyManager()
    static let enabledDefaultsKey = "brim.meetingMode.micHotkeyEnabled"
    private static let hotKeySignature: OSType = 0x424D4943 // "BMIC"
    private static let hotKeyID: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey) }
        set {
            if newValue {
                let ok = register()
                UserDefaults.standard.set(ok, forKey: Self.enabledDefaultsKey)
            } else {
                unregister()
                UserDefaults.standard.set(false, forKey: Self.enabledDefaultsKey)
            }
        }
    }

    private init() {
        if isEnabled {
            if !register() {
                UserDefaults.standard.set(false, forKey: Self.enabledDefaultsKey)
            }
        }
    }

    deinit {
        unregister()
    }

    @discardableResult
    func register() -> Bool {
        if hotKeyRef != nil { return true }
        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let callback: EventHandlerUPP = { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var incomingID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &incomingID
                )
                guard status == noErr,
                      incomingID.signature == MeetingMicHotKeyManager.hotKeySignature,
                      incomingID.id == MeetingMicHotKeyManager.hotKeyID else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async {
                    MicMuteBarItem.toggleSystemMicMute()
                }
                return noErr
            }
            let handlerStatus = InstallEventHandler(
                GetApplicationEventTarget(),
                callback,
                1,
                &eventType,
                nil,
                &eventHandlerRef
            )
            guard handlerStatus == noErr else {
                eventHandlerRef = nil
                return false
            }
        }

        let hkID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyID)
        let modifiers = UInt32(optionKey | shiftKey)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_M),
            modifiers,
            hkID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard status == noErr, hotKeyRef != nil else {
            hotKeyRef = nil
            return false
        }
        return true
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}

// MARK: - Screen-Share Safe Mode Controller (0% Idle CPU, Crash-Safe Restore)

final class ScreenShareSafeModeController {
    static let shared = ScreenShareSafeModeController()
    static let didChangeNotification = Notification.Name("BrimScreenShareSafeModeDidChange")

    static let safeModeActiveKey = "brim.meetingMode.safeModeActive"
    static let savedCreateDesktopKey = "brim.meetingMode.savedCreateDesktop"
    static let hideProblem = "Couldn’t hide your Desktop icons. Try again."
    static let restoreProblem = "Couldn’t bring back your Desktop icons. Try again."

    /// Tests stand in for these, so a check never changes Finder's settings or restarts it.
    static var runTool: (String, [String]) -> Bool = isSelfTestBuild ? { _, _ in false } : { run($0, $1) }
    static var isFinderDesktopVisible: () -> Bool = isSelfTestBuild ? { true } : { readFinderDesktopSetting() }

    private static let workQueue = DispatchQueue(label: "nz.caylum.brim.safeMode", qos: .userInitiated)

    private let stateLock = NSLock()
    private var transitionGeneration: UInt64 = 0
    private(set) var isActive: Bool = false
    /// What last went wrong with the Desktop icons, for the pop-up.
    private(set) var problem: String?

    private init() {
        isActive = UserDefaults.standard.bool(forKey: Self.safeModeActiveKey)
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.restoreSynchronouslyIfNeeded()
        }
    }

    private func nextGeneration() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        transitionGeneration &+= 1
        return transitionGeneration
    }

    private func currentGeneration() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        return transitionGeneration
    }

    private func show(active: Bool, problem: String? = nil) {
        isActive = active
        self.problem = problem
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Drops the saved value, once the icons are back. A newer request keeps the flag it has just set.
    private func forgetSavedDesktop(_ generation: UInt64) {
        stateLock.lock()
        defer { stateLock.unlock() }
        UserDefaults.standard.removeObject(forKey: Self.savedCreateDesktopKey)
        if transitionGeneration == generation { UserDefaults.standard.set(false, forKey: Self.safeModeActiveKey) }
    }

    /// Puts the icons back as they were. Until that works, what was saved stays for another try.
    private func restoreDesktop(_ generation: UInt64, ifUnsaved: Bool) -> Bool {
        let wasVisible = UserDefaults.standard.object(forKey: Self.savedCreateDesktopKey) as? Bool ?? ifUnsaved
        guard !wasVisible || Self.setFinderCreateDesktop(true) else { return false }
        forgetSavedDesktop(generation)
        return true
    }

    /// Call from `AppDelegate.applicationDidFinishLaunching` to restore Desktop icons
    /// if Brim crashed or was force-quit while Screen-Share Safe Mode was active.
    static func restoreCrashedSafeModeIfNeeded() {
        guard UserDefaults.standard.bool(forKey: safeModeActiveKey) else { return }

        let generation = shared.nextGeneration()
        shared.show(active: false)

        workQueue.async {
            guard !shared.restoreDesktop(generation, ifUnsaved: true) else { return }
            DispatchQueue.main.async {
                // Still hidden, so Safe Mode is still on and Turn Off tries again.
                if shared.currentGeneration() == generation { shared.show(active: true, problem: restoreProblem) }
            }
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
        let generation = nextGeneration()
        let defaults = UserDefaults.standard

        defaults.set(true, forKey: Self.safeModeActiveKey)
        show(active: true)
        MeetingMediaPauser.shared.pausePlayingMediaIfEnabled()

        Self.workQueue.async { [weak self] in
            guard let self, self.currentGeneration() == generation else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            let currentlyShowingDesktop = Self.isFinderDesktopVisible()

            self.stateLock.lock()
            let stillCurrent = (self.transitionGeneration == generation)
            // A value left by a restore that failed is the one to keep.
            if stillCurrent, defaults.object(forKey: Self.savedCreateDesktopKey) == nil {
                defaults.set(currentlyShowingDesktop, forKey: Self.savedCreateDesktopKey)
            }
            let wasVisible = defaults.bool(forKey: Self.savedCreateDesktopKey)
            self.stateLock.unlock()

            guard stillCurrent else {
                DispatchQueue.main.async { completion?(false) }
                return
            }

            var failure: (stillActive: Bool, problem: String)?
            if wasVisible && self.currentGeneration() == generation && !Self.setFinderCreateDesktop(false) {
                // Put it back. Icons stuck hidden leave Safe Mode on, so Turn Off can try again.
                _ = Self.setFinderCreateDesktop(true)
                let stuck = !Self.isFinderDesktopVisible()
                if !stuck { self.forgetSavedDesktop(generation) }
                failure = stuck ? (true, Self.restoreProblem) : (false, Self.hideProblem)
            }
            DispatchQueue.main.async {
                let current = self.currentGeneration() == generation
                if current, let failure { self.show(active: failure.stillActive, problem: failure.problem) }
                completion?(current && self.isActive)
            }
        }
    }

    func deactivate(completion: ((Bool) -> Void)? = nil) {
        guard isActive else { completion?(false); return }
        let generation = nextGeneration()

        show(active: false)
        MeetingMediaPauser.shared.resumePausedMediaIfNeeded()

        Self.workQueue.async {
            let restored = self.restoreDesktop(generation, ifUnsaved: false)
            DispatchQueue.main.async {
                if !restored && self.currentGeneration() == generation {
                    self.show(active: true, problem: Self.restoreProblem)
                }
                completion?(self.isActive)
            }
        }
    }

    /// On quit. Also covers a restore that is still under way or has failed.
    func restoreSynchronouslyIfNeeded() {
        guard UserDefaults.standard.bool(forKey: Self.safeModeActiveKey) else { return }
        let generation = nextGeneration()
        isActive = false
        Self.workQueue.sync { _ = restoreDesktop(generation, ifUnsaved: false) }
    }

    private static func readFinderDesktopSetting() -> Bool {
        let finder = "com.apple.finder" as CFString
        // `defaults` writes it from outside this process.
        CFPreferencesAppSynchronize(finder)
        var exists = DarwinBoolean(false)
        let val = CFPreferencesGetAppBooleanValue("CreateDesktop" as CFString, finder, &exists)
        return exists.boolValue ? val : true
    }

    /// True only when both commands ran cleanly and the setting reads back as asked.
    private static func setFinderCreateDesktop(_ visible: Bool) -> Bool {
        runTool("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", visible ? "true" : "false"])
            && runTool("/usr/bin/killall", ["Finder"])
            && isFinderDesktopVisible() == visible
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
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
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        readout.detail = view.toolTip
        if ScreenShareSafeModeController.shared.isActive {
            readout.symbol = "shield.lefthalf.filled"
            readout.name = "Safe Mode"
            readout.kind = .toggle(isOn: true)
        } else if hardwareState.isOnCall {
            readout.symbol = hardwareState.isMicMuted ? "mic.slash.fill" : "mic.fill"
            readout.name = "On a call"
            readout.tint = hardwareState.isMicMuted ? .red : .accent
            readout.kind = .value(hardwareState.isMicMuted ? "Muted" : "Mic on")
        } else if let next = upcomingMeetings.first {
            readout.symbol = "calendar"
            readout.name = next.title
            readout.kind = .value(text)
        }
        return readout
    }

    /// Lazy-allocated EventKit store — only instantiated once authorized or requested by the user.
    private var _eventStore: EKEventStore?
    private let calendarQueue = DispatchQueue(label: "nz.caylum.brim.meetingCalendar", qos: .utility)
    private let hardwareMonitor = MeetingHardwareMonitor()

    private var eventStoreObserver: NSObjectProtocol?
    private var openObserver: NSObjectProtocol?
    private var safeModeObserver: NSObjectProtocol?
    private var micMuteObserver: NSObjectProtocol?
    private var mediaObserver: NSObjectProtocol?
    private var scheduledTransition: DispatchWorkItem?
    private var popover: NSPopover?
    private weak var popoverVC: MeetingModePopoverViewController?

    private var hardwareState = CallHardwareState(isMicRunning: false, isMicMuted: false, isCameraRunning: false)
    private var upcomingMeetings: [UpcomingMeeting] = []

    /// Restores Desktop icons if Brim previously crashed or was force-quit in Safe Mode.
    static func restoreCrashedSafeModeIfNeeded() {
        ScreenShareSafeModeController.restoreCrashedSafeModeIfNeeded()
    }

    init(identifier: NSTouchBarItem.Identifier) {
        super.init(identifier: identifier, title: "")
        attributedTitle = meetingAttributedTitle("Meet")
        image = meetingSymbol("video.fill", description: "Meeting & Screen-Share Mode", size: 14)
        view.setAccessibilityLabel("Meeting Mode")

        actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.handleTap()
        })

        hardwareMonitor.onChange = { [weak self] state in
            guard let self else { return }
            self.hardwareState = state
            self.updateButtonSummary()
            self.pushPopoverState()
        }
        hardwareMonitor.readStateAsync { [weak self] state in
            guard let self else { return }
            self.hardwareState = state
            self.updateButtonSummary()
        }

        micMuteObserver = NotificationCenter.default.addObserver(
            forName: .brimMicMuteStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let muted = note.userInfo?["muted"] as? Bool,
                  self.hardwareState.isMicMuted != muted else { return }
            self.hardwareState = CallHardwareState(
                isMicRunning: self.hardwareState.isMicRunning,
                isMicMuted: muted,
                isCameraRunning: self.hardwareState.isCameraRunning
            )
            self.updateButtonSummary()
            self.pushPopoverState()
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
            self.pushPopoverState()
        }

        mediaObserver = NotificationCenter.default.addObserver(
            forName: MeetingMediaPauser.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pushPopoverState()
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
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        if let eventStoreObserver { NotificationCenter.default.removeObserver(eventStoreObserver) }
        if let openObserver { NotificationCenter.default.removeObserver(openObserver) }
        if let safeModeObserver { NotificationCenter.default.removeObserver(safeModeObserver) }
        if let micMuteObserver { NotificationCenter.default.removeObserver(micMuteObserver) }
        if let mediaObserver { NotificationCenter.default.removeObserver(mediaObserver) }
    }

    private func ensureEventStore() -> EKEventStore {
        if let existing = _eventStore {
            return existing
        }
        let store = EKEventStore()
        _eventStore = store
        if eventStoreObserver == nil {
            eventStoreObserver = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged,
                object: store,
                queue: .main
            ) { [weak self] _ in
                self?.refreshCalendarIfAuthorized()
            }
        }
        return store
    }

    private func pushPopoverState() {
        popoverVC?.update(
            hardware: hardwareState,
            safeMode: ScreenShareSafeModeController.shared.isActive,
            calendarAuthorized: Self.isCalendarAuthorized(),
            meetings: upcomingMeetings,
            autoPauseMedia: MeetingMediaPauser.shared.isEnabled,
            micHotkeyEnabled: MeetingMicHotKeyManager.shared.isEnabled,
            safeModeProblem: ScreenShareSafeModeController.shared.problem,
            blockedApps: MeetingMediaPauser.shared.blockedApps
        )
    }

    private func toggleMicMuteFromAnywhere() {
        hardwareMonitor.toggleMicMute { [weak self] state in
            guard let self else { return }
            self.hardwareState = state
            self.updateButtonSummary()
            self.pushPopoverState()
        }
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
            self.pushPopoverState()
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
        let store = ensureEventStore()
        calendarQueue.async { [weak self] in
            guard let self else { return }
            let now = Date()
            let endOfWindow = Calendar.current.date(byAdding: .hour, value: 18, to: now) ?? now.addingTimeInterval(64_800)
            let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600), end: endOfWindow, calendars: nil)
            let events = store.events(matching: predicate)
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
                self.pushPopoverState()
            }
        }
    }

    /// Schedules a single one-shot DispatchWorkItem at the next meaningful boundary. Zero polling.
    private func scheduleNextTransition(for meetings: [UpcomingMeeting]) {
        scheduledTransition?.cancel()
        scheduledTransition = nil
        guard let next = meetings.first else { return }
        let now = Date()
        let boundaryOffsets: [TimeInterval] = [-15 * 60, -10 * 60, -5 * 60, -3 * 60, -2 * 60, -1 * 60, 0]
        var boundaries = boundaryOffsets.map { next.startDate.addingTimeInterval($0) }
        boundaries.append(next.endDate)
        let future = boundaries.filter { $0 > now.addingTimeInterval(1) }

        guard let target = future.min() else { return }
        let delay = min(target.timeIntervalSinceNow + 0.5, 12 * 3600)
        let work = DispatchWorkItem { [weak self] in
            self?.refreshCalendarIfAuthorized()
        }
        scheduledTransition = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func requestCalendarAccess() {
        // macOS won't ask again, so go straight to where it can be turned on.
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .denied || status == .restricted {
            popoverVC?.showCalendarDeniedHint()
            return
        }
        let store = ensureEventStore()
        let pop = popover
        NotchApprovalHold.begin()
        NotchApprovalHold.protectPopover(pop, during: true)
        let handleGrant: (Bool) -> Void = { [weak self, weak pop] granted in
            DispatchQueue.main.async {
                NotchApprovalHold.protectPopover(self?.popover ?? pop, during: false)
                NotchApprovalHold.end()
                guard let self else { return }
                if granted {
                    self.refreshCalendarIfAuthorized()
                } else {
                    self.popoverVC?.showCalendarDeniedHint()
                }
            }
        }

        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in handleGrant(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in handleGrant(granted) }
        }
    }

    private func updateButtonSummary() {
        let safeMode = ScreenShareSafeModeController.shared.isActive
        let imminent = upcomingMeetings.first(where: { $0.isImminent })

        if safeMode {
            attributedTitle = meetingAttributedTitle("Safe", color: meetingAccent)
            image = meetingSymbol("shield.lefthalf.filled", description: "Screen-Share Safe Mode Active", size: 14, color: meetingAccent)
            backgroundColor = meetingAccent.withAlphaComponent(0.22)
            view.toolTip = "Safe Mode is on. Your Desktop is hidden."
            return
        }

        if hardwareState.isOnCall {
            if hardwareState.isMicMuted {
                attributedTitle = meetingAttributedTitle("Muted", color: NSColor.systemRed)
                image = meetingSymbol("mic.slash.fill", description: "Call Muted", size: 14, color: NSColor.systemRed)
                backgroundColor = NSColor.systemRed.withAlphaComponent(0.22)
                view.toolTip = "On a call with your microphone muted. Click for call controls."
            } else {
                attributedTitle = meetingAttributedTitle("On Call", color: NSColor.systemGreen)
                image = meetingSymbol("mic.fill", description: "On Call", size: 14, color: NSColor.systemGreen)
                backgroundColor = NSColor.systemGreen.withAlphaComponent(0.18)
                view.toolTip = "On a call. Click to mute your microphone or hide your Desktop."
            }
            return
        }

        if let next = imminent {
            let label: String
            if next.isInProgress {
                label = "Live"
            } else {
                label = "in \(max(1, next.minutesUntilStart))m"
            }
            attributedTitle = meetingAttributedTitle(label, color: meetingAccent)
            image = meetingSymbol("video.fill", description: "Upcoming Meeting", size: 14, color: meetingAccent)
            backgroundColor = meetingAccent.withAlphaComponent(0.18)
            view.toolTip = "\(next.title). Click for details, or Option-click to join."
            return
        }

        if let next = upcomingMeetings.first {
            let fmt = DateFormatter()
            fmt.timeStyle = .short
            attributedTitle = meetingAttributedTitle(fmt.string(from: next.startDate))
            image = meetingSymbol("calendar.badge.clock", description: "Next Meeting", size: 14)
            backgroundColor = nil
            view.toolTip = "Next: \(next.title) at \(fmt.string(from: next.startDate))"
            return
        }

        attributedTitle = meetingAttributedTitle("Meet")
        image = meetingSymbol("video", description: "Meeting Mode", size: 14)
        backgroundColor = nil
        view.toolTip = "Meeting Mode. Your next call, microphone and Safe Mode."
    }

    private func handleTap() {
        // Option-click directly joins an imminent meeting link if present
        if NSEvent.modifierFlags.contains(.option),
           let link = upcomingMeetings.first(where: { $0.isImminent })?.link {
            MeetingMediaPauser.shared.pausePlayingMediaIfEnabled()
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
            autoPauseMedia: MeetingMediaPauser.shared.isEnabled,
            micHotkeyEnabled: MeetingMicHotKeyManager.shared.isEnabled,
            safeModeProblem: ScreenShareSafeModeController.shared.problem,
            blockedApps: MeetingMediaPauser.shared.blockedApps,
            onToggleMicMute: { [weak self] in
                self?.toggleMicMuteFromAnywhere()
            },
            onToggleSafeMode: { [weak self] in
                ScreenShareSafeModeController.shared.toggle { _ in
                    guard let self else { return }
                    self.updateButtonSummary()
                    self.pushPopoverState()
                }
            },
            onToggleAutoPauseMedia: { [weak self] enabled in
                MeetingMediaPauser.shared.isEnabled = enabled
                self?.pushPopoverState()
            },
            onToggleMicHotkey: { [weak self] enabled in
                MeetingMicHotKeyManager.shared.isEnabled = enabled
                self?.pushPopoverState()
            },
            onRequestCalendar: { [weak self] in
                self?.requestCalendarAccess()
            },
            onJoinMeeting: { [weak self] url in
                MeetingMediaPauser.shared.pausePlayingMediaIfEnabled()
                NSWorkspace.shared.open(url)
                self?.popover?.performClose(nil)
            }
        )

        let pop = NSPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        vc.hostPopover = pop
        popover = pop
        popoverVC = vc
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === popover {
                popoverVC = nil
                popover = nil
            }
        }
    }
}

// MARK: - Meeting Mode Popover UI

final class MeetingModePopoverViewController: NSViewController {
    weak var hostPopover: NSPopover?
    private var hardware: CallHardwareState
    private var safeMode: Bool
    private var calendarAuthorized: Bool
    private var meetings: [UpcomingMeeting]
    private var autoPauseMedia: Bool
    private var micHotkeyEnabled: Bool
    private var safeModeProblem: String?
    private var blockedApps: [String]

    private let onToggleMicMute: () -> Void
    private let onToggleSafeMode: () -> Void
    private let onToggleAutoPauseMedia: (Bool) -> Void
    private let onToggleMicHotkey: (Bool) -> Void
    private let onRequestCalendar: () -> Void
    private let onJoinMeeting: (URL) -> Void

    private let joinBannerCard = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.containerRadius)
    private let joinBannerTitle = NSTextField(labelWithString: "")
    private let joinBannerSubtitle = NSTextField(labelWithString: "")
    private let joinBannerButton = NotchPopoverStyle.makeActionButton(title: "Join", style: .primary)
    private var joinBannerURL: URL?
    private var callCardTopToHeaderConstraint: NSLayoutConstraint!
    private var callCardTopToBannerConstraint: NSLayoutConstraint!

    private let hardwareDot = NSView()
    private let hardwareStatusLabel = NSTextField(labelWithString: "")
    private let micMuteButton = NotchPopoverStyle.makeActionButton(title: "Mute", style: .compact)
    private let safeModeButton = NotchPopoverStyle.makeActionButton(title: "On", style: .compact)
    private let safeModeDetailLabel = NSTextField(wrappingLabelWithString: "")
    private var safeCardHeightConstraint: NSLayoutConstraint!
    private let autoPauseCheckbox = NotchPopoverStyle.checkbox("Auto-pause Music/Spotify on calls")
    private let micHotkeyCheckbox = NotchPopoverStyle.checkbox("Mic-mute hotkey (⌥⇧M)")
    private static var bannerHeight: CGFloat { NotchPopoverStyle.tallLine(46) }
    private static var callHeight: CGFloat { NotchPopoverStyle.line(40) }
    private static var safeHeight: CGFloat { NotchPopoverStyle.tallLine(48) }
    private var showMore: NotchShowMore!
    private let meetingsStack = NSStackView()
    private let calendarHintLabel = NSTextField(wrappingLabelWithString: "")
    private var calendarHintHeightConstraint: NSLayoutConstraint!
    private var calendarHintTopConstraint: NSLayoutConstraint!
    /// The Show More button's kind, for its keyboard focus.
    private let calendarSettingsButton = NotchShowMoreButton(title: "Open Settings", target: nil, action: nil)
    private var calendarSettingsTopConstraint: NSLayoutConstraint!
    private var calendarSettingsHeightConstraint: NSLayoutConstraint!
    private let mediaHint = NSStackView()
    private let mediaHintLabel = NSTextField(wrappingLabelWithString: "")
    private let mediaSettingsButton = NotchShowMoreButton(title: "Open Settings", target: nil, action: nil)
    private var mediaHintTopConstraint: NSLayoutConstraint!
    private var mediaHintHiddenConstraint: NSLayoutConstraint!

    init(
        hardware: CallHardwareState,
        safeMode: Bool,
        calendarAuthorized: Bool,
        meetings: [UpcomingMeeting],
        autoPauseMedia: Bool,
        micHotkeyEnabled: Bool,
        safeModeProblem: String? = nil,
        blockedApps: [String] = [],
        onToggleMicMute: @escaping () -> Void,
        onToggleSafeMode: @escaping () -> Void,
        onToggleAutoPauseMedia: @escaping (Bool) -> Void,
        onToggleMicHotkey: @escaping (Bool) -> Void,
        onRequestCalendar: @escaping () -> Void,
        onJoinMeeting: @escaping (URL) -> Void
    ) {
        self.hardware = hardware
        self.safeMode = safeMode
        self.calendarAuthorized = calendarAuthorized
        self.meetings = meetings
        self.autoPauseMedia = autoPauseMedia
        self.micHotkeyEnabled = micHotkeyEnabled
        self.safeModeProblem = safeModeProblem
        self.blockedApps = blockedApps
        self.onToggleMicMute = onToggleMicMute
        self.onToggleSafeMode = onToggleSafeMode
        self.onToggleAutoPauseMedia = onToggleAutoPauseMedia
        self.onToggleMicHotkey = onToggleMicHotkey
        self.onRequestCalendar = onRequestCalendar
        self.onJoinMeeting = onJoinMeeting
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let width: CGFloat = NotchPopoverStyle.standardWidth
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 320))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        let header = NotchPopoverStyle.makeHeader(
            title: "Meeting Mode",
            showsDivider: true
        )

        // 0. Direct Join Banner (concentric 14pt card + 6pt button at 8pt inset)
        joinBannerCard.layer?.backgroundColor = meetingAccent.withAlphaComponent(NotchGlass.isOn ? 0.07 : 0.16).cgColor
        joinBannerCard.layer?.borderWidth = 1.0
        joinBannerCard.layer?.borderColor = NotchPopoverStyle.outline(meetingAccent.withAlphaComponent(0.55)).cgColor
        joinBannerCard.isHidden = true

        joinBannerTitle.font = NotchPopoverStyle.bodyMediumFont
        joinBannerTitle.textColor = NotchPopoverStyle.primaryText
        joinBannerTitle.lineBreakMode = .byTruncatingTail
        joinBannerTitle.translatesAutoresizingMaskIntoConstraints = false

        joinBannerSubtitle.font = NotchPopoverStyle.secondaryFont
        joinBannerSubtitle.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : meetingAccent
        joinBannerSubtitle.translatesAutoresizingMaskIntoConstraints = false

        joinBannerButton.target = self
        joinBannerButton.action = #selector(joinBannerTapped)
        joinBannerButton.layer?.cornerRadius = NotchPopoverStyle.compactRadius
        joinBannerButton.layer?.cornerCurve = .continuous
        joinBannerButton.layer?.backgroundColor = NotchPopoverStyle.prominent.cgColor
        joinBannerButton.layer?.borderWidth = 0
        joinBannerButton.restingBackgroundColor = NotchPopoverStyle.prominent
        joinBannerButton.hoverBackgroundColor = NotchPopoverStyle.prominent.withAlphaComponent(0.88)
        joinBannerButton.pressedBackgroundColor = NotchPopoverStyle.prominent.withAlphaComponent(0.76)
        joinBannerButton.restingBorderColor = .clear
        joinBannerButton.hoverBorderColor = .clear
        joinBannerButton.attributedTitle = NSAttributedString(
            string: "Join",
            attributes: [
                .foregroundColor: NotchGlass.isOn ? NotchGlass.onAccent : NSColor.black,
                .font: NSFont.systemFont(ofSize: 11.5, weight: NotchPopoverStyle.weight(.semibold, glass: .medium)),
            ]
        )

        joinBannerCard.addSubview(joinBannerTitle)
        joinBannerCard.addSubview(joinBannerSubtitle)
        joinBannerCard.addSubview(joinBannerButton)
        NSLayoutConstraint.activate([
            joinBannerCard.heightAnchor.constraint(equalToConstant: Self.bannerHeight),
            joinBannerTitle.topAnchor.constraint(equalTo: joinBannerCard.topAnchor, constant: NotchGlass.isOn ? 7 : 8),
            joinBannerTitle.leadingAnchor.constraint(equalTo: joinBannerCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            joinBannerTitle.trailingAnchor.constraint(lessThanOrEqualTo: joinBannerButton.leadingAnchor, constant: -8),
            joinBannerSubtitle.topAnchor.constraint(equalTo: joinBannerTitle.bottomAnchor, constant: 1),
            joinBannerSubtitle.leadingAnchor.constraint(equalTo: joinBannerTitle.leadingAnchor),
            joinBannerButton.trailingAnchor.constraint(equalTo: joinBannerCard.trailingAnchor, constant: -8),
            joinBannerButton.centerYAnchor.constraint(equalTo: joinBannerCard.centerYAnchor),
            joinBannerButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 60),
            joinBannerButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.actionButtonHeight),
        ])

        // 1. Live Call Hardware Card (12pt groupRadius)
        let callCard = makeCard()
        hardwareDot.wantsLayer = true
        hardwareDot.layer?.cornerRadius = 3
        hardwareDot.translatesAutoresizingMaskIntoConstraints = false

        hardwareStatusLabel.font = NotchPopoverStyle.bodyMediumFont
        hardwareStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        micMuteButton.target = self
        micMuteButton.action = #selector(toggleMic)

        callCard.addSubview(hardwareDot)
        callCard.addSubview(hardwareStatusLabel)
        callCard.addSubview(micMuteButton)
        NSLayoutConstraint.activate([
            callCard.heightAnchor.constraint(equalToConstant: Self.callHeight),
            hardwareDot.leadingAnchor.constraint(equalTo: callCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            hardwareDot.centerYAnchor.constraint(equalTo: callCard.centerYAnchor),
            hardwareDot.widthAnchor.constraint(equalToConstant: 6),
            hardwareDot.heightAnchor.constraint(equalToConstant: 6),
            hardwareStatusLabel.leadingAnchor.constraint(equalTo: hardwareDot.trailingAnchor, constant: 8),
            hardwareStatusLabel.centerYAnchor.constraint(equalTo: callCard.centerYAnchor),
            hardwareStatusLabel.trailingAnchor.constraint(lessThanOrEqualTo: micMuteButton.leadingAnchor, constant: -8),
            micMuteButton.trailingAnchor.constraint(equalTo: callCard.trailingAnchor, constant: -8),
            micMuteButton.centerYAnchor.constraint(equalTo: callCard.centerYAnchor),
            micMuteButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 58),
            micMuteButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight),
        ])

        // 2. Screen-Share Safe Mode Card (12pt groupRadius)
        let safeCard = makeCard()
        let safeTitle = NSTextField(labelWithString: "Safe Mode")
        safeTitle.font = NotchPopoverStyle.bodyMediumFont
        safeTitle.textColor = NotchPopoverStyle.primaryText
        safeTitle.translatesAutoresizingMaskIntoConstraints = false

        safeModeDetailLabel.font = NotchPopoverStyle.secondaryFont
        safeModeDetailLabel.textColor = NotchPopoverStyle.secondaryText
        safeModeDetailLabel.isSelectable = false
        safeModeDetailLabel.translatesAutoresizingMaskIntoConstraints = false

        safeModeButton.target = self
        safeModeButton.action = #selector(toggleSafe)

        safeCard.addSubview(safeTitle)
        safeCard.addSubview(safeModeDetailLabel)
        safeCard.addSubview(safeModeButton)
        safeCardHeightConstraint = safeCard.heightAnchor.constraint(equalToConstant: Self.safeHeight)
        NSLayoutConstraint.activate([
            safeCardHeightConstraint,
            safeTitle.topAnchor.constraint(equalTo: safeCard.topAnchor, constant: NotchGlass.isOn ? 6 : 8),
            safeTitle.leadingAnchor.constraint(equalTo: safeCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            safeModeDetailLabel.topAnchor.constraint(equalTo: safeTitle.bottomAnchor, constant: 2),
            safeModeDetailLabel.leadingAnchor.constraint(equalTo: safeTitle.leadingAnchor),
            safeModeDetailLabel.trailingAnchor.constraint(lessThanOrEqualTo: safeModeButton.leadingAnchor, constant: -8),
            safeModeButton.trailingAnchor.constraint(equalTo: safeCard.trailingAnchor, constant: -8),
            safeModeButton.centerYAnchor.constraint(equalTo: safeCard.centerYAnchor),
            safeModeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 58),
            safeModeButton.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight),
        ])

        // 2b. Compact Options Card
        let optionsCard = makeCard()
        autoPauseCheckbox.target = self
        autoPauseCheckbox.action = #selector(toggleAutoPause)
        autoPauseCheckbox.font = NotchPopoverStyle.secondaryFont
        if NotchGlass.isOn {
            for box in [autoPauseCheckbox, micHotkeyCheckbox] {
                box.attributedTitle = NotchPopoverStyle.checkboxWords(box.title)
            }
        }
        autoPauseCheckbox.translatesAutoresizingMaskIntoConstraints = false

        micHotkeyCheckbox.target = self
        micHotkeyCheckbox.action = #selector(toggleMicHotkey)
        micHotkeyCheckbox.font = NotchPopoverStyle.secondaryFont
        micHotkeyCheckbox.translatesAutoresizingMaskIntoConstraints = false

        optionsCard.addSubview(autoPauseCheckbox)
        optionsCard.addSubview(micHotkeyCheckbox)
        // On glass each checkbox is a row of the pop-up's rhythm.
        NSLayoutConstraint.activate(NotchGlass.isOn ? [
            autoPauseCheckbox.centerYAnchor.constraint(equalTo: optionsCard.topAnchor, constant: 15),
            micHotkeyCheckbox.centerYAnchor.constraint(equalTo: autoPauseCheckbox.centerYAnchor, constant: 30),
            optionsCard.bottomAnchor.constraint(equalTo: micHotkeyCheckbox.centerYAnchor, constant: 15),
        ] : [
            autoPauseCheckbox.topAnchor.constraint(equalTo: optionsCard.topAnchor, constant: 8),
            micHotkeyCheckbox.topAnchor.constraint(equalTo: autoPauseCheckbox.bottomAnchor, constant: 5),
            micHotkeyCheckbox.bottomAnchor.constraint(equalTo: optionsCard.bottomAnchor, constant: -8),
        ])
        NSLayoutConstraint.activate([
            autoPauseCheckbox.leadingAnchor.constraint(equalTo: optionsCard.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
            // A switch stands at the row's end; a checkbox keeps beside its words.
            NotchGlass.isOn ? autoPauseCheckbox.trailingAnchor.constraint(equalTo: optionsCard.trailingAnchor, constant: -NotchPopoverStyle.rowPad(10))
                : autoPauseCheckbox.trailingAnchor.constraint(lessThanOrEqualTo: optionsCard.trailingAnchor, constant: -10),
            micHotkeyCheckbox.leadingAnchor.constraint(equalTo: autoPauseCheckbox.leadingAnchor),
            NotchGlass.isOn ? micHotkeyCheckbox.trailingAnchor.constraint(equalTo: autoPauseCheckbox.trailingAnchor)
                : micHotkeyCheckbox.trailingAnchor.constraint(lessThanOrEqualTo: optionsCard.trailingAnchor, constant: -10),
        ])

        let sectionDivider = NotchPopoverStyle.makeDivider()

        // 3. Up Next Meetings Section
        let upNextHeader = NSTextField(labelWithString: NotchGlass.isOn ? "Up Next" : "UP NEXT")
        upNextHeader.font = NSFont.systemFont(ofSize: NotchGlass.isOn ? 11 : 10, weight: NotchPopoverStyle.weight(.semibold, glass: .medium))
        upNextHeader.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : NotchPopoverStyle.mutedHintText
        upNextHeader.translatesAutoresizingMaskIntoConstraints = false

        meetingsStack.orientation = .vertical
        meetingsStack.alignment = .leading
        meetingsStack.spacing = NotchPopoverStyle.rowGap(6)
        meetingsStack.translatesAutoresizingMaskIntoConstraints = false

        calendarHintLabel.font = NotchPopoverStyle.secondaryFont
        calendarHintLabel.textColor = NotchPopoverStyle.state(.systemOrange)
        calendarHintLabel.preferredMaxLayoutWidth = width - inset * 2
        calendarHintLabel.isHidden = true
        calendarHintLabel.translatesAutoresizingMaskIntoConstraints = false

        setUpSettingsButton(calendarSettingsButton, #selector(openCalendarSettings), "Open Calendar privacy settings")

        mediaHintLabel.font = NotchPopoverStyle.secondaryFont
        mediaHintLabel.textColor = NotchPopoverStyle.state(.systemOrange)
        mediaHintLabel.preferredMaxLayoutWidth = width - inset * 2
        mediaHintLabel.isHidden = true
        setUpSettingsButton(mediaSettingsButton, #selector(openAutomationSettings), "Open Automation privacy settings")

        mediaHint.orientation = .vertical
        mediaHint.alignment = .leading
        mediaHint.spacing = 6
        mediaHint.translatesAutoresizingMaskIntoConstraints = false
        mediaHint.addArrangedSubview(mediaHintLabel)
        mediaHint.addArrangedSubview(mediaSettingsButton)

        showMore = NotchShowMore(key: "meetingMode", content: optionsCard) { [weak self] in
            guard let self else { return "" }
            return [self.autoPauseMedia ? "Auto-pause on" : nil, self.micHotkeyEnabled ? "Hotkey on" : nil]
                .compactMap { $0 }.joined(separator: " · ")
        }
        showMore.onToggle = { [weak self] in self?.updatePreferredSize() }

        root.addSubview(header)
        root.addSubview(joinBannerCard)
        root.addSubview(callCard)
        root.addSubview(safeCard)
        root.addSubview(sectionDivider)
        root.addSubview(upNextHeader)
        root.addSubview(meetingsStack)
        root.addSubview(calendarHintLabel)
        root.addSubview(calendarSettingsButton)
        root.addSubview(mediaHint)
        root.addSubview(showMore)

        callCardTopToHeaderConstraint = callCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset)
        callCardTopToBannerConstraint = callCard.topAnchor.constraint(equalTo: joinBannerCard.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing)
        calendarHintTopConstraint = calendarHintLabel.topAnchor.constraint(equalTo: meetingsStack.bottomAnchor, constant: 6)
        calendarHintHeightConstraint = calendarHintLabel.heightAnchor.constraint(equalToConstant: 0)
        calendarSettingsTopConstraint = calendarSettingsButton.topAnchor.constraint(equalTo: calendarHintLabel.bottomAnchor)
        calendarSettingsHeightConstraint = calendarSettingsButton.heightAnchor.constraint(equalToConstant: 0)
        mediaHintTopConstraint = mediaHint.topAnchor.constraint(equalTo: calendarSettingsButton.bottomAnchor)
        mediaHintHiddenConstraint = mediaHint.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            joinBannerCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            joinBannerCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            joinBannerCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            callCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            callCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            safeCard.topAnchor.constraint(equalTo: callCard.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing),
            safeCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            safeCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            sectionDivider.topAnchor.constraint(equalTo: safeCard.bottomAnchor, constant: NotchGlass.isOn ? NotchPopoverStyle.sectionSpacing : 10),
            sectionDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sectionDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            upNextHeader.topAnchor.constraint(equalTo: sectionDivider.bottomAnchor, constant: NotchGlass.isOn ? NotchPopoverStyle.sectionSpacing : 9),
            upNextHeader.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),

            meetingsStack.topAnchor.constraint(equalTo: upNextHeader.bottomAnchor, constant: 6),
            meetingsStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            meetingsStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            calendarHintTopConstraint,
            calendarHintHeightConstraint,
            calendarHintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),
            calendarHintLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            calendarSettingsTopConstraint,
            calendarSettingsHeightConstraint,
            calendarSettingsButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),

            mediaHintTopConstraint,
            mediaHintHiddenConstraint,
            mediaHint.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),
            mediaHint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            showMore.topAnchor.constraint(equalTo: mediaHint.bottomAnchor, constant: NotchPopoverStyle.sectionSpacing),
            showMore.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            showMore.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
        ])
        // Gives way for the moment between the content changing and the pop-up resizing.
        let bottom = showMore.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -NotchPopoverStyle.sectionSpacing)
        bottom.priority = .defaultHigh
        bottom.isActive = true

        view = root
        refreshUI()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        updatePreferredSize()
    }

    private func updatePreferredSize() {
        guard isViewLoaded else { return }
        let width = NotchPopoverStyle.standardWidth
        let inset = NotchPopoverStyle.contentInset
        let section = NotchPopoverStyle.sectionSpacing
        // Added up section by section: the root view's fitting size sticks at the last size set.
        let banner: CGFloat = joinBannerCard.isHidden ? inset : inset + Self.bannerHeight + section
        let cards: CGFloat = Self.callHeight + section + safeCardHeightConstraint.constant
        let above: CGFloat = NotchGlass.isOn ? 2 * section + NotchPopoverStyle.separatorHeight : 10 + NotchPopoverStyle.separatorHeight + 9
        let upNext: CGFloat = above + 13 + 6 + meetingsStack.fittingSize.height
        let hint = calendarHintLabel.isHidden ? 0 : calendarHintTopConstraint.constant + ceil(calendarHintLabel.intrinsicContentSize.height)
            + calendarSettingsTopConstraint.constant + calendarSettingsHeightConstraint.constant
        let media = mediaHintLabel.isHidden ? 0 : section + ceil(mediaHintLabel.intrinsicContentSize.height)
            + mediaHint.spacing + NotchPopoverStyle.compactButtonHeight
        let height = NotchPopoverStyle.headerHeight + banner + cards + upNext + hint + media + section + showMore.height + section
        NotchPopoverStyle.updatePopoverSize(
            for: self,
            popover: hostPopover,
            width: width,
            height: ceil(height)
        )
    }

    func update(
        hardware: CallHardwareState,
        safeMode: Bool,
        calendarAuthorized: Bool,
        meetings: [UpcomingMeeting],
        autoPauseMedia: Bool,
        micHotkeyEnabled: Bool,
        safeModeProblem: String? = nil,
        blockedApps: [String] = []
    ) {
        self.hardware = hardware
        self.safeMode = safeMode
        self.calendarAuthorized = calendarAuthorized
        self.meetings = meetings
        self.autoPauseMedia = autoPauseMedia
        self.micHotkeyEnabled = micHotkeyEnabled
        self.safeModeProblem = safeModeProblem
        self.blockedApps = blockedApps
        guard isViewLoaded else { return }
        refreshUI()
    }

    func showCalendarDeniedHint() {
        NotchPopoverStyle.warn(calendarHintLabel, "Calendar access is off. Turn it on in System Settings → Privacy & Security → Calendars.", NotchPopoverStyle.state(.systemOrange, dot: true))
        calendarHintLabel.isHidden = false
        calendarHintHeightConstraint.isActive = false
        calendarHintTopConstraint.constant = 6
        showCalendarSettingsButton(true)
        updatePreferredSize()
        calendarSettingsButton.window?.makeFirstResponder(calendarSettingsButton)
    }

    private func showCalendarSettingsButton(_ shown: Bool) {
        calendarSettingsButton.isHidden = !shown
        calendarSettingsTopConstraint.constant = shown ? 6 : 0
        calendarSettingsHeightConstraint.constant = shown ? NotchPopoverStyle.compactButtonHeight : 0
    }

    private func setUpSettingsButton(_ button: NotchShowMoreButton, _ action: Selector, _ label: String) {
        button.target = self
        button.action = action
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.masksToBounds = true
        button.horizontalPadding = 8
        button.buttonHeight = NotchPopoverStyle.compactButtonHeight
        NotchPopoverStyle.styleActionButton(button, style: .compact)
        button.setAccessibilityLabel(label)
        button.isHidden = true
        button.translatesAutoresizingMaskIntoConstraints = false
    }

    @objc private func openCalendarSettings() { StudioPermissions.openPrivacySettings("Calendars") }
    @objc private func openAutomationSettings() { StudioPermissions.openPrivacySettings("Automation") }

    private func showMediaHint() {
        let shown = autoPauseMedia && !blockedApps.isEmpty
        if shown {
            NotchPopoverStyle.warn(mediaHintLabel, "Brim isn’t allowed to pause \(blockedApps.joined(separator: " or ")). Turn it on in System Settings → Privacy & Security → Automation.",
                                   NotchPopoverStyle.state(.systemOrange, dot: true))
        } else {
            mediaHintLabel.stringValue = ""
        }
        // Hidden views leave the stack, so their sizes don't fight its zero height.
        mediaHintHiddenConstraint.isActive = false
        mediaHintLabel.isHidden = !shown
        mediaSettingsButton.isHidden = !shown
        mediaHintHiddenConstraint.isActive = !shown
        mediaHintTopConstraint.constant = shown ? NotchPopoverStyle.sectionSpacing : 0
    }

    /// The card grows when a problem needs a second line.
    private func fitSafeCard() {
        let buttonWidth = max(58, safeModeButton.intrinsicContentSize.width)
        safeModeDetailLabel.preferredMaxLayoutWidth = NotchPopoverStyle.standardWidth - NotchPopoverStyle.contentInset * 2 - 10 - 8 - buttonWidth - 8
        safeModeDetailLabel.invalidateIntrinsicContentSize()
        safeCardHeightConstraint.constant = max(Self.safeHeight, (NotchGlass.isOn ? 30 : 34) + ceil(safeModeDetailLabel.intrinsicContentSize.height))
    }

    private func refreshUI() {
        // Direct Join banner for imminent meeting with a link
        if let imminent = meetings.first(where: { $0.isImminent && $0.link != nil }),
           let link = imminent.link {
            joinBannerURL = link.url
            joinBannerTitle.stringValue = imminent.title.isEmpty ? "Upcoming Meeting" : imminent.title
            NotchPopoverStyle.truncatesName(joinBannerTitle)
            joinBannerSubtitle.stringValue = imminent.isInProgress
                ? "Live now · \(link.provider)"
                : "Starts in \(max(1, imminent.minutesUntilStart))m · \(link.provider)"
            joinBannerCard.isHidden = false
            callCardTopToHeaderConstraint.isActive = false
            callCardTopToBannerConstraint.isActive = true
        } else {
            joinBannerURL = nil
            joinBannerCard.isHidden = true
            callCardTopToBannerConstraint.isActive = false
            callCardTopToHeaderConstraint.isActive = true
        }

        // Call hardware state
        var activeParts: [String] = []
        if hardware.isMicRunning { activeParts.append("Mic live") }
        if hardware.isCameraRunning { activeParts.append("Cam live") }
        if hardware.isMicMuted {
            hardwareDot.layer?.backgroundColor = NSColor.systemRed.cgColor
            hardwareStatusLabel.stringValue = activeParts.isEmpty ? "Muted" : "\(activeParts.joined(separator: " · ")) · Muted"
            // On glass the red dot beside it says so.
            hardwareStatusLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.primaryText : NotchPopoverStyle.destructiveTint
            if NotchGlass.isOn { micMuteButton.image = NotchPopoverStyle.dot(.systemRed) }
            micMuteButton.title = "Unmute"
            NotchPopoverStyle.styleActionButton(micMuteButton, style: .destructive)
        } else if !activeParts.isEmpty {
            hardwareDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            hardwareStatusLabel.stringValue = activeParts.joined(separator: " · ")
            hardwareStatusLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.primaryText : NSColor.systemGreen
            if NotchGlass.isOn { micMuteButton.image = nil }
            micMuteButton.title = "Mute"
            NotchPopoverStyle.styleActionButton(micMuteButton, style: .compact)
        } else {
            hardwareDot.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.30).cgColor
            hardwareStatusLabel.stringValue = "No active call"
            hardwareStatusLabel.textColor = NotchPopoverStyle.secondaryText
            if NotchGlass.isOn { micMuteButton.image = nil }
            micMuteButton.title = "Mute"
            NotchPopoverStyle.styleActionButton(micMuteButton, style: .compact)
        }

        // Safe Mode state
        if safeMode {
            safeModeDetailLabel.stringValue = "Desktop hidden"
            safeModeDetailLabel.textColor = NotchGlass.isOn ? NotchPopoverStyle.secondaryText : meetingAccent
            safeModeButton.title = "Turn Off"
            NotchPopoverStyle.styleActionButton(safeModeButton, style: .compact, active: true)
        } else {
            safeModeDetailLabel.stringValue = "Hides Desktop icons"
            safeModeDetailLabel.textColor = NotchPopoverStyle.secondaryText
            safeModeButton.title = "Turn On"
            NotchPopoverStyle.styleActionButton(safeModeButton, style: .compact, active: false)
        }
        if let safeModeProblem {
            NotchPopoverStyle.warn(safeModeDetailLabel, safeModeProblem, NotchPopoverStyle.state(.systemOrange, dot: true))
        } else if NotchGlass.isOn {
            safeModeDetailLabel.setAccessibilityValue(safeModeDetailLabel.stringValue)
        }
        fitSafeCard()
        showMediaHint()

        // Options state
        autoPauseCheckbox.state = autoPauseMedia ? .on : .off
        micHotkeyCheckbox.state = micHotkeyEnabled ? .on : .off
        showMore.refresh()

        // Only show Calendar-access guidance when permission is missing/denied
        if calendarAuthorized {
            calendarHintLabel.stringValue = ""
            calendarHintLabel.isHidden = true
            calendarHintHeightConstraint.isActive = true
            calendarHintTopConstraint.constant = 0
            showCalendarSettingsButton(false)
        }

        // Calendar list
        meetingsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if !calendarAuthorized {
            let row = makeCard()
            let note = NSTextField(labelWithString: "Allow Calendar access for meetings")
            note.font = NotchPopoverStyle.secondaryFont
            note.textColor = NotchPopoverStyle.secondaryText
            note.lineBreakMode = .byTruncatingTail
            note.translatesAutoresizingMaskIntoConstraints = false

            let connectBtn = NotchPopoverStyle.makeActionButton(
                title: "Connect",
                style: .compact,
                target: self,
                action: #selector(requestCal)
            )

            row.addSubview(note)
            row.addSubview(connectBtn)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.line(40)),
                note.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
                note.trailingAnchor.constraint(lessThanOrEqualTo: connectBtn.leadingAnchor, constant: -8),
                note.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                connectBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
                connectBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                connectBtn.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight),
            ])
            meetingsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: meetingsStack.widthAnchor).isActive = true
            updatePreferredSize()
            return
        }

        if meetings.isEmpty {
            let empty = NotchPopoverStyle.makeEmptyState(
                symbolName: "calendar",
                title: "No more meetings today"
            )
            meetingsStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: meetingsStack.widthAnchor).isActive = true
            updatePreferredSize()
            return
        }

        let imminentID = meetings.first(where: { $0.isImminent && $0.link != nil })?.title
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        for (idx, meeting) in meetings.prefix(3).enumerated() {
            let row = makeCard()
            // The next meeting keeps one faint fill, unless the banner above already has it.
            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3
            dot.layer?.backgroundColor = (meeting.calendarColor ?? meetingAccent).cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false

            let nameLabel = NSTextField(labelWithString: meeting.title.isEmpty ? "Untitled Event" : meeting.title)
            nameLabel.font = NotchPopoverStyle.bodyMediumFont
            nameLabel.textColor = NotchPopoverStyle.primaryText
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            NotchPopoverStyle.truncatesName(nameLabel)

            let timeText: String
            if meeting.isInProgress {
                timeText = "Live · ends \(fmt.string(from: meeting.endDate))"
            } else if meeting.minutesUntilStart <= 60 {
                timeText = "in \(max(1, meeting.minutesUntilStart))m · \(fmt.string(from: meeting.startDate))"
            } else {
                timeText = "\(fmt.string(from: meeting.startDate)) – \(fmt.string(from: meeting.endDate))"
            }
            let subLabel = NSTextField(labelWithString: timeText)
            subLabel.font = NotchPopoverStyle.secondaryFont
            subLabel.textColor = meeting.isImminent && !NotchGlass.isOn ? meetingAccent : NotchPopoverStyle.secondaryText
            subLabel.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(dot)
            row.addSubview(nameLabel)
            row.addSubview(subLabel)

            var trailingAnchor = row.trailingAnchor
            var trailingConst: CGFloat = -10
            let isBannerMeeting = meeting.isImminent && meeting.link != nil && meeting.title == imminentID && idx == meetings.firstIndex(where: { $0.isImminent && $0.link != nil })
            if let link = meeting.link, !isBannerMeeting {
                let joinBtn = NotchPopoverStyle.makeActionButton(
                    title: "Join",
                    style: .compact,
                    target: self,
                    action: #selector(joinTapped(_:))
                )
                joinBtn.tag = idx
                joinBtn.toolTip = "Join \(link.provider)"
                row.addSubview(joinBtn)
                NSLayoutConstraint.activate([
                    joinBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
                    joinBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                    joinBtn.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.compactButtonHeight),
                ])
                trailingAnchor = joinBtn.leadingAnchor
                trailingConst = -8
            }

            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 44),
                dot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: NotchPopoverStyle.rowPad(10)),
                dot.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),

                nameLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 7),
                nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
                nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: trailingConst),

                subLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
                subLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
                subLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: trailingConst),
            ])

            meetingsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: meetingsStack.widthAnchor).isActive = true
        }
        updatePreferredSize()
    }

    private func makeCard() -> NSView {
        NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.groupRadius)
    }

    @objc private func toggleMic() { onToggleMicMute() }
    @objc private func toggleSafe() { onToggleSafeMode() }
    @objc private func toggleAutoPause() { onToggleAutoPauseMedia(autoPauseCheckbox.state == .on) }
    @objc private func toggleMicHotkey() { onToggleMicHotkey(micHotkeyCheckbox.state == .on) }
    @objc private func requestCal() { onRequestCalendar() }
    @objc private func joinBannerTapped() {
        guard let url = joinBannerURL else { return }
        onJoinMeeting(url)
    }

    @objc private func joinTapped(_ sender: NSButton) {
        guard meetings.indices.contains(sender.tag),
              let url = meetings[sender.tag].link?.url else { return }
        onJoinMeeting(url)
    }
}

#if STUDIO_SELF_TEST
extension NotchMeetingModeBarItem {
    static func auditPopover() -> NSViewController {
        MeetingModePopoverViewController(
            hardware: .init(isMicRunning: true, isMicMuted: false, isCameraRunning: false),
            safeMode: false, calendarAuthorized: false, meetings: [], autoPauseMedia: true, micHotkeyEnabled: false,
            onToggleMicMute: {}, onToggleSafeMode: {}, onToggleAutoPauseMedia: { _ in },
            onToggleMicHotkey: { _ in }, onRequestCalendar: {}, onJoinMeeting: { _ in })
    }
}
#endif
