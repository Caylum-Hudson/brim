import Cocoa

/// How the open notch looks. Dials and Color Blocks come apart into pieces,
/// Liquid Glass into one module for each widget, and Classic keeps everything in one bar.
enum NotchLook: String, CaseIterable {
    case dials, blocks, classic, glass

    /// A look being tried before it is kept. It is drawn, and never saved.
    static var trial: NotchLook?
    static var saved: NotchLook { NotchLook(rawValue: AppSettings.notchLook) ?? .dials }
    static var current: NotchLook { trial ?? saved }
    var isPieces: Bool { self != .classic }
}

/// Everything a widget can say about itself at a glance. The tile renderer
/// and VoiceOver both read this, so a widget only describes its state once.
struct NotchReadout {
    enum Tint { case accent, amber, coral, violet, sky, red, pink }

    /// The widgets Liquid Glass shows in a way of their own.
    enum Module { case clock, focus, output, battery, timer, button, alert }

    struct Gauge: Equatable {
        let symbol: String
        let name: String
        let value: String
        let progress: Double
    }

    enum Kind {
        /// Album art, title, artist and how far through the song is.
        case media(title: String, artist: String, artwork: NSImage?, progress: Double?, isPlaying: Bool)
        /// A number with a level behind it.
        case gauge(value: String, progress: Double)
        case gauges([Gauge])
        /// A number or word with no level.
        case value(String)
        /// Two short rows, such as download and upload speed.
        case rows([(symbol: String, text: String)])
        case toggle(isOn: Bool)
        case files(count: Int, thumbnails: [NSImage])
        /// A button with nothing to report.
        case action
    }

    var symbol: String
    var image: NSImage?
    var name: String
    var tint: Tint
    var kind: Kind
    var detail: String?
    var fill: NSColor?
    var glass: Module? = nil
    /// Liquid Glass's second line, where the name would only repeat the value and the symbol.
    var note: String? = nil

    var isAction: Bool { if case .action = kind { return true }; return false }

    /// The value on its own, as VoiceOver should read it.
    var spokenValue: String? {
        switch kind {
        case let .media(title, artist, _, _, isPlaying):
            guard !title.isEmpty else { return "Nothing playing" }
            let song = artist.isEmpty ? title : "\(title) by \(artist)"
            return isPlaying ? song : "\(song), paused"
        case let .gauge(value, _), let .value(value): return value
        case let .gauges(list): return list.map { "\($0.name) \($0.value)" }.joined(separator: ", ")
        case let .rows(rows): return rows.map(\.text).joined(separator: ", ")
        case let .toggle(isOn): return isOn ? "On" : "Off"
        case let .files(count, _): return count == 1 ? "1 item" : "\(count) items"
        case .action: return nil
        }
    }
}

/// The name, logo and color a widget starts from, before it adds live information.
struct NotchIdentity {
    let name: String
    let symbol: String
    let tint: NotchReadout.Tint
    let glass: NotchReadout.Module?

    init(_ name: String, _ symbol: String, _ tint: NotchReadout.Tint = .accent, _ glass: NotchReadout.Module? = nil) {
        self.name = name
        self.symbol = symbol
        self.tint = tint
        self.glass = glass
    }
}

