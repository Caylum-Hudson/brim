import AppKit
import Foundation

extension Data {
    func barItemDefinitions() -> [BarItemDefinition]? {
           guard let string = String(data:self,encoding:.utf8), let data = string.stripComments().data(using:.utf8) else { return nil }
           return try? JSONDecoder().decode([BarItemDefinition].self, from:data)
    }
}

struct BarItemDefinition: Decodable {
    let type: ItemType
    let actions: [Action]
    let legacyAction: LegacyActionType
    let legacyLongAction: LegacyLongActionType
    let additionalParameters: [GeneralParameters.CodingKeys: GeneralParameter]
    // Runtime-only identity for the generated Resolve page selector. It is never decoded or encoded.
    let isStudioResolvePagePicker: Bool
    let notchZone: String?
    /// A half-height widget that takes a whole place in the notch.
    let notchTall: Bool
    /// Set by Studio, not by hand: it keeps a whole place so its neighbors stay as they were.
    let notchAlone: Bool
    var studioId: String? {
        if case let .studioId(value)? = additionalParameters[.studioId] { return value }
        return nil
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case actions
        case notchZone
        case notchTall
        case notchAlone
    }

    init(type: ItemType, actions: [Action], action: LegacyActionType, legacyLongAction: LegacyLongActionType, additionalParameters: [GeneralParameters.CodingKeys: GeneralParameter], isStudioResolvePagePicker: Bool = false, notchZone: String? = nil, notchTall: Bool = false, notchAlone: Bool = false) {
        self.type = type
        self.actions = actions
        self.legacyAction = action
        self.legacyLongAction = legacyLongAction
        self.additionalParameters = additionalParameters
        self.isStudioResolvePagePicker = isStudioResolvePagePicker
        self.notchZone = (notchZone == "leftWing" || notchZone == "rightWing") ? notchZone : nil
        self.notchTall = notchTall
        self.notchAlone = notchAlone
    }

    private struct AnyCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = "\(intValue)" }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        let actions = try container.decodeIfPresent([Action].self, forKey: .actions)
        let rawNotchZone = try container.decodeIfPresent(String.self, forKey: .notchZone)
        let notchZone = (rawNotchZone == "leftWing" || rawNotchZone == "rightWing") ? rawNotchZone : nil
        let notchTall = (try? container.decodeIfPresent(Bool.self, forKey: .notchTall)) ?? false
        let notchAlone = (try? container.decodeIfPresent(Bool.self, forKey: .notchAlone)) ?? false
        let parametersDecoder = SupportedTypesHolder.sharedInstance.lookup(by: type, actions: actions ?? [])
        var additionalParameters = try GeneralParameters(from: decoder).parameters

        let (itemType, decodedActions, action, longAction, parameters) = try parametersDecoder(decoder)
        if decodedActions.contains(where: { $0.isLaunchSession }) {
            guard case .staticButton = itemType,
                  decodedActions.count == 1,
                  case .none = action,
                  case .none = longAction else {
                throw DecodingError.dataCorruptedError(
                    forKey: .actions,
                    in: container,
                    debugDescription: "A launchSession button must be a staticButton with one action and no legacy actions."
                )
            }
            let rawKeys = try decoder.container(keyedBy: AnyCodingKey.self).allKeys.map(\.stringValue)
            let legacyKeys: Set<String> = ["action", "longAction", "url", "longUrl", "keycode", "longKeycode", "modifiers", "longModifiers"]
            if rawKeys.contains(where: { legacyKeys.contains($0) }) {
                throw DecodingError.dataCorruptedError(
                    forKey: .actions,
                    in: container,
                    debugDescription: "A launchSession button cannot include legacy action keys."
                )
            }
        }
        parameters.forEach { if additionalParameters[$0] == nil { additionalParameters[$0] = $1 } }
        self.init(type: itemType, actions: decodedActions, action: action, legacyLongAction: longAction, additionalParameters: additionalParameters, notchZone: notchZone, notchTall: notchTall, notchAlone: notchAlone)
    }
}

typealias ParametersDecoder = (Decoder) throws -> (
    item: ItemType,
    actions: [Action],
    legacyAction: LegacyActionType,
    legacyLongAction: LegacyLongActionType,
    parameters: [GeneralParameters.CodingKeys: GeneralParameter]
)

