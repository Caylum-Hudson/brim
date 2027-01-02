//
//  MusicBarItem.swift
//  MTMR
//
//  Created by Daniel Apatin on 05.05.2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import QuartzCore
import ScriptingBridge

/// Pure GPU-composited 120fps smooth sub-pixel marquee overlay (icon + scrolling text)
/// using `CATextLayer` so AppKit never resets the Core Animation transform.
private final class SmoothMarqueeView: NSView {
    private let iconView = NSImageView(frame: .zero)
    private let textContainer = CALayer()
    private let fadeMaskLayer = CAGradientLayer()
    private let primaryLayer = CATextLayer()
    private let secondaryLayer = CATextLayer()

    private var currentText: String = ""
    private var disableMarquee: Bool = false
    private var lastRenderedSize: CGSize = .zero
    private var lastRenderedText: String?
    private var lastRenderedDisableMarquee: Bool?
    private var animationsPaused = false
    private let separator = "   •   "
    private let scrollSpeedPointsPerSecond: CGFloat = 28.0
    private let textFont = NSFont.systemFont(ofSize: 13.0, weight: .medium)

    override var intrinsicContentSize: NSSize {
        NSSize(width: currentText.isEmpty ? 44 : 152, height: 30)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        textContainer.masksToBounds = true
        layer?.addSublayer(textContainer)

        fadeMaskLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        fadeMaskLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        fadeMaskLayer.colors = [
            NSColor.clear.cgColor,
            NSColor.white.cgColor,
            NSColor.white.cgColor,
            NSColor.clear.cgColor,
        ]

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        for tl in [primaryLayer, secondaryLayer] {
            tl.contentsScale = scale
            tl.font = textFont
            tl.fontSize = textFont.pointSize
            tl.foregroundColor = NSColor.white.cgColor
            tl.alignmentMode = .left
            tl.truncationMode = .end
            tl.isWrapped = false
            textContainer.addSublayer(tl)
        }
        secondaryLayer.isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        primaryLayer.contentsScale = scale
        secondaryLayer.contentsScale = scale
    }

    func update(text: String, icon: NSImage?, disableMarquee: Bool) {
        let emptinessChanged = self.currentText.isEmpty != text.isEmpty
        self.currentText = text
        self.disableMarquee = disableMarquee
        self.iconView.image = icon
        if emptinessChanged {
            invalidateIntrinsicContentSize()
        }
        updateLayoutAndAnimation(force: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopAnimation()
            lastRenderedText = nil
        } else {
            updateLayoutAndAnimation(force: true)
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        animationsPaused = true
        stopAnimation()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        animationsPaused = false
        updateLayoutAndAnimation(force: true)
    }

    override func layout() {
        super.layout()
        updateLayoutAndAnimation(force: false)
    }

    private func stopAnimation() {
        primaryLayer.removeAnimation(forKey: "smoothMarquee")
        secondaryLayer.removeAnimation(forKey: "smoothMarquee")
        textContainer.mask = nil
    }

    private func measureWidth(_ string: String) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: textFont]
        return ceil((string as NSString).size(withAttributes: attrs).width)
    }

    private func updateLayoutAndAnimation(force: Bool) {
        let w = bounds.width
        let h = bounds.height
        guard w > 4, h > 4 else { return }
        if !force,
           abs(lastRenderedSize.width - w) < 0.5,
           abs(lastRenderedSize.height - h) < 0.5,
           lastRenderedText == currentText,
           lastRenderedDisableMarquee == disableMarquee {
            return
        }
        lastRenderedSize = CGSize(width: w, height: h)
        lastRenderedText = currentText
        lastRenderedDisableMarquee = disableMarquee

        stopAnimation()

        let iconDim: CGFloat = 19
        if currentText.isEmpty {
            iconView.frame = NSRect(x: floor((w - iconDim) / 2), y: floor((h - iconDim) / 2), width: iconDim, height: iconDim)
            primaryLayer.string = ""
            secondaryLayer.string = ""
            primaryLayer.isHidden = true
            secondaryLayer.isHidden = true
            return
        }

        iconView.frame = NSRect(x: 8, y: floor((h - iconDim) / 2), width: iconDim, height: iconDim)
        let textX: CGFloat = 33
        let availableWidth = max(0, w - textX - 8)
        guard availableWidth > 6 else {
            primaryLayer.isHidden = true
            secondaryLayer.isHidden = true
            return
        }

        let lineHeight: CGFloat = ceil(textFont.ascender - textFont.descender + 2)
        let textY = floor((h - lineHeight) / 2)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        textContainer.frame = CGRect(x: textX, y: 0, width: availableWidth, height: h)
        primaryLayer.isHidden = false

        let textWidth = measureWidth(currentText)
        if disableMarquee || textWidth <= availableWidth || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            secondaryLayer.isHidden = true
            primaryLayer.truncationMode = .end
            primaryLayer.string = currentText
            primaryLayer.frame = CGRect(x: 0, y: textY, width: availableWidth, height: lineHeight)
            CATransaction.commit()
            return
        }

        let cycleText = currentText + separator
        let cycleWidth = measureWidth(cycleText)

        primaryLayer.truncationMode = .none
        secondaryLayer.truncationMode = .none
        primaryLayer.string = cycleText
        secondaryLayer.string = cycleText
        secondaryLayer.isHidden = false

        primaryLayer.frame = CGRect(x: 0, y: textY, width: cycleWidth + 4, height: lineHeight)
        secondaryLayer.frame = CGRect(x: cycleWidth, y: textY, width: cycleWidth + 4, height: lineHeight)

        fadeMaskLayer.frame = textContainer.bounds
        let fadeFraction = min(0.14, max(0.05, 10.0 / max(1, availableWidth)))
        fadeMaskLayer.locations = [
            NSNumber(value: 0.0),
            NSNumber(value: Double(fadeFraction)),
            NSNumber(value: Double(1.0 - fadeFraction)),
            NSNumber(value: 1.0),
        ]
        textContainer.mask = fadeMaskLayer
        CATransaction.commit()

        guard !animationsPaused, !isHiddenOrHasHiddenAncestor, window != nil else { return }

        let duration = max(3.5, TimeInterval(cycleWidth / scrollSpeedPointsPerSecond))
        let anim = CABasicAnimation(keyPath: "transform.translation.x")
        anim.fromValue = 0.0
        anim.toValue = -cycleWidth
        anim.duration = duration
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        anim.timingFunction = CAMediaTimingFunction(name: .linear)

        primaryLayer.add(anim, forKey: "smoothMarquee")
        secondaryLayer.add(anim, forKey: "smoothMarquee")
    }
}

