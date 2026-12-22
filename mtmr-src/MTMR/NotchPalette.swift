import AppKit

/// Only the names of bundled palettes cross the editor bridge. The physical
/// Touch Bar keeps its own button colours, including user-defined overrides.
struct NotchPalette: Decodable {
    let id: String
    let rim: NSColor
    let wing: NSColor
    let end: NSColor

    private enum CodingKeys: CodingKey { case id, rim, wing, end }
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
        wing = try color(.wing)
        end = try color(.end)
    }

    private init() {
        id = "tide"
        rim = .systemMint
        wing = .systemTeal
        end = .systemIndigo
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
        let inset: CGFloat = cameraWidth > 0 ? 20 : 8
        let tray = NSBezierPath(roundedRect: NSRect(x: inset, y: 6, width: bounds.width - inset * 2, height: 42), xRadius: 14, yRadius: 14)
        NSColor(srgbRed: 0.022, green: 0.024, blue: 0.045, alpha: 0.88).setFill()
        tray.fill()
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