class SupportedTypesHolder {
    private var supportedTypes: [String: ParametersDecoder] = [
        "escape": { _ in (
            item: .staticButton(title: "esc"),
            actions: [
                Action(trigger: .singleTap, value: .keyPress(keycode: 53))
            ],
            legacyAction: .none,
            legacyLongAction: .none,
            parameters: [.align: .align(.left)]
        ) },

        "delete": { _ in (
            item: .staticButton(title: "del"),
            actions: [
                Action(trigger: .singleTap, value: .keyPress(keycode: 117))
            ],
            legacyAction: .none,
            legacyLongAction: .none,
            parameters: [:]
        ) },

        "brightnessUp": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("brightnessUp",fallback:#imageLiteral(resourceName: "brightnessUp"))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_BRIGHTNESS_UP))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "brightnessDown": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("brightnessDown",fallback:#imageLiteral(resourceName: "brightnessDown"))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_BRIGHTNESS_DOWN))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "illuminationUp": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("illuminationUp",fallback:#imageLiteral(resourceName: "ill_up"))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_ILLUMINATION_UP))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "illuminationDown": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("illuminationDown",fallback:#imageLiteral(resourceName: "ill_down"))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_ILLUMINATION_DOWN))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "volumeDown": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("volumeDown",fallback:NSImage(named:NSImage.touchBarVolumeDownTemplateName))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_SOUND_DOWN))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "volumeUp": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("volumeUp",fallback:NSImage(named:NSImage.touchBarVolumeUpTemplateName))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_SOUND_UP))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "mute": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("mute",fallback:NSImage(named:NSImage.touchBarAudioOutputMuteTemplateName))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_MUTE))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "previous": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("previous",fallback:NSImage(named:NSImage.touchBarRewindTemplateName))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_PREVIOUS))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "play": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("play",fallback:NSImage(named:NSImage.touchBarPlayPauseTemplateName))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_PLAY))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "next": { _ in
            let imageParameter = GeneralParameter.image(source: StudioControlStyle.image("next",fallback:NSImage(named:NSImage.touchBarFastForwardTemplateName))!)
            return (
                item: .staticButton(title: ""),
                actions: [
                    Action(trigger: .singleTap, value: .hidKey(keycode: NX_KEYTYPE_NEXT))
                ],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: [.image: imageParameter]
            )
        },

        "sleep": { _ in
            var params: [GeneralParameters.CodingKeys: GeneralParameter] = [.width: .width(38)]
            if let img = StudioControlStyle.image("sleep", fallback: NSImage(systemSymbolName: "moon.zzz.fill", accessibilityDescription: "Sleep")) {
                params[.image] = .image(source: img)
            }
            return (
                item: .sleep,
                actions: [],
                legacyAction: .none,
                legacyLongAction: .none,
                parameters: params
            )
        },

        "displaySleep": { _ in (
            item: .staticButton(title: "Display sleep unavailable"),
            actions: [
                Action(trigger: .singleTap, value: .shellScript(executable: "/usr/bin/pmset", parameters: ["displaysleepnow"]))
            ],
            legacyAction: .none,
            legacyLongAction: .none,
            parameters: [:]
        ) },

    ]

    static let sharedInstance = SupportedTypesHolder()

    func lookup(by type: String, actions: [Action]) -> ParametersDecoder {
        return supportedTypes[type] ?? { decoder in (
            item: try ItemType(from: decoder),
            actions: actions,
            legacyAction: try LegacyActionType(from: decoder),
            legacyLongAction: try LegacyLongActionType(from: decoder),
            parameters: [:]
        ) }
    }

    func register(typename: String, decoder: @escaping ParametersDecoder) {
        supportedTypes[typename] = decoder
    }

    func register(typename: String, item: ItemType, actions: [Action], legacyAction: LegacyActionType, legacyLongAction: LegacyLongActionType) {
        register(typename: typename) { _ in
            (
                item: item,
                actions,
                legacyAction,
                legacyLongAction,
                parameters: [:]
            )
        }
    }
}