/// How Brim reaches a music player. There is one scripting object for each player's process,
/// because making one is slow and costs more memory every time.
enum PlayerLink {
    /// Everything said to a player goes through here, one thing at a time.
    static let queue = DispatchQueue(label: "nz.caylum.brim.players", qos: .utility)
#if STUDIO_SELF_TEST
    // The checks stand in their own players, so they never reach a real one.
    static var processID: (String) -> pid_t? = { _ in nil }
#else
    static var processID: (String) -> pid_t? = { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.processIdentifier }
#endif
    /// By process, because asking by bundle identifier opens a player that has just been quit.
    static var connect: (String, pid_t) -> NSObject? = { SBApplication(processIdentifier: $1) }
    private static var kept: [String: (pid: pid_t, object: NSObject)] = [:]
    private static let lock = NSLock()

    static func isRunning(_ bundleIdentifier: String) -> Bool { processID(bundleIdentifier) != nil }

    static let clickedKey = "nz.caylum.touchbarstudio.musicClicked"
    /// Someone new has Music before they chose it, and macOS asks before Brim may talk to a player.
    /// So only players already allowed are asked until they click it.
    static var waitsForClick: Bool { StartingLayout.isNewUser && !UserDefaults.standard.bool(forKey: clickedKey) }
    /// Whether macOS already lets Brim talk to this player. Looking never asks.
#if STUDIO_SELF_TEST
    static var isAllowed: (String) -> Bool = { _ in false }
#else
    static var isAllowed: (String) -> Bool = { bundleIdentifier in
        guard let target = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier).aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, false) == noErr
    }
#endif

    /// Nil when the player isn't running, so that asking never starts it.
    static func object(for bundleIdentifier: String) -> NSObject? {
        let pid = processID(bundleIdentifier)
        lock.lock()
        defer { lock.unlock() }
        guard let pid else {
            kept[bundleIdentifier] = nil
            return nil
        }
        if kept[bundleIdentifier]?.pid != pid { kept[bundleIdentifier] = connect(bundleIdentifier, pid).map { (pid, $0) } }
        let object = kept[bundleIdentifier]?.object
        if let app = object as? SBApplication, !app.isRunning { return nil }
        return object
    }

    static func forget(_ bundleIdentifier: String) {
        lock.lock()
        defer { lock.unlock() }
        kept[bundleIdentifier] = nil
    }
}

