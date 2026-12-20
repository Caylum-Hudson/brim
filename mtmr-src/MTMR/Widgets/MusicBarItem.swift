//
//  MusicBarItem.swift
//  MTMR
//
//  Created by Daniel Apatin on 05.05.2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Cocoa
import ScriptingBridge

class MusicBarItem: CustomButtonTouchBarItem {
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
    
    private static let maxVisibleTitleCharacters = 18
    private let interval: TimeInterval
    private let disableMarquee: Bool
    private var songTitle: String?
    private var marqueeBuffer: [Character] = []
    private var marqueeOffset: Int = 0
    private var timer: Timer?
    private var pollTimer: Timer?
    private let stateLock = NSLock()
    private var _isInvalidated = false
    private var _isUpdating = false
    private let queryQueue = DispatchQueue(label: "com.toxblh.mtmr.music.query", qos: .utility)
    private let iconSize = NSSize(width: 21, height: 21)

    private var isInvalidated: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isInvalidated
    }

    init(identifier: NSTouchBarItem.Identifier, interval: TimeInterval, disableMarquee: Bool) {
        self.interval = max(0.5, interval)
        self.disableMarquee = disableMarquee

        super.init(identifier: identifier, title: "")
        isBordered = false
        image = Self.defaultIcon()

        actions = [
            ItemAction(trigger: .singleTap) { [weak self] in self?.playPause() },
            ItemAction(trigger: .doubleTap) { [weak self] in self?.previousTrack() },
            ItemAction(trigger: .longTap) { [weak self] in self?.nextTrack() }
        ]

        refreshAndSchedule()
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

    private static func clippedTitle(_ text: String) -> String {
        guard text.count > maxVisibleTitleCharacters else { return text }
        return String(text.prefix(maxVisibleTitleCharacters - 1)) + "…"
    }

    @objc func marquee() {
        guard marqueeBuffer.count > Self.maxVisibleTitleCharacters else { return }
        marqueeOffset = (marqueeOffset + 1) % marqueeBuffer.count
        var slice = ""
        slice.reserveCapacity(Self.maxVisibleTitleCharacters)
        for i in 0..<Self.maxVisibleTitleCharacters {
            slice.append(marqueeBuffer[(marqueeOffset + i) % marqueeBuffer.count])
        }
        title = " " + slice
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stateLock.lock()
        _isInvalidated = true
        stateLock.unlock()
        timer?.invalidate()
        timer = nil
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func isPlayerRunning(_ ident: Player) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: ident.rawValue).isEmpty
    }

    @objc func playPause() {
        queryQueue.async { [weak self] in
            guard let self else { return }
            for ident in self.playerBundleIdentifiers {
                guard self.isPlayerRunning(ident),
                      let musicPlayer = SBApplication(bundleIdentifier: ident.rawValue),
                      musicPlayer.isRunning else { continue }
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
        queryQueue.async { [weak self] in
            guard let self else { return }
            for ident in self.playerBundleIdentifiers {
                guard self.isPlayerRunning(ident),
                      let musicPlayer = SBApplication(bundleIdentifier: ident.rawValue),
                      musicPlayer.isRunning else { continue }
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
        queryQueue.async { [weak self] in
            guard let self else { return }
            for ident in self.playerBundleIdentifiers {
                guard self.isPlayerRunning(ident),
                      let musicPlayer = SBApplication(bundleIdentifier: ident.rawValue),
                      musicPlayer.isRunning else { continue }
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
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.updatePlayer()
        }
        updatePlayer()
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

            var resolvedTitle = ""
            var resolvedPlayer: Player?

            for ident in self.playerBundleIdentifiers {
                guard self.isPlayerRunning(ident),
                      let musicPlayer = SBApplication(bundleIdentifier: ident.rawValue),
                      musicPlayer.isRunning else { continue }

                var tempTitle = ""
                if ident == .Spotify {
                    tempTitle = (musicPlayer as SpotifyApplication).title
                } else if ident == .iTunes {
                    tempTitle = (musicPlayer as iTunesApplication).title
                } else if ident == .Music {
                    tempTitle = (musicPlayer as MusicApplication).title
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

                let candidate = tempTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    resolvedTitle = candidate
                    resolvedPlayer = ident
                    break
                }
            }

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
                if resolvedTitle == self.songTitle {
                    return
                }
                self.songTitle = resolvedTitle
                self.timer?.invalidate()
                self.timer = nil
                self.marqueeBuffer = []
                self.marqueeOffset = 0

                if resolvedTitle.isEmpty {
                    self.title = ""
                    self.image = Self.defaultIcon()
                    self.view.toolTip = "Now Playing"
                } else {
                    self.view.toolTip = resolvedTitle
                    if self.disableMarquee || resolvedTitle.count <= Self.maxVisibleTitleCharacters {
                        self.title = " " + Self.clippedTitle(resolvedTitle)
                    } else {
                        self.marqueeBuffer = Array(resolvedTitle + "   •   ")
                        self.marqueeOffset = 0
                        self.title = " " + String(self.marqueeBuffer.prefix(Self.maxVisibleTitleCharacters))
                        self.timer = Timer.scheduledTimer(withTimeInterval: 0.28, repeats: true) { [weak self] _ in
                            self?.marquee()
                        }
                        self.timer?.tolerance = 0.05
                    }
                    self.image = appIcon
                }
            }
        }
    }
}

@objc protocol SpotifyApplication {
    @objc optional var currentTrack: SpotifyTrack { get }
    @objc optional func nextTrack()
    @objc optional func previousTrack()
    @objc optional func playpause()
}

extension SBApplication: SpotifyApplication {}

@objc protocol SpotifyTrack {
    @objc optional var artist: String { get }
    @objc optional var name: String { get }
}

extension SBObject: SpotifyTrack {}

private func formatTrackTitle(artist: String?, name: String?) -> String {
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
    @objc optional func playpause()
    @objc optional func nextTrack()
    @objc optional func previousTrack()
}

extension SBApplication: MusicApplication {}

@objc protocol MusicTrack {
    @objc optional var artist: String { get }
    @objc optional var name: String { get }
}

extension SBObject: MusicTrack {}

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