enum ItemType: Decodable {
    case staticButton(title: String)
    case appleScriptTitledButton(source: SourceProtocol, refreshInterval: Double, alternativeImages: [String: SourceProtocol])
    case shellScriptTitledButton(source: SourceProtocol, refreshInterval: Double)
    case timeButton(formatTemplate: String, timeZone: String?, locale: String?)
    case battery
    case cpu(refreshInterval: Double)
    case ramUsage
    case gpuUsage
    case boardTemperature
    case cpuTemperature
    case systemMonitor(metrics: [String])
    case dock(autoResize: Bool, filter: String?)
    case appButton(bundleId: String, showLabel: Bool, title: String?)
    case appBlock(apps: [String], autoResize: Bool)
    case windowSnap(mode: String)
    case micMute
    case audioOutput
    case quickShortcut(shortcut: String, title: String?)
    case sleep
    case volume
    case brightness(refreshInterval: Double)
    case resolveColorDial(parameter: String, channel: String, sensitivity: String)
    case resolveNumericDial(title: String, step: Double, binding: ResolveNumericBinding?)
    case resolveTimelineJog(sensitivity: String)
    case weather(interval: Double, units: String, api_key: String, icon_type: String, city: String?)
    case yandexWeather(interval: Double)
    case currency(interval: Double, from: String, to: String, full: Bool)
    case inputsource
    case music(interval: Double, disableMarquee: Bool)
    case group(items: [BarItemDefinition])
    case nightShift
    case dnd
    case pomodoro(workTime: Double, restTime: Double)
    case network(flip: Bool, units: String)
    case darkMode
    case swipe(direction: String, fingers: Int, minOffset: Float, sourceApple: SourceProtocol?, sourceBash: SourceProtocol?)
    case upnext(from: Double, to: Double, maxToShow: Int, autoResize: Bool, interval: Double)
    case notchProfile
    case notchPin
    case notchFileShelf
    case notchAirDrop
    case notchScratchpad
    case notchMirror
    case notchClipboard
    case notchMiniMedia
    case notchRecentTray
    case notchAppVolume
    case notchKeepAwake
    case notchRunawayAlert
    case notchMeetingMode
    case notchColorPicker
    case notchConvert

    private enum CodingKeys: String, CodingKey {
        case type
        case title
        case source
        case refreshInterval
        case from
        case to
        case full
        case timeZone
        case units
        case api_key
        case icon_type
        case formatTemplate
        case locale
        case image
        case url
        case longUrl
        case items
        case workTime
        case restTime
        case flip
        case autoResize
        case filter
        case bundleId
        case showLabel
        case apps
        case mode
        case shortcut
        case city
        case disableMarquee
        case alternativeImages
        case sourceApple
        case sourceBash
        case direction
        case fingers
        case minOffset
        case maxToShow
        case metrics
        case parameter
        case channel
        case sensitivity
        case step
        case binding
    }