class MusicBarItem: CustomButtonTouchBarItem, NSPopoverDelegate, NotchTransport {
    func perform(_ control: NotchGlassModule.Control) {
        switch control {
        case .previous: previousTrack()
        case .playPause: playPause()
        case .next: nextTrack()
        }
    }

    private var track: NotchTrack?
    private var artwork: NSImage?
    private var artworkKey = ""

    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        readout.name = "Music"
        // A browser tab only gives a title, so show it as the song.
        let title = track?.title ?? songTitle ?? ""
        readout.kind = .media(title: title, artist: track?.artist ?? "", artwork: artwork,
                              progress: track?.progress, isPlaying: track?.isPlaying ?? false)
        readout.detail = title.isEmpty ? "Nothing playing" : [title, track?.artist ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return readout
    }

    /// The tile draws the song itself, so the scrolling title steps aside.
    func tileModeDidChange() {
        marqueeView.isHidden = (view.window as? StudioSimulator)?.showsTiles == true
    }

    private func show(_ next: NotchTrack?) {
        guard next != track else { return }
        track = next
        if let next, next.key != artworkKey {
            artworkKey = next.key
            artwork = nil
            NotchNowPlayingPopoverViewController.loadArtwork(for: next) { [weak self] image in
                guard let self, self.artworkKey == next.key else { return }
                self.artwork = image
                self.noteReadoutChanged()
            }
        } else if next == nil {
            artworkKey = ""
            artwork = nil
        }
        noteReadoutChanged()
    }

    private enum Player: String {
        case Music = "com.apple.Music"
        case iTunes = "com.apple.iTunes"
        case Spotify = "com.spotify.client"
        case VOX = "com.coppertino.Vox"
        case Chrome = "com.google.Chrome"
        case Safari = "com.apple.Safari"
    }
    
    private let playerBundleIdentifiers = [
        Player.Music,
        Player.iTunes,
        Player.Spotify,
        Player.VOX,
        Player.Chrome,
        Player.Safari,
    ]
    
    private let interval: TimeInterval
    private let disableMarquee: Bool
    private var songTitle: String?
    private var currentIcon: NSImage?
    private let marqueeView = SmoothMarqueeView(frame: .zero)
    private var pollTimer: Timer?
    private let stateLock = NSLock()
    private var _isInvalidated = false
    private var _isUpdating = false
    private var queryQueue: DispatchQueue { PlayerLink.queue }
    /// Set by a check: the song shown, or one that could be, comes from something that says nothing.
    private var mustAsk = false
    private var lastCheck = Date.distantPast
    /// Often enough to notice a seek made in the player's own window, which isn't announced.
    static let driftCheckInterval: TimeInterval = 15
    private let iconSize = NSSize(width: 21, height: 21)
    private var popover: NSPopover?
    private var notificationObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lowPowerSkipTick = false

    override var studioNaturalContentWidth: CGFloat {
        return (songTitle?.isEmpty == false) ? 152 : 44
    }

