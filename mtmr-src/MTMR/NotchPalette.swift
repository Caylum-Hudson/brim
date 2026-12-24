import AppKit

/// Only the names of bundled palettes cross the editor bridge. The physical
/// Touch Bar keeps its own button colours, including user-defined overrides.
struct NotchPalette: Decodable {
    let id: String
    let rim: NSColor
    let wing: NSColor
    let end: NSColor

    private enum CodingKeys: CodingKey { case id, rim, wing, end, nativeWing, nativeWingEnd }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        func color(_ key: CodingKeys) throws -> NSColor {
            guard let color = try values.decode(String.self, forKey: key).studioColor else {
                throw DecodingError.dataCorruptedError(forKey: key, in: values, debugDescription: "Invalid palette colour")
            }
            return color
        }
        rim = try color(.rim)
        let decodedWing = try color(.wing)
        let decodedEnd = try color(.end)
        let refined = Self.refinedWingColors(for: id, fallbackWing: decodedWing, fallbackEnd: decodedEnd)
        let decodedNativeWing = try values.decodeIfPresent(String.self, forKey: .nativeWing)?.studioColor
        let decodedNativeWingEnd = try values.decodeIfPresent(String.self, forKey: .nativeWingEnd)?.studioColor
        wing = decodedNativeWing ?? refined.wing
        end = decodedNativeWingEnd ?? refined.end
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
        rim = .systemMint
        let refined = Self.refinedWingColors(for: "tide", fallbackWing: .systemTeal, fallbackEnd: .systemIndigo)
        wing = refined.wing
        end = refined.end
    }

    static let all: [NotchPalette] = {
        guard let path = Bundle.main.url(forResource: "palettes", withExtension: "json"),
              let data = try? Data(contentsOf: path),
              let colors = try? JSONDecoder().decode([NotchPalette].self, from: data), !colors.isEmpty else {
            return [NotchPalette()]
        }
        return colors
    }()

    // Older workspaces only store hex colours. Match the editor on startup,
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

        // Restrained symmetric contour ribbons alongside the camera housing.
        // Shared density across left and right wings prevents lopsided weight when
        // one wing holds more items, and a soft edge mask fades curves cleanly
        // to 0% approaching the camera seam.
        let symmetricSpace = min(leftSpace, rightSpace)
        let span = min(132, symmetricSpace)
        guard span >= 28 else { return }
        let count = min(6, max(1, Int(span / 22)))

        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let bandY: CGFloat = 48
        let bandHeight = max(0, bounds.maxY - bandY)
        guard bandHeight > 4 else { return }

        for direction in [CGFloat(-1), CGFloat(1)] {
            let origin = bounds.midX + direction * (cameraWidth / 2 + 12)
            func point(_ distance: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: origin + direction * distance, y: y)
            }

            let minX = min(origin, origin + direction * span)
            let maskRect = NSRect(x: minX, y: bandY, width: span, height: bandHeight)

            cg.saveGState()
            cg.beginTransparencyLayer(in: maskRect, auxiliaryInfo: nil)

            for i in 0..<count {
                let t = count > 1 ? CGFloat(i) / CGFloat(count - 1) : 0
                let offset = 16 + (span - 16) * (CGFloat(i + 1) / CGFloat(count))
                let path = NSBezierPath()
                path.move(to: point(offset, bounds.maxY - 1))
                path.curve(
                    to: point(max(6, offset * 0.58), 50),
                    controlPoint1: point(offset, 55),
                    controlPoint2: point(offset * 0.78, 50)
                )
                let alpha = 0.24 * pow(1.0 - t * 0.85, 1.35)
                color.withAlphaComponent(alpha).setStroke()
                path.lineWidth = 1.0 - 0.25 * t
                path.lineCapStyle = .round
                path.stroke()
            }

            // Fade smoothly to 0% near the camera housing and at the outer edge.
            if let fade = NSGradient(colorsAndLocations:
                (NSColor.black.withAlphaComponent(0.0), 0.0),
                (NSColor.black.withAlphaComponent(1.0), 0.26),
                (NSColor.black.withAlphaComponent(0.85), 0.62),
                (NSColor.black.withAlphaComponent(0.0), 1.0)
            ) {
                cg.setBlendMode(.destinationIn)
                let angle: CGFloat = direction > 0 ? 0 : 180
                fade.draw(in: maskRect, angle: angle)
            }

            cg.endTransparencyLayer()
            cg.restoreGState()
        }
    }
}