    enum ItemTypeRaw: String, Decodable {
        case staticButton
        case appleScriptTitledButton
        case shellScriptTitledButton
        case timeButton
        case battery
        case cpu
        case ramUsage
        case gpuUsage
        case boardTemperature
        case cpuTemperature
        case systemMonitor
        case dock
        case appButton
        case appBlock
        case windowSnap
        case micMute
        case audioOutput
        case quickShortcut
        case sleep
        case volume
        case brightness
        case resolveColorDial
        case resolveNumericDial
        case resolveTimelineJog
        case weather
        case yandexWeather
        case currency
        case inputsource
        case music
        case group
        case nightShift
        case dnd
        case pomodoro
        case network
        case darkMode
        case swipe
        case upnext
        case notchProfile
        case notchPin
        case notchFileShelf
        case notchAirDrop
        case notchScratchpad
        case notchMirror
        case notchClipboard
        case notchMiniMedia
        case notchRecentTray
        case notchAppVolume
        case notchKeepAwake
        case notchRunawayAlert
        case notchMeetingMode
        case notchColorPicker
        case notchConvert
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ItemTypeRaw.self, forKey: .type)
        switch type {
        case .appleScriptTitledButton:
            let source = try container.decode(Source.self, forKey: .source)
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 1800.0
            let alternativeImages = try container.decodeIfPresent([String: Source].self, forKey: .alternativeImages) ?? [:]
            self = .appleScriptTitledButton(source: source, refreshInterval: interval, alternativeImages: alternativeImages)
            
        case .shellScriptTitledButton:
            let source = try container.decode(Source.self, forKey: .source)
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 1800.0
            self = .shellScriptTitledButton(source: source, refreshInterval: interval)

        case .staticButton:
            let title = try container.decode(String.self, forKey: .title)
            self = .staticButton(title: title)

        case .timeButton:
            let template = try container.decodeIfPresent(String.self, forKey: .formatTemplate) ?? "HH:mm"
            let timeZone = try container.decodeIfPresent(String.self, forKey: .timeZone) ?? nil
            let locale = try container.decodeIfPresent(String.self, forKey: .locale) ?? nil
            self = .timeButton(formatTemplate: template, timeZone: timeZone, locale: locale)

        case .battery:
            self = .battery
            
        case .cpu:
            let refreshInterval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 5.0
            self = .cpu(refreshInterval: refreshInterval)

        case .ramUsage:
            self = .ramUsage
        case .gpuUsage:
            self = .gpuUsage
        case .boardTemperature:
            self = .boardTemperature
        case .cpuTemperature:
            self = .cpuTemperature
        case .systemMonitor:
            let requested = try container.decodeIfPresent([String].self, forKey: .metrics) ?? ["cpu", "gpu", "memory", "temperature"]
            let order = ["cpu", "gpu", "memory", "temperature"]
            self = .systemMonitor(metrics: order.filter { requested.contains($0) })

        case .dock:
            let autoResize = try container.decodeIfPresent(Bool.self, forKey: .autoResize) ?? false
            let filterRegexString = try container.decodeIfPresent(String.self, forKey: .filter)
            self = .dock(autoResize: autoResize, filter: filterRegexString)

        case .appButton:
            let rawBundleId = (try container.decodeIfPresent(String.self, forKey: .bundleId) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let validBundleId = rawBundleId.isEmpty || (rawBundleId.utf8.count <= 255 && rawBundleId.range(of: "\\A[A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)*\\z", options: .regularExpression) != nil)
            let bundleId = validBundleId ? rawBundleId : ""
            let showLabel = try container.decodeIfPresent(Bool.self, forKey: .showLabel) ?? false
            let title = try container.decodeIfPresent(String.self, forKey: .title)
            self = .appButton(bundleId: bundleId, showLabel: showLabel, title: title)

        case .appBlock:
            let rawApps = try container.decodeIfPresent([String].self, forKey: .apps) ?? []
            var seen = Set<String>()
            let apps = rawApps.compactMap { raw -> String? in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.utf8.count <= 255,
                      trimmed.range(of: "\\A[A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)*\\z", options: .regularExpression) != nil,
                      seen.insert(trimmed).inserted else { return nil }
                return trimmed
            }
            let autoResize = try container.decodeIfPresent(Bool.self, forKey: .autoResize) ?? true
            self = .appBlock(apps: Array(apps.prefix(12)), autoResize: autoResize)

        case .windowSnap:
            let mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "strip"
            let validModes: Set<String> = ["strip", "leftHalf", "rightHalf", "maximize", "center"]
            self = .windowSnap(mode: validModes.contains(mode) ? mode : "strip")

        case .micMute:
            self = .micMute

        case .audioOutput:
            self = .audioOutput

        case .quickShortcut:
            let rawShortcut = (try container.decodeIfPresent(String.self, forKey: .shortcut) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let shortcut = LaunchSession.isValidShortcut(rawShortcut) ? rawShortcut : ""
            let title = try container.decodeIfPresent(String.self, forKey: .title)
            self = .quickShortcut(shortcut: shortcut, title: title)

        case .sleep:
            self = .sleep

        case .volume:
            self = .volume

        case .brightness:
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 0.5
            self = .brightness(refreshInterval: interval)

        case .resolveColorDial:
            let parameter = try container.decodeIfPresent(String.self, forKey: .parameter) ?? "lift"
            let channel = try container.decodeIfPresent(String.self, forKey: .channel) ?? "Y"
            let sensitivity = try container.decodeIfPresent(String.self, forKey: .sensitivity) ?? "fine"
            self = .resolveColorDial(parameter: parameter, channel: channel, sensitivity:sensitivity)

        case .resolveNumericDial:
            let title = try container.decodeIfPresent(String.self, forKey: .title) ?? "HDR"
            let step = try container.decodeIfPresent(Double.self, forKey: .step) ?? 0.01
            guard step.isFinite, step >= 0.0001, step <= 1 else { throw DecodingError.dataCorruptedError(forKey:.step,in:container,debugDescription:"Numeric dial step must be between 0.0001 and 1.") }
            let binding = try container.decodeIfPresent(ResolveNumericBinding.self, forKey:.binding)
            guard binding == nil || binding?.isValid == true else { throw DecodingError.dataCorruptedError(forKey:.binding,in:container,debugDescription:"Invalid learned HDR binding.") }
            self = .resolveNumericDial(title:title,step:step,binding:binding)

        case .resolveTimelineJog:
            let sensitivity = try container.decodeIfPresent(String.self, forKey: .sensitivity) ?? "fine"
            self = .resolveTimelineJog(sensitivity:sensitivity)

        case .weather:
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 1800.0
            guard interval.isFinite, interval >= 1.0, interval <= 86400.0 else {
                throw DecodingError.dataCorruptedError(forKey: .refreshInterval, in: container, debugDescription: "refreshInterval must be between 1 and 86400 seconds")
            }
            let units = try container.decodeIfPresent(String.self, forKey: .units) ?? "metric"
            let api_key = try container.decodeIfPresent(String.self, forKey: .api_key) ?? ""
            let icon_type = try container.decodeIfPresent(String.self, forKey: .icon_type) ?? "text"
            let city = try container.decodeIfPresent(String.self, forKey: .city)
            self = .weather(interval: interval, units: units, api_key: api_key, icon_type: icon_type, city: city)
            
        case .yandexWeather:
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 1800.0
            guard interval.isFinite, interval >= 1.0, interval <= 86400.0 else {
                throw DecodingError.dataCorruptedError(forKey: .refreshInterval, in: container, debugDescription: "refreshInterval must be between 1 and 86400 seconds")
            }
            self = .yandexWeather(interval: interval)

        case .currency:
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 600.0
            guard interval.isFinite, interval >= 1.0, interval <= 86400.0 else {
                throw DecodingError.dataCorruptedError(forKey: .refreshInterval, in: container, debugDescription: "refreshInterval must be between 1 and 86400 seconds")
            }
            let from = try container.decodeIfPresent(String.self, forKey: .from) ?? "RUB"
            let to = try container.decodeIfPresent(String.self, forKey: .to) ?? "USD"
            let full = try container.decodeIfPresent(Bool.self, forKey: .full) ?? false
            self = .currency(interval: interval, from: from, to: to, full: full)

        case .inputsource:
            self = .inputsource

        case .music:
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 5.0
            guard interval.isFinite, interval >= 1.0, interval <= 86400.0 else {
                throw DecodingError.dataCorruptedError(forKey: .refreshInterval, in: container, debugDescription: "refreshInterval must be between 1 and 86400 seconds")
            }
            let disableMarquee = try container.decodeIfPresent(Bool.self, forKey: .disableMarquee) ?? false
            self = .music(interval: interval, disableMarquee: disableMarquee)

        case .group:
            let items = try container.decode([BarItemDefinition].self, forKey: .items)
            self = .group(items: items)

        case .nightShift:
            self = .nightShift

        case .dnd:
            self = .dnd

        case .pomodoro:
            let workTime = try container.decodeIfPresent(Double.self, forKey: .workTime) ?? 1500.0
            let restTime = try container.decodeIfPresent(Double.self, forKey: .restTime) ?? 600.0
            guard workTime.isFinite, workTime >= 1.0, workTime <= 86400.0,
                  restTime.isFinite, restTime >= 1.0, restTime <= 86400.0 else {
                throw DecodingError.dataCorruptedError(forKey: .workTime, in: container, debugDescription: "Pomodoro times must be between 1 and 86400 seconds")
            }
            self = .pomodoro(workTime: workTime, restTime: restTime)

        case .network:
            let flip = try container.decodeIfPresent(Bool.self, forKey: .flip) ?? false
            let units = try container.decodeIfPresent(String.self, forKey: .units) ?? "dynamic"
            self = .network(flip: flip, units: units)

        case .darkMode:
            self = .darkMode
            
        case .swipe:
            let sourceApple = try container.decodeIfPresent(Source.self, forKey: .sourceApple)
            let sourceBash = try container.decodeIfPresent(Source.self, forKey: .sourceBash)
            let direction = try container.decode(String.self, forKey: .direction)
            let fingers = try container.decode(Int.self, forKey: .fingers)
            let minOffset = try container.decodeIfPresent(Float.self, forKey: .minOffset) ?? 0.0
            self = .swipe(direction: direction, fingers: fingers, minOffset: minOffset, sourceApple: sourceApple, sourceBash: sourceBash)

        case .upnext:
            let from = try container.decodeIfPresent(Double.self, forKey: .from) ?? 0 // Lower bounds of period of time in hours to search for events
            let to = try container.decodeIfPresent(Double.self, forKey: .to) ?? 12 // Upper bounds of period of time in hours to search for events
            let maxToShow = try container.decodeIfPresent(Int.self, forKey: .maxToShow) ?? 3 // 1 indexed array.  Get the 1st, 2nd, 3rd event to display multiple notifications
            let autoResize = try container.decodeIfPresent(Bool.self, forKey: .autoResize) ?? false
            let interval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 60.0
            guard from.isFinite, to.isFinite, maxToShow >= 1, maxToShow <= 20, interval.isFinite, interval >= 1.0, interval <= 86400.0 else {
                throw DecodingError.dataCorruptedError(forKey: .refreshInterval, in: container, debugDescription: "Invalid upnext parameters")
            }
            self = .upnext(from: from, to: to, maxToShow: maxToShow, autoResize: autoResize, interval: interval)

        case .notchProfile:
            self = .notchProfile

        case .notchPin:
            self = .notchPin

        case .notchFileShelf:
            self = .notchFileShelf

        case .notchAirDrop:
            self = .notchAirDrop

        case .notchScratchpad:
            self = .notchScratchpad

        case .notchMirror:
            self = .notchMirror

        case .notchClipboard:
            self = .notchClipboard

        case .notchMiniMedia:
            self = .notchMiniMedia

        case .notchRecentTray:
            self = .notchRecentTray

        case .notchAppVolume:
            self = .notchAppVolume

        case .notchKeepAwake:
            self = .notchKeepAwake

        case .notchRunawayAlert:
            self = .notchRunawayAlert

        case .notchMeetingMode:
            self = .notchMeetingMode

        case .notchColorPicker:
            self = .notchColorPicker

        case .notchConvert:
            self = .notchConvert
        }
    }
}

struct Action: Decodable {
    enum Trigger: String, Decodable {
        case singleTap
        case doubleTap
        case tripleTap
        case longTap
    }
    