    private var isInvalidated: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isInvalidated
    }

    init(identifier: NSTouchBarItem.Identifier, interval: TimeInterval, disableMarquee: Bool) {
        self.interval = max(0.5, interval)
        self.disableMarquee = disableMarquee
        self.currentIcon = Self.defaultIcon()

        super.init(identifier: identifier, title: "")
        isBordered = false
        image = nil
        // Every tap on a song is about the music: previous, play, next or its pop-up.
        keepsNotchOpen = true
        installMarqueeView()

        self.finishViewConfiguration = { [weak self] in
            self?.installMarqueeView()
        }

        actions = [
            ItemAction(trigger: .singleTap) { [weak self] in
                guard let self else { return }
                if self.view.window is StudioSimulator {
                    self.toggleNowPlayingPopover()
                } else {
                    self.playPause()
                }
            },
            ItemAction(trigger: .doubleTap) { [weak self] in self?.previousTrack() },
            ItemAction(trigger: .longTap) { [weak self] in self?.nextTrack() }
        ]

        refreshAndSchedule()
    }

    private func installMarqueeView() {
        guard let button = view as? NSButton else { return }
        button.image = nil
        button.title = ""
        if marqueeView.superview !== button {
            marqueeView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(marqueeView)
            NSLayoutConstraint.activate([
                marqueeView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                marqueeView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                marqueeView.topAnchor.constraint(equalTo: button.topAnchor),
                marqueeView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            ])
        }
        marqueeView.update(text: songTitle ?? "", icon: currentIcon ?? Self.defaultIcon(), disableMarquee: disableMarquee)
    }

    private static func defaultIcon() -> NSImage? {
        if let icon = StudioControlStyle.image("music") {
            return icon
        }
        guard let fallback = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Music") else {
            return nil
        }
        fallback.size = NSSize(width: 20, height: 20)
        fallback.isTemplate = true
        return fallback
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let vc = popover?.contentViewController as? NotchNowPlayingPopoverViewController {
            vc.teardownLiveUpdates()
        }
        if let pop = popover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
            popover = nil
        }
        stateLock.lock()
        _isInvalidated = true
        stateLock.unlock()
        for token in notificationObservers { NotificationCenter.default.removeObserver(token) }
        for token in distributedObservers { DistributedNotificationCenter.default().removeObserver(token) }
        for token in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        notificationObservers.removeAll()
        distributedObservers.removeAll()
        workspaceObservers.removeAll()
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Clicking Music is how someone new says Brim may ask to talk to their player.
    private func noteClick() {
        guard PlayerLink.waitsForClick else { return }
        UserDefaults.standard.set(true, forKey: PlayerLink.clickedKey)
        updatePlayer()
    }

    private func toggleNowPlayingPopover() {
        noteClick()
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard view.window != nil else { return }
        let vc = NotchNowPlayingPopoverViewController()
        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentSize = NSSize(width: 304, height: 144)
        pop.contentViewController = vc
        vc.hostPopover = pop
        popover = pop
        pop.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .quickPopover)
    }

    func popoverDidClose(_ notification: Notification) {
        let closed = notification.object as? NSPopover
        if let closed {
            NotchPopoverRegistry.shared.unregister(closed)
            if let vc = closed.contentViewController as? NotchNowPlayingPopoverViewController {
                vc.teardownLiveUpdates()
            }
        }
        if closed == nil || closed === popover {
            if let vc = popover?.contentViewController as? NotchNowPlayingPopoverViewController {
                vc.teardownLiveUpdates()
            }
            popover = nil
        }
    }

    private func isPlayerRunning(_ ident: Player) -> Bool {
        PlayerLink.isRunning(ident.rawValue)
    }

    private func scripting(_ ident: Player) -> NSObject? {
        PlayerLink.object(for: ident.rawValue)
    }

    private static let playing: OSType = 0x6b505350 // 'kPSP'
    /// The player last seen playing, so Play resumes it after a pause.
    /// Shared because widgets are rebuilt with the layout.
    private static var lastPlaying: Player?
    private static let lastPlayingLock = NSLock()

    /// Players in the order to try: what's playing now, then what played last.
    private func playersByRelevance() -> [Player] {
        let active = [Player.Spotify, .Music].first { ident in
            guard let app = scripting(ident) else { return false }
            let state = ident == .Spotify ? (app as? SpotifyApplication)?.playerState : (app as? MusicApplication)?.playerState
            return state == Self.playing
        }
        return relevantPlayers(active: active)
    }

    private func relevantPlayers(active: Player?) -> [Player] {
        Self.lastPlayingLock.lock()
        defer { Self.lastPlayingLock.unlock() }
        if let active { Self.lastPlaying = active }
        return Self.order(playerBundleIdentifiers, first: Self.lastPlaying)
    }

    private static func order(_ players: [Player], first: Player?) -> [Player] {
        guard let first, players.contains(first) else { return players }
        return [first] + players.filter { $0 != first }
    }

    @objc func playPause() {
        noteClick()
        queryQueue.async { [weak self] in
            guard let self else { return }
            for ident in self.playersByRelevance() {
                guard let musicPlayer = self.scripting(ident) as? SBApplication else { continue }
                if ident == .Spotify {
                    (musicPlayer as SpotifyApplication).playpause?()
                    return
                } else if ident == .iTunes {
                    (musicPlayer as iTunesApplication).playpause?()
                    return
                } else if ident == .Music {
                    (musicPlayer as MusicApplication).playpause?()
                    return
                } else if ident == .VOX {
                    (musicPlayer as VoxApplication).playpause?()
                    return
                } else if ident == .Safari {
                    // You must enable the 'Allow JavaScript from Apple Events' option in Safari's Develop menu to use 'do JavaScript'.
                    let safariApplication = musicPlayer as SafariApplication
                    let safariWindows = safariApplication.windows?().compactMap { $0 as? SafariWindow }
                    for window in safariWindows ?? [] {
                        guard let tabs = window.tabs?() else { continue }
                        for tab in tabs {
                            guard let tab = tab as? SafariTab,
                                  let urlString = tab.URL,
                                  let url = URL(string: urlString),
                                  let host = url.host?.lowercased() else { continue }
                            if host == "music.yandex.ru" {
                                _ = safariApplication.doJavaScript?("document.getElementsByClassName('player-controls__btn_play')[0].click()", in: tab)
                                return
                            } else if host == "vk.com", url.path.hasPrefix("/audios") || url.path.hasPrefix("/music") {
                                _ = safariApplication.doJavaScript?("document.getElementsByClassName('audio_page_player_play')[0].click()", in: tab)
                                return
                            } else if host == "www.youtube.com", url.path.hasPrefix("/watch") {
                                _ = safariApplication.doJavaScript?("document.getElementById('movie_player').click()", in: tab)
                                return
                            }
                        }
                    }
                }
            }
        }
    }

    @objc func nextTrack() {
        noteClick()
        queryQueue.async { [weak self] in
            guard let self else { return }
            for ident in self.playersByRelevance() {
                guard let musicPlayer = self.scripting(ident) as? SBApplication else { continue }
                if ident == .Spotify {
                    (musicPlayer as SpotifyApplication).nextTrack?()
                    self.updatePlayer()
                    return
                } else if ident == .iTunes {
                    (musicPlayer as iTunesApplication).nextTrack?()
                    self.updatePlayer()
                    return
                } else if ident == .Music {
                    (musicPlayer as MusicApplication).nextTrack?()
                    self.updatePlayer()
                    return
                } else if ident == .VOX {
                    (musicPlayer as VoxApplication).next?()
                    self.updatePlayer()
                    return
                } else if ident == .Safari {
                    // You must enable the 'Allow JavaScript from Apple Events' option in Safari's Develop menu to use 'do JavaScript'.
                    let safariApplication = musicPlayer as SafariApplication
                    let safariWindows = safariApplication.windows?().compactMap { $0 as? SafariWindow }
                    for window in safariWindows ?? [] {
                        guard let tabs = window.tabs?() else { continue }
                        for tab in tabs {
                            guard let tab = tab as? SafariTab else { continue }
                            if tab.URL?.starts(with: "https://music.yandex.ru") ?? false {
                                _ = safariApplication.doJavaScript?("document.getElementsByClassName('player-controls__btn_next')[0].click()", in: tab)
                                self.updatePlayer()
                                return
                            } else if (tab.URL?.starts(with: "https://vk.com/audios") ?? false) || (tab.URL?.starts(with: "https://vk.com/music") ?? false) {
                                _ = safariApplication.doJavaScript?("document.getElementsByClassName('audio_page_player_next')[0].click()", in: tab)
                                self.updatePlayer()
                                return
                            } else if tab.URL?.starts(with: "https://www.youtube.com/watch") ?? false {
                                _ = safariApplication.doJavaScript?("document.getElementsByClassName('ytp-next-button')[0].click()", in: tab)
                                self.updatePlayer()
                                return
                            }
                        }
                    }
                }
            }
        }
    }

    @objc func previousTrack() {
        noteClick()
        queryQueue.async { [weak self] in
            guard let self else { return }
            for ident in self.playersByRelevance() {
                guard let musicPlayer = self.scripting(ident) as? SBApplication else { continue }
                if ident == .Spotify {
                    (musicPlayer as SpotifyApplication).previousTrack?()
                    self.updatePlayer()
                    return
                } else if ident == .iTunes {
                    (musicPlayer as iTunesApplication).previousTrack?()
                    self.updatePlayer()
                    return
                } else if ident == .Music {
                    (musicPlayer as MusicApplication).previousTrack?()
                    self.updatePlayer()
                    return
                }
            }
        }
    }

    func refreshAndSchedule() {
        if distributedObservers.isEmpty {
            let dnc = DistributedNotificationCenter.default()
            for name in [
                "com.spotify.client.PlaybackStateChanged",
                "com.apple.Music.playerInfo",
                "com.apple.iTunes.playerInfo",
            ] {
                distributedObservers.append(dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                    // A moment for the player to settle: nothing asks again to put a stale answer right.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self?.updatePlayer() }
                })
            }
        }
        if notificationObservers.isEmpty {
            notificationObservers.append(NotificationCenter.default.addObserver(forName: BrimActivityGate.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.updatePlayer()
            })
        }
        if workspaceObservers.isEmpty {
            let wnc = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                workspaceObservers.append(wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    guard let self,
                          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                          let bid = app.bundleIdentifier,
                          self.playerBundleIdentifiers.contains(where: { $0.rawValue == bid }) else { return }
                    if note.name == NSWorkspace.didTerminateApplicationNotification { PlayerLink.forget(bid) }
                    self.updatePlayer()
                })
            }
        }
        pollTimer?.invalidate()
        pollTimer = nil
        updatePlayer()
    }

    /// How often a player is asked on a clock, if at all.
    var pollsEvery: TimeInterval? {
        guard pollTimer != nil else { return nil }
        return mustAsk ? max(interval, 2.0) : Self.driftCheckInterval
    }

    /// Spotify and Music say when something changes, so they aren't asked on a clock, only now and then
    /// while playing to put the progress right. Browser tabs and VOX say nothing. All of it only while
    /// someone can see it: the notch opening checks again.
    private func schedulePolling() {
        var wanted: TimeInterval?
        if !isInvalidated && BrimActivityGate.shared.shouldPoll() {
            if mustAsk {
                wanted = max(interval, 2.0)
            } else if track?.isPlaying == true {
                // A progress bar moves along by itself in between; glass shows none.
                wanted = NotchGlass.isOn ? Self.driftCheckInterval : max(interval, 2.0)
            }
        }
        guard wanted != pollTimer?.timeInterval else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        guard let wanted else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: wanted, repeats: true) { [weak self] _ in self?.tick() }
        pollTimer?.tolerance = 0.5
    }

    func tick() {
        guard BrimActivityGate.shared.shouldPoll() else {
            pollTimer?.invalidate()
            pollTimer = nil
            return
        }
        if BrimActivityGate.shared.isLowPowerMode {
            lowPowerSkipTick.toggle()
            if lowPowerSkipTick { return }
        } else {
            lowPowerSkipTick = false
        }
        if mustAsk || Date().timeIntervalSince(lastCheck) > Self.driftCheckInterval - 1 {
            updatePlayer()
        } else {
            noteReadoutChanged()
        }
    }

    func updatePlayer() {
        guard !isInvalidated else { return }
        queryQueue.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let skip = self._isInvalidated || self._isUpdating
            if !skip { self._isUpdating = true }
            self.stateLock.unlock()
            guard !skip else { return }
            defer {
                self.stateLock.lock()
                self._isUpdating = false
                self.stateLock.unlock()
            }
            // Scripting leaves a lot behind, and this queue is slow to sweep up by itself.
            autoreleasepool { self.check() }
        }
    }

    /// One visit to the players, asking each no more than once.
    private func check() {
        var resolvedTitle = ""
        var resolvedPlayer: Player?
        var asked: [Player: NotchNowPlayingPopoverViewController.PlayerSong?] = [:]
        func song(_ ident: Player) -> NotchNowPlayingPopoverViewController.PlayerSong? {
            if let known = asked[ident] { return known }
            let song = NotchNowPlayingPopoverViewController.song(in: ident.rawValue)
            asked[ident] = .some(song)
            return song
        }
        // Someone new is only asked about players macOS already allows, until they click.
        func mayAsk(_ ident: Player) -> Bool { !PlayerLink.waitsForClick || PlayerLink.isAllowed(ident.rawValue) }
        let active = [Player.Spotify, .Music].first { mayAsk($0) && song($0)?.isPlaying == true }

        for ident in relevantPlayers(active: active) where mayAsk(ident) {
            var tempTitle = ""
            if ident == .Spotify || ident == .Music {
                guard let read = song(ident) else { continue }
                tempTitle = formatTrackTitle(artist: read.artist, name: read.name)
            } else if let musicPlayer = scripting(ident) as? SBApplication {
                if ident == .iTunes {
                    tempTitle = (musicPlayer as iTunesApplication).title
                } else if ident == .VOX {
                    tempTitle = (musicPlayer as VoxApplication).title
                } else if ident == .Safari {
                    let safariApplication = musicPlayer as SafariApplication
                    let safariWindows = safariApplication.windows?().compactMap { $0 as? SafariWindow }
                    for window in safariWindows ?? [] {
                        guard let tabs = window.tabs?() else { continue }
                        for tab in tabs {
                            guard let tab = tab as? SafariTab else { continue }
                            if tab.URL?.starts(with: "https://music.yandex.ru") ?? false {
                                tempTitle = tab.name ?? ""
                                break
                            } else if (tab.URL?.starts(with: "https://vk.com/audios") ?? false) || (tab.URL?.starts(with: "https://vk.com/music") ?? false) {
                                tempTitle = tab.name ?? ""
                                break
                            } else if tab.URL?.starts(with: "https://www.youtube.com/watch") ?? false {
                                tempTitle = tab.name ?? ""
                                break
                            }
                        }
                        if !tempTitle.isEmpty { break }
                    }
                } else if ident == .Chrome {
                    let chromeApplication = musicPlayer as GoogleChromeApplication
                    let chromeWindows = chromeApplication.windows?().compactMap { $0 as? GoogleChromeWindow }
                    for window in chromeWindows ?? [] {
                        guard let tabs = window.tabs?() else { continue }
                        for tab in tabs {
                            guard let tab = tab as? GoogleChromeTab else { continue }
                            if tab.URL?.starts(with: "https://music.yandex.ru") ?? false {
                                if !(tab.title?.hasSuffix("на Яндекс.Музыке") ?? false) {
                                    tempTitle = tab.title ?? ""
                                    break
                                }
                            } else if (tab.URL?.starts(with: "https://vk.com/audios") ?? false) || (tab.URL?.starts(with: "https://vk.com/music") ?? false) {
                                tempTitle = tab.title ?? ""
                                break
                            } else if tab.URL?.starts(with: "https://www.youtube.com/watch") ?? false {
                                tempTitle = tab.title ?? ""
                                break
                            }
                        }
                        if !tempTitle.isEmpty { break }
                    }
                }
            }

            let candidate = tempTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty {
                resolvedTitle = candidate
                resolvedPlayer = ident
                break
            }
        }

        let track = resolvedPlayer.flatMap { asked[$0] ?? nil }?.track
        let silent: [Player] = [.VOX, .Chrome, .Safari]
        let mustAsk = resolvedPlayer.map(silent.contains) ?? silent.contains(where: isPlayerRunning)

        let appIcon: NSImage?
        if !resolvedTitle.isEmpty,
           let resolvedPlayer,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: resolvedPlayer.rawValue) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            icon.size = self.iconSize
            appIcon = icon
        } else {
            appIcon = Self.defaultIcon()
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isInvalidated else { return }
            self.mustAsk = mustAsk
            self.lastCheck = Date()
            self.show(track)
            self.schedulePolling()
            if resolvedTitle == self.songTitle {
                return
            }
            self.songTitle = resolvedTitle
            self.currentIcon = resolvedTitle.isEmpty ? Self.defaultIcon() : appIcon
            self.view.toolTip = resolvedTitle.isEmpty ? "Now Playing" : resolvedTitle
            self.marqueeView.update(
                text: resolvedTitle,
                icon: self.currentIcon,
                disableMarquee: self.disableMarquee
            )
            self.studioContentWidthDidChange?()
            self.noteReadoutChanged()
        }
    }
}