extension ItemType {
    var notchIdentity: NotchIdentity {
        switch self {
        case let .staticButton(title: title): return .init(title.trimmingCharacters(in: .whitespaces), "", .accent)
        case .timeButton: return .init("Time", "clock.fill", .sky, .clock)
        case .battery: return .init("Battery", "battery.100", .accent, .battery)
        case .cpu: return .init("CPU", "cpu.fill", .sky)
        case .ramUsage: return .init("Memory", "memorychip.fill", .violet)
        case .gpuUsage: return .init("GPU", "display", .accent)
        case .boardTemperature: return .init("Board", "thermometer.medium", .amber)
        case .cpuTemperature: return .init("CPU Temp", "thermometer.medium", .coral)
        case .systemMonitor: return .init("Monitor", "speedometer", .sky)
        case .sleep: return .init("Sleep", "moon.zzz.fill", .violet)
        case .weather, .yandexWeather: return .init("Weather", "cloud.sun.fill", .amber)
        case let .currency(interval: _, from: from, to: to, full: _): return .init("\(from) → \(to)", "dollarsign.circle.fill", .accent)
        case .inputsource: return .init("Input", "keyboard.fill", .sky)
        case .music, .notchMiniMedia: return .init("Music", "music.note", .pink)
        case .group: return .init("Group", "square.grid.2x2.fill", .accent)
        case .nightShift: return .init("Night Shift", "moon.stars.fill", .amber)
        case .dnd: return .init("Focus Mode", "moon.fill", .violet, .focus)
        case .pomodoro: return .init("Focus", "timer", .amber, .timer)
        case .network: return .init("Network", "arrow.up.arrow.down", .sky)
        case .darkMode: return .init("Dark Mode", "circle.lefthalf.filled", .violet)
        case .micMute: return .init("Mic", "mic.fill", .accent)
        case .audioOutput: return .init("Sound", "airpodspro", .violet, .output)
        case .quickShortcut: return .init("Shortcut", "bolt.fill", .amber)
        case .appButton: return .init("App", "app.fill", .accent)
        case .notchProfile: return .init("Setup", "", .accent)
        case .notchPin: return .init("Pin", "pin.fill", .accent)
        case .notchFileShelf: return .init("Shelf", "tray.and.arrow.down.fill", .accent)
        case .notchAirDrop: return .init("AirDrop", "dot.radiowaves.left.and.right", .accent)
        case .notchScratchpad: return .init("Note", "note.text", .amber, .button)
        case .notchMirror: return .init("Mirror", "web.camera.fill", .sky)
        case .notchClipboard: return .init("Clips", "list.clipboard.fill", .accent)
        case .notchRecentTray: return .init("Recents", "photo.stack.fill", .sky)
        case .notchAppVolume: return .init("Volume", "speaker.wave.2.fill", .violet)
        case .notchKeepAwake: return .init("Awake", "cup.and.saucer.fill", .coral, .timer)
        case .notchRunawayAlert: return .init("Busy Apps", "flame.fill", .coral, .alert)
        case .notchMeetingMode: return .init("Meeting", "video.fill", .sky)
        case .notchColorPicker: return .init("Color", "eyedropper", .pink, .button)
        case .notchConvert: return .init("Convert", "arrow.left.arrow.right", .accent)
        default: return .init("", "", .accent)
        }
    }
}

extension BarItemDefinition {
    /// The type's own identity, with the words and picture the user gave this one.
    var notchIdentity: NotchIdentity {
        let base = type.notchIdentity
        var name = base.name
        if case let .title(value)? = additionalParameters[.title], !value.trimmingCharacters(in: .whitespaces).isEmpty { name = value }
        var symbol = base.symbol
        if case .image? = additionalParameters[.image] { symbol = "" }
        return NotchIdentity(name, symbol, base.tint, base.glass)
    }
}

extension CustomButtonTouchBarItem {
    /// Percent signs and units are dropped inside a dial: the logo already says what it counts.
    static func bareNumber(_ text: String) -> String {
        text.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "°C", with: "°")
            .replacingOccurrences(of: "°F", with: "°").trimmingCharacters(in: .whitespaces)
    }

    /// The starting point: a button with words is an action, and a widget whose
    /// words hold a reading shows that reading.
    func baseReadout() -> NotchReadout {
        let identity = notchIdentity ?? NotchIdentity("", "", .accent)
        let text = attributedTitle.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = identity.name.isEmpty ? text : identity.name
        return NotchReadout(
            symbol: identity.symbol,
            image: identity.symbol.isEmpty ? image : nil,
            name: label,
            tint: identity.tint,
            kind: .action,
            detail: nil,
            fill: notchFill,
            glass: identity.glass
        )
    }
}

// MARK: - Colors

/// The three pieces and the tile colors for one palette.
struct NotchPieceColors {
    let left: [NSColor]
    let middle: [NSColor]
    let right: [NSColor]
    let leftRim: NSColor
    let middleRim: NSColor
    let rightRim: NSColor

    static var current: NotchPieceColors { NotchPalette.current.pieces }

    static let ink = NSColor(srgbRed: 0.043, green: 0.078, blue: 0.086, alpha: 1)
    static var text: NSColor { NSColor(white: 1, alpha: 0.97) }
    static var secondaryText: NSColor { NSColor(white: 1, alpha: 0.68) }
    static var track: NSColor { NSColor(white: 1, alpha: 0.18) }

    private static func hex(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    static func color(_ tint: NotchReadout.Tint) -> NSColor {
        let palette = NotchPalette.current
        switch tint {
        case .accent: return palette.rim
        // Keep neighbors apart when a palette's accent is already lavender or amber.
        case .violet: return palette.id == "iris" ? hex(0x9EE7D4) : hex(0xC9B0FF)
        case .amber: return palette.id == "daybreak" ? hex(0xFFE08F) : hex(0xFFD18A)
        case .coral: return hex(0xFFA98F)
        case .sky: return hex(0x9ED0FF)
        case .red: return hex(0xFF8F85)
        case .pink: return hex(0xFFA6D1)
        }
    }
}