    enum Value {
        case none
        case hidKey(keycode: Int32)
        case keyPress(keycode: Int)
        case modifiedKeyPress(keycode: Int, modifiers: [String])
        case appleScript(source: SourceProtocol)
        case shellScript(executable: String, parameters: [String])
        case custom(closure: () -> Void)
        case openUrl(url: String)
    }
    
    private enum ActionTypeRaw: String, Decodable {
        case hidKey
        case keyPress
        case appleScript
        case shellScript
        case openUrl
        case launchSession
    }
    
    enum CodingKeys: String, CodingKey {
        case trigger
        case action
        case keycode
        case modifiers
        case actionAppleScript
        case executablePath
        case shellArguments
        case url
        case session
    }
    
    private struct AnyCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = "\(intValue)" }
    }

    let trigger: Trigger
    let value: Value
    let isLaunchSession: Bool
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        trigger = try container.decode(Trigger.self, forKey: .trigger)
        let type = try container.decodeIfPresent(ActionTypeRaw.self, forKey: .action)

        switch type {
        case .some(.hidKey):
            let keycode = try container.decode(Int32.self, forKey: .keycode)
            guard (0...255).contains(keycode) else {
                throw DecodingError.dataCorruptedError(forKey: .keycode, in: container, debugDescription: "hidKey keycode out of range")
            }
            value = .hidKey(keycode: keycode)
            isLaunchSession = false

        case .some(.keyPress):
            let keycode = try container.decode(Int.self, forKey: .keycode)
            guard (0...65535).contains(keycode) else {
                throw DecodingError.dataCorruptedError(forKey: .keycode, in: container, debugDescription: "keyPress keycode out of range")
            }
            let modifiers = try container.decodeIfPresent([String].self, forKey: .modifiers) ?? []
            value = modifiers.isEmpty ? .keyPress(keycode: keycode) : .modifiedKeyPress(keycode:keycode,modifiers:modifiers)
            isLaunchSession = false

        case .some(.appleScript):
            let source = try container.decode(Source.self, forKey: .actionAppleScript)
            value = .appleScript(source: source)
            isLaunchSession = false

        case .some(.shellScript):
            let executable = try container.decode(String.self, forKey: .executablePath)
            let parameters = try container.decodeIfPresent([String].self, forKey: .shellArguments) ?? []
            value = .shellScript(executable: executable, parameters: parameters)
            isLaunchSession = false

        case .some(.launchSession):
            let raw = try decoder.container(keyedBy: AnyCodingKey.self)
            let allowed: Set<String> = ["trigger", "action", "session"]
            for key in raw.allKeys where !allowed.contains(key.stringValue) {
                throw DecodingError.dataCorruptedError(forKey: key, in: raw, debugDescription: "Unknown launchSession action key: \(key.stringValue)")
            }
            let session = try container.decode(LaunchSession.self, forKey:.session)
            guard trigger == .singleTap, session.valid else {
                throw DecodingError.dataCorruptedError(forKey:.session, in:container, debugDescription:"Invalid launch session")
            }
            value = .custom(closure:{ session.launch() })
            isLaunchSession = true
        case .some(.openUrl):
            let url = try container.decode(String.self, forKey: .url)
            value = .openUrl(url: url)
            isLaunchSession = false
        case .none:
            value = .none
            isLaunchSession = false
        }
    }
    
    init(trigger: Trigger, value: Value, isLaunchSession: Bool = false) {
        self.trigger = trigger
        self.value = value
        self.isLaunchSession = isLaunchSession
    }
}

