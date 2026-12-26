import AppKit

/// Only the names of bundled palettes cross the editor bridge. The physical
/// Touch Bar keeps its own button colors, including user-defined overrides.
struct NotchPalette: Decodable {
    let id: String
    let paletteRim: NSColor
    /// The accent of the notch and its pop-ups. Liquid Glass has no palette: it is macOS's own.
    var rim: NSColor { NotchGlass.isOn ? .white : paletteRim }
    let wing: NSColor
    let end: NSColor
    let pieces: NotchPieceColors

    private enum CodingKeys: CodingKey {
        case id, rim, wing, end, nativeWing, nativeWingEnd, pieceLeft, pieceMiddle, pieceRight, pieceRightRim
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        func color(_ key: CodingKeys) throws -> NSColor {
            guard let color = try values.decode(String.self, forKey: key).studioColor else {
                throw DecodingError.dataCorruptedError(forKey: key, in: values, debugDescription: "Invalid palette color")
            }
            return color
        }
        let rim = try color(.rim)
        paletteRim = rim
        let decodedWing = try color(.wing)
        let decodedEnd = try color(.end)
        let refined = Self.refinedWingColors(for: id, fallbackWing: decodedWing, fallbackEnd: decodedEnd)
        let decodedNativeWing = try values.decodeIfPresent(String.self, forKey: .nativeWing)?.studioColor
        let decodedNativeWingEnd = try values.decodeIfPresent(String.self, forKey: .nativeWingEnd)?.studioColor
        wing = decodedNativeWing ?? refined.wing
        end = decodedNativeWingEnd ?? refined.end
        func pair(_ key: CodingKeys, fallback: [NSColor]) throws -> [NSColor] {
            let colors = try values.decodeIfPresent([String].self, forKey: key)?.compactMap(\.studioColor) ?? []
            return colors.count == 2 ? colors : fallback
        }
        pieces = NotchPieceColors(
            left: try pair(.pieceLeft, fallback: [wing, .black]),
            middle: try pair(.pieceMiddle, fallback: [.black, .black]),
            right: try pair(.pieceRight, fallback: [.black, end]),
            leftRim: rim.withAlphaComponent(0.42),
            middleRim: NSColor(white: 1, alpha: 0.26),
            rightRim: (try values.decodeIfPresent(String.self, forKey: .pieceRightRim)?.studioColor ?? rim).withAlphaComponent(0.42)
        )
    }

    private static func hexColor(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    /// Tuned dark-compatible wing base gradients preserving Tide, Iris, and Daybreak character.
    private static func refinedWingColors(for id: String, fallbackWing: NSColor, fallbackEnd: NSColor) -> (wing: NSColor, end: NSColor) {
        switch id {
        case "tide":
            return (hexColor(0x12494C), hexColor(0x183D5B))
        case "iris":
            return (hexColor(0x4B306D), hexColor(0x333967))
        case "daybreak":
            return (hexColor(0x653622), hexColor(0x553044))
        default:
            return (fallbackWing, fallbackEnd)
        }
    }

    private init() {
        id = "tide"
        let rim = NSColor.systemMint
        paletteRim = rim
        let refined = Self.refinedWingColors(for: "tide", fallbackWing: .systemTeal, fallbackEnd: .systemIndigo)
        wing = refined.wing
        end = refined.end
        pieces = NotchPieceColors(left: [wing, .black], middle: [.black, .black], right: [.black, end],
                                  leftRim: rim.withAlphaComponent(0.42), middleRim: NSColor(white: 1, alpha: 0.26),
                                  rightRim: rim.withAlphaComponent(0.42))
    }

    static let all: [NotchPalette] = {
        guard let path = Bundle.main.url(forResource: "palettes", withExtension: "json"),
              let data = try? Data(contentsOf: path),
              let colors = try? JSONDecoder().decode([NotchPalette].self, from: data), !colors.isEmpty else {
            return [NotchPalette()]
        }
        return colors
    }()

    // Older workspaces only store hex colors. Match the editor on startup,
    // including when Brim launches at login with no editor window.
    static func resolve(_ settings: [String:Any]?) -> NotchPalette {
        if let id = settings?["palette"] as? String, let choice = all.first(where: { $0.id == id }) { return choice }
        var id = "tide"
        if let accent = (settings?["accent"] as? String)?.studioColor?.usingColorSpace(.sRGB),
           (245...320).contains(accent.hueComponent * 360) { id = "iris" }
        if let bg = (settings?["background"] as? String)?.studioColor?.usingColorSpace(.sRGB) {
            func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            let luma = 0.2126 * linear(bg.redComponent) + 0.7152 * linear(bg.greenComponent) + 0.0722 * linear(bg.blueComponent)
            if luma > 0.45 { id = "daybreak" }
        }
        return all.first(where: { $0.id == id }) ?? all[0]
    }

    static var saved: NotchPalette { resolve(StudioStore.shared.workspace["settings"] as? [String:Any]) }
    static var current = saved
}

/// A shallow inset for the main row. The upper edge sweeps around the
/// camera, leaving the two wings free for native drop targets.
final class NotchDeckView: NSView {
    var cameraWidth: CGFloat = 0 { didSet { if cameraWidth != oldValue { needsDisplay = true } } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var leftSpace: CGFloat = 0 { didSet { if leftSpace != oldValue { needsDisplay = true } } }
    var rightSpace: CGFloat = 0 { didSet { if rightSpace != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        let color = NotchPalette.current.rim
        // Concentric shell -> deck inset: 6pt inside the flat inner wall on both
        // attached notch (14pt ear + 6pt = 20pt) and floating pill (0pt ear + 6pt = 6pt).
        let inset: CGFloat = cameraWidth > 0 ? 20 : 6
        let trayRect = NSRect(x: inset, y: 6, width: max(0, bounds.width - inset * 2), height: 42)
        let tray = NSBezierPath(roundedRect: trayRect, xRadius: NotchPopoverStyle.containerRadius, yRadius: NotchPopoverStyle.containerRadius)
        NSColor(srgbRed: 0.022, green: 0.024, blue: 0.045, alpha: 0.88).setFill()
        tray.fill()
        NSColor(white: 1.0, alpha: 0.07).setStroke()
        tray.lineWidth = 0.5
        tray.stroke()
        guard cameraWidth > 0 else { return }

        // Nested sweeps in the unused space alongside the camera. Shorten
        // each independently as file chips and other live controls grow.
        for (direction, space) in [(CGFloat(-1), leftSpace), (CGFloat(1), rightSpace)] {
            let span = min(138, space)
            guard span >= 26 else { continue }
            let origin = bounds.midX + direction * (cameraWidth / 2 + 4)
            let count = Int(span / 8)
            func point(_ distance: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: origin + direction * distance, y: y)
            }
            for i in 0..<count {
                let t = CGFloat(i) / CGFloat(count)
                let offset = span * t
                let path = NSBezierPath()
                path.move(to: point(offset, bounds.maxY))
                path.curve(to: point(-12 + offset * 0.6, 51),
                           controlPoint1: point(offset, 54),
                           controlPoint2: point(offset * 0.8, 51))
                color.withAlphaComponent(0.85 * (1 - t)).setStroke()
                path.lineWidth = 1.8 - t
                path.stroke()
            }
        }
    }
}