@objc protocol SpotifyApplication {
    @objc optional var currentTrack: SpotifyTrack { get }
    @objc optional var playerState: OSType { get }
    @objc optional var playerPosition: Double { get }
    @objc optional func setPlayerPosition(_ playerPosition: Double)
    @objc optional func nextTrack()
    @objc optional func previousTrack()
    @objc optional func playpause()
}

extension SBApplication: SpotifyApplication {}

@objc protocol SpotifyTrack {
    @objc optional var artist: String { get }
    @objc optional var name: String { get }
    @objc optional var duration: Int { get }
    @objc optional var artworkUrl: String { get }
}

extension SBObject: SpotifyTrack {}

func formatTrackTitle(artist: String?, name: String?) -> String {
    let trimmedArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmedArtist.isEmpty && trimmedName.isEmpty { return "" }
    if trimmedArtist.isEmpty { return trimmedName }
    if trimmedName.isEmpty { return trimmedArtist }
    return "\(trimmedArtist) — \(trimmedName)"
}

extension SpotifyApplication {
    var title: String {
        guard let t = currentTrack else { return "" }
        return formatTrackTitle(artist: t.artist, name: t.name)
    }
}

@objc protocol iTunesApplication {
    @objc optional var currentTrack: iTunesTrack { get }
    @objc optional func playpause()
    @objc optional func nextTrack()
    @objc optional func previousTrack()
}