enum LegacyActionType: Decodable {
    case none
    case hidKey(keycode: Int32)
    case keyPress(keycode: Int)
    case appleScript(source: SourceProtocol)
    case shellScript(executable: String, parameters: [String])
    case custom(closure: () -> Void)
    case openUrl(url: String)

    private enum CodingKeys: String, CodingKey {
        case action
        case keycode
        case actionAppleScript
        case executablePath
        case shellArguments
        case url
    }

    private enum ActionTypeRaw: String, Decodable {
        case hidKey
        case keyPress
        case appleScript
        case shellScript
        case openUrl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decodeIfPresent(ActionTypeRaw.self, forKey: .action)

        switch type {
        case .some(.hidKey):
            let keycode = try container.decode(Int32.self, forKey: .keycode)
            guard (0...255).contains(keycode) else {
                throw DecodingError.dataCorruptedError(forKey: .keycode, in: container, debugDescription: "hidKey keycode out of range")
            }
            self = .hidKey(keycode: keycode)

        case .some(.keyPress):
            let keycode = try container.decode(Int.self, forKey: .keycode)
            guard (0...65535).contains(keycode) else {
                throw DecodingError.dataCorruptedError(forKey: .keycode, in: container, debugDescription: "keyPress keycode out of range")
            }
            self = .keyPress(keycode: keycode)

        case .some(.appleScript):
            let source = try container.decode(Source.self, forKey: .actionAppleScript)
            self = .appleScript(source: source)

        case .some(.shellScript):
            let executable = try container.decode(String.self, forKey: .executablePath)
            let parameters = try container.decodeIfPresent([String].self, forKey: .shellArguments) ?? []
            self = .shellScript(executable: executable, parameters: parameters)

        case .some(.openUrl):
            let url = try container.decode(String.self, forKey: .url)
            self = .openUrl(url: url)

        case .none:
            self = .none
        }
    }
}