extension SBApplication: iTunesApplication {}

@objc protocol iTunesTrack {
    @objc optional var artist: String { get }
    @objc optional var name: String { get }
}

extension SBObject: iTunesTrack {}

extension iTunesApplication {
    var title: String {
        guard let t = currentTrack else { return "" }
        return formatTrackTitle(artist: t.artist, name: t.name)
    }
}

@objc protocol MusicApplication {
    @objc optional var currentTrack: MusicTrack { get }
    @objc optional var playerState: OSType { get }
    @objc optional var playerPosition: Double { get }
    @objc optional func setPlayerPosition(_ playerPosition: Double)
    @objc optional func playpause()
    @objc optional func nextTrack()
    @objc optional func previousTrack()
}

extension SBApplication: MusicApplication {}

@objc protocol MusicTrack {
    @objc optional var artist: String { get }
    @objc optional var name: String { get }
    @objc optional var duration: Double { get }
    @objc optional func artworks() -> SBElementArray
}

extension SBObject: MusicTrack {}

@objc protocol MusicArtwork {
    @objc optional var rawData: Any { get }
    @objc optional var data: NSImage { get }
}

extension SBObject: MusicArtwork {}

extension MusicApplication {
    var title: String {
        guard let t = currentTrack else { return "" }
        return formatTrackTitle(artist: t.artist, name: t.name)
    }
}