enum LegacyLongActionType: Decodable {
    case none
    case hidKey(keycode: Int32)
    case keyPress(keycode: Int)
    case appleScript(source: SourceProtocol)
    case shellScript(executable: String, parameters: [String])
    case custom(closure: () -> Void)
    case openUrl(url: String)

    private enum CodingKeys: String, CodingKey {
        case longAction
        case longKeycode
        case longActionAppleScript
        case longExecutablePath
        case longShellArguments
        case longUrl
    }

    private enum LongActionTypeRaw: String, Decodable {
        case hidKey
        case keyPress
        case appleScript
        case shellScript
        case openUrl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let longType = try container.decodeIfPresent(LongActionTypeRaw.self, forKey: .longAction)

        switch longType {
        case .some(.hidKey):
            let keycode = try container.decode(Int32.self, forKey: .longKeycode)
            guard (0...255).contains(keycode) else {
                throw DecodingError.dataCorruptedError(forKey: .longKeycode, in: container, debugDescription: "hidKey keycode out of range")
            }
            self = .hidKey(keycode: keycode)

        case .some(.keyPress):
            let keycode = try container.decode(Int.self, forKey: .longKeycode)
            guard (0...65535).contains(keycode) else {
                throw DecodingError.dataCorruptedError(forKey: .longKeycode, in: container, debugDescription: "keyPress keycode out of range")
            }
            self = .keyPress(keycode: keycode)

        case .some(.appleScript):
            let source = try container.decode(Source.self, forKey: .longActionAppleScript)
            self = .appleScript(source: source)

        case .some(.shellScript):
            let executable = try container.decode(String.self, forKey: .longExecutablePath)
            let parameters = try container.decodeIfPresent([String].self, forKey: .longShellArguments) ?? []
            self = .shellScript(executable: executable, parameters: parameters)

        case .some(.openUrl):
            let longUrl = try container.decode(String.self, forKey: .longUrl)
            self = .openUrl(url: longUrl)

        case .none:
            self = .none
        }
    }
}

enum GeneralParameter {
    case studioPosition(_: CGFloat)
    case studioId(_: String)
    case studioPreviewSignature(_: String)
    case autoFitContent(_: Bool)
    case width(_: CGFloat)
    case image(source: SourceProtocol)
    case align(_: Align)
    case bordered(_: Bool)
    case background(_: NSColor)
    case title(_: String)
    case matchAppId(_: String)
}

struct GeneralParameters: Decodable {
    let parameters: [GeneralParameters.CodingKeys: GeneralParameter]

    enum CodingKeys: String, CodingKey {
        case studioPosition
        case studioId
        case studioPreviewSignature
        case autoFitContent
        case width
        case image
        case align
        case bordered
        case background
        case title
        case matchAppId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var result: [GeneralParameters.CodingKeys: GeneralParameter] = [:]

        if container.contains(.studioPosition) {
            let value = try container.decode(CGFloat.self, forKey:.studioPosition)
            guard (0...StudioLayout.width).contains(value) else {
                throw DecodingError.dataCorruptedError(forKey:.studioPosition, in:container, debugDescription:"X position must be between 0 and 1085")
            }
            result[.studioPosition] = .studioPosition(value)
        }
        if let value = try container.decodeIfPresent(String.self, forKey: .studioId) { result[.studioId] = .studioId(value) }
        if let value = try container.decodeIfPresent(String.self, forKey: .studioPreviewSignature) { result[.studioPreviewSignature] = .studioPreviewSignature(value) }
        if let value = try container.decodeIfPresent(Bool.self, forKey: .autoFitContent) { result[.autoFitContent] = .autoFitContent(value) }