@objc protocol VoxApplication {
    @objc optional func playpause()
    @objc optional func next()
    @objc optional func previous()
    @objc optional var track: String { get }
    @objc optional var artist: String { get }
}

extension SBApplication: VoxApplication {}

extension VoxApplication {
    var title: String {
        return formatTrackTitle(artist: artist, name: track)
    }
}

@objc public protocol SBObjectProtocol: NSObjectProtocol {
    func get() -> Any!
}

@objc public protocol SBApplicationProtocol: SBObjectProtocol {
    func activate()
    var delegate: SBApplicationDelegate! { get set }
}

@objc public protocol SafariApplication: SBApplicationProtocol {
    @objc optional func windows() -> SBElementArray
    @objc optional func doJavaScript(_ x: String!, in in_: Any!) -> Any // Applies a string of JavaScript code to a document.
}

extension SBApplication: SafariApplication {}

@objc public protocol SafariWindow: SBObjectProtocol {
    @objc optional var name: String { get } // The title of the window.
    @objc optional func tabs() -> SBElementArray
    //    @objc optional var document: SafariDocument { get } // The document whose contents are displayed in the window.
    //    @objc optional func setCurrentTab(_ currentTab: SafariTab!) // The current tab.
}

extension SBObject: SafariWindow {}

// @objc public protocol SafariDocument: SBObjectProtocol {
//    @objc optional var name: String { get } // Its name.
//    @objc optional var URL: String { get } // The current URL of the document.
// }
// extension SBObject: SafariDocument {}

@objc public protocol SafariTab: SBObjectProtocol {
    @objc optional var URL: String { get } // The current URL of the tab.
    @objc optional var name: String { get } // The name of the tab.
}

extension SBObject: SafariTab {}

@objc public protocol GoogleChromeApplication: SBApplicationProtocol {
    @objc optional func windows() -> SBElementArray
    @objc optional func executeJavaScript(javascript: String!) -> Any // Applies a string of JavaScript code to a document. //, id: Any!
}

extension SBApplication: GoogleChromeApplication {}

@objc public protocol GoogleChromeWindow: SBObjectProtocol {
    @objc optional var name: String { get } // The title of the window.
    @objc optional func tabs() -> SBElementArray
}

extension SBObject: GoogleChromeWindow {}

@objc public protocol GoogleChromeTab: SBObjectProtocol {
    @objc optional var URL: String { get } // The current URL of the tab.
    @objc optional var title: String { get } // The name of the tab.
}

extension SBObject: GoogleChromeTab {}