        if let value = try container.decodeIfPresent(CGFloat.self, forKey:.width) {
            guard (1...StudioLayout.width).contains(value) else {
                throw DecodingError.dataCorruptedError(forKey: .width, in: container, debugDescription: "width must be between 1 and 1085")
            }
            result[.width] = .width(value)
        }

        if let imageSource = try container.decodeIfPresent(Source.self, forKey: .image) {
            result[.image] = .image(source: imageSource)
        }

        let align = try container.decodeIfPresent(Align.self, forKey: .align) ?? .center
        result[.align] = .align(align)

        if let borderedFlag = try container.decodeIfPresent(Bool.self, forKey: .bordered) {
            result[.bordered] = .bordered(borderedFlag)
        }

        if container.contains(.background) {
            guard let backgroundColor = try container.decode(String.self, forKey:.background).studioColor else {
                throw DecodingError.dataCorruptedError(forKey:.background, in:container, debugDescription:"Expected a hexadecimal widget color")
            }
            result[.background] = .background(backgroundColor)
        }

        if let title = try container.decodeIfPresent(String.self, forKey: .title) {
            result[.title] = .title(title)
        }

        if let matchAppId = try container.decodeIfPresent(String.self, forKey: .matchAppId) {
            result[.matchAppId] = .matchAppId(matchAppId)
        }

        parameters = result
    }
}

protocol SourceProtocol {
    var data: Data? { get }
    var string: String? { get }
    var image: NSImage? { get }
    var appleScript: NSAppleScript? { get }
}

struct Source: Decodable, SourceProtocol {
    let filePath: String?
    let base64: String?
    let studioSymbol: String?
    let inline: String?

    private enum CodingKeys: String, CodingKey {
        case filePath
        case base64
        case studioSymbol
        case inline
    }

    var data: Data? {
        return base64?.base64Data ?? inline?.data(using: .utf8) ?? filePath?.fileData
    }

    var string: String? {
        return inline ?? filePath?.fileString
    }

    var image: NSImage? {
        if let key = studioSymbol { return StudioControlStyle.image(key) }
        return data?.image
    }

    var appleScript: NSAppleScript? {
        return filePath?.fileURL.appleScript ?? string?.appleScript
    }

    private init(filePath: String?, base64: String?, inline: String?) {
        self.filePath = filePath
        self.studioSymbol = nil
        self.base64 = base64
        self.inline = inline
    }

    init(filePath: String) {
        self.init(filePath: filePath, base64: nil, inline: nil)
    }
}

extension NSImage: SourceProtocol {
    var data: Data? {
        return nil
    }

    var string: String? {
        return nil
    }

    var image: NSImage? {
        return self
    }

    var appleScript: NSAppleScript? {
        return nil
    }
}

extension String {
    var base64Data: Data? {
        return Data(base64Encoded: self)
    }

    var fileData: Data? {
        return try? Data(contentsOf: URL(fileURLWithPath: (self as NSString).expandingTildeInPath))
    }

    var fileString: String? {
        var encoding: String.Encoding = .utf8
        return try? String(contentsOf: URL(fileURLWithPath: (self as NSString).expandingTildeInPath), usedEncoding: &encoding)
    }

    var fileURL: URL {
        return URL(fileURLWithPath: (self as NSString).expandingTildeInPath)
    }

    var appleScript: NSAppleScript? {
        return NSAppleScript(source: self)
    }
}

extension Data {
    var utf8string: String? {
        return String(data: self, encoding: .utf8)
    }

    var image: NSImage? {
        return NSImage(data: self)?.resize(maxSize: NSSize(width: 24, height: 24))
    }
}

enum Align: String, Decodable {
    case left
    case center
    case right
}

extension URL {
    var appleScript: NSAppleScript? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return NSAppleScript(contentsOf: self, error: nil)
    }
}

extension BarItemDefinition {
    /// A tap on it sends previous, play or next.
    var tapsTransport: Bool {
        let keys = [NX_KEYTYPE_PREVIOUS, NX_KEYTYPE_PLAY, NX_KEYTYPE_NEXT, NX_KEYTYPE_REWIND, NX_KEYTYPE_FAST]
        if case let .hidKey(keycode: key) = legacyAction, keys.contains(key) { return true }
        return actions.contains { action in
            if action.trigger == .singleTap, case let .hidKey(keycode: key) = action.value { return keys.contains(key) }
            return false
        }
    }
}
