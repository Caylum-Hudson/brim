import Cocoa

/// Draws one widget in the notch, from its readout. Works out its own width so
/// the layout never has to guess, and gives up detail before it gives up legibility.
enum NotchTile {
    static var height: CGFloat { NotchGlass.isOn ? NotchGlass.unit : 58 }
    static let miniHeight: CGFloat = 27
    static var gap: CGFloat { NotchGlass.isOn ? NotchGlass.gap : 5 }
    static var radius: CGFloat { NotchGlass.isOn ? NotchGlass.radius : 15 }
    static let miniRadius: CGFloat = 10
    static let dialSize: CGFloat = 50

    struct State {
        /// How much of the light under the pointer and of the press there is, 0 to 1.
        var hover: CGFloat = 0
        var press: CGFloat = 0
        var selected = false
        var hovered: Bool {
            get { hover > 0 }
            set { hover = newValue ? 1 : 0 }
        }

        init(hover: CGFloat, press: CGFloat, selected: Bool = false) {
            (self.hover, self.press, self.selected) = (hover, press, selected)
        }

        init(hovered: Bool = false, pressed: Bool = false, selected: Bool = false) {
            self.init(hover: hovered ? 1 : 0, press: pressed ? 1 : 0, selected: selected)
        }

        /// The strength of the light over a tile, from what it is under the pointer and held.
        func light(_ under: CGFloat, _ held: CGFloat) -> CGFloat {
            let lit = under * hover
            return lit + (held - lit) * press
        }
    }

    /// `ideal` shows everything; `minimum` is the least that still reads well.
    struct Size: Equatable {
        var ideal: CGFloat
        var minimum: CGFloat
        var isMini = false
        /// Keeps sharing with the tile after it, whatever the one before has become.
        var startsPair = false
        /// The narrower widths a Liquid Glass module can fall back to, widest first.
        var steps: [Step] = []

        /// Among all the widgets, the step with the lowest rank is taken first.
        struct Step: Equatable {
            var width: CGFloat
            var rank: Int
        }
    }

    /// Tiles are laid out from the top down. Views that count from the bottom draw through this.
    static func flipped(in bounds: NSRect, _ draw: () -> Void) {
        guard let current = NSGraphicsContext.current else { return }
        guard !current.isFlipped else { return draw() }
        let context = current.cgContext
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }

    // MARK: Fonts

    static func valueFont(_ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }
    static let nameFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    static let titleFont = NSFont.systemFont(ofSize: 13.5, weight: .semibold)

    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The number inside a dial gets smaller as it gets longer.
    static func dialFont(_ value: String) -> NSFont {
        valueFont(value.count > 4 ? 12 : value.count > 2 ? 14 : 18)
    }

    // MARK: Measuring

    static func size(of readout: NotchReadout, look: NotchLook) -> Size {
        if look == .glass { return NotchGlass.size(of: readout) }
        let blocks = look == .blocks
        let pad: CGFloat = blocks ? 10 : 6
        switch readout.kind {
        case let .media(title, artist, _, _, _):
            guard !title.isEmpty else { return size(ofAction: readout) }
            let words = min(110, max(72, width(title, titleFont), width(artist, nameFont)))
            return Size(ideal: 50 + 11 + words + pad + 4, minimum: 50 + 11 + 78 + pad + 4)
        case let .gauge(value, _):
            if !blocks { return Size(ideal: dialSize + 6, minimum: dialSize + 6) }
            let number = width(value, blockValueFont(value)) + pad * 2
            let named = max(number, 34 + width(readout.name, nameFont))
            return Size(ideal: min(96, max(50, named)), minimum: max(48, number))
        case let .gauges(list):
            let each: CGFloat = blocks ? 44 : dialSize + 5
            let total = CGFloat(max(1, list.count)) * each + (blocks ? 12 : 1)
            return Size(ideal: total, minimum: total)
        case let .value(value):
            let number = width(value, blockValueFont(value)) + pad * 2
            let named = 34 + width(readout.name, nameFont)
            return Size(ideal: min(128, max(50, number, named)), minimum: min(96, max(46, number)))
        case let .rows(rows):
            // Speeds change every second; hold the width steady for typical values.
            let words = rows.map { width($0.text, valueFont(12.5)) }.max() ?? 0
            let total = 14 + 5 + max(62, words) + pad * 2
            return Size(ideal: total, minimum: total)
        case .toggle:
            return size(ofAction: readout)
        case let .files(count, thumbnails):
            let stack = thumbnails.isEmpty ? 26 : 28 + CGFloat(thumbnails.count - 1) * 14 + 8
            let number = width("\(count)", valueFont(20))
            if count == 0 { return Size(ideal: 74, minimum: 56) }
            return Size(ideal: stack + 8 + number + pad * 2, minimum: 28 + 8 + number + pad * 2)
        case .action:
            return size(ofAction: readout)
        }
    }

    /// Buttons with nothing to report take half the height, so two share one place.
    private static func size(ofAction readout: NotchReadout) -> Size {
        let label = readout.name.isEmpty ? 0 : width(readout.name, nameFont) + 5
        return Size(ideal: min(118, 15 + label + 18), minimum: min(78, 15 + label + 14), isMini: true)
    }

    private static func blockValueFont(_ value: String) -> NSFont {
        valueFont(value.count > 9 ? 13 : value.count > 6 ? 15.5 : 19)
    }

    // MARK: Drawing

    static func draw(_ readout: NotchReadout, in rect: NSRect, look: NotchLook, state: State) {
        // Liquid Glass shows the readout in a module behind the view, so the view draws nothing.
        guard look != .glass, rect.width > 4, rect.height > 4 else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let isMini = rect.height < 44
        let radius = min(isMini ? miniRadius : self.radius, rect.height / 2)
        let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        let tint = NotchPieceColors.color(readout.tint)
        var ink = Ink(tint: tint, text: NotchPieceColors.text, secondary: NotchPieceColors.secondaryText, track: NotchPieceColors.track)

        if look == .blocks {
            fillBlock(shape, readout: readout, tint: tint, isMini: isMini, state: state)
            ink = blockInk(readout, tint: tint, isMini: isMini)
        } else {
            if let fill = readout.fill, isMini {
                fill.setFill()
                shape.fill()
                ink = blockInk(readout, tint: tint, isMini: isMini)
            } else if isMini {
                NSColor(white: 1, alpha: 0.09).setFill()
                shape.fill()
            }
            if case .toggle(true) = readout.kind {
                tint.setFill()
                shape.fill()
                ink = .dark
            }
            if state.light(0.11, 0.20) > 0 {
                (ink.isDark ? NSColor.black : NSColor.white).withAlphaComponent(state.light(0.11, 0.20)).setFill()
                shape.fill()
            }
        }

        let previousClip = NSGraphicsContext.current?.cgContext
        previousClip?.saveGState()
        shape.addClip()
        if isMini { drawMini(readout, in: rect, ink: ink) } else { drawFull(readout, in: rect, look: look, ink: ink) }
        previousClip?.restoreGState()

        if state.selected {
            NotchPalette.current.rim.setStroke()
            shape.lineWidth = 2
            shape.stroke()
        }
    }

    struct Ink {
        var tint: NSColor
        var text: NSColor
        var secondary: NSColor
        var track: NSColor
        var isDark = false

        static let dark = Ink(tint: NotchPieceColors.ink, text: NotchPieceColors.ink,
                              secondary: NotchPieceColors.ink.withAlphaComponent(0.78),
                              track: NSColor(white: 0, alpha: 0.18), isDark: true)
    }

    private static func blockInk(_ readout: NotchReadout, tint: NSColor, isMini: Bool) -> Ink {
        if let fill = readout.fill {
            return isLight(fill) ? .dark : Ink(tint: .white, text: .white, secondary: NSColor(white: 1, alpha: 0.78), track: NSColor(white: 1, alpha: 0.28))
        }
        switch readout.kind {
        case .media(let title, _, _, _, _) where !title.isEmpty:
            return Ink(tint: .white, text: .white, secondary: NSColor(srgbRed: 1, green: 0.87, blue: 0.93, alpha: 0.95), track: NSColor(white: 1, alpha: 0.30))
        case .action, .toggle(false), .media:
            return Ink(tint: tint, text: NotchPieceColors.text, secondary: NotchPieceColors.secondaryText, track: NotchPieceColors.track)
        default:
            return .dark
        }
    }

    /// Live information is a solid block of color. A plain button is only tinted,
    /// so the numbers stay the brightest thing in the notch.
    private static func fillBlock(_ shape: NSBezierPath, readout: NotchReadout, tint: NSColor, isMini: Bool, state: State) {
        if let fill = readout.fill {
            fill.setFill()
            shape.fill()
        } else {
            switch readout.kind {
            case .media(let title, _, _, _, _) where !title.isEmpty:
                let start = NSColor(srgbRed: 0.76, green: 0.29, blue: 0.51, alpha: 1)
                let end = NSColor(srgbRed: 0.42, green: 0.23, blue: 0.63, alpha: 1)
                NSGradient(starting: start, ending: end)?.draw(in: shape, angle: 0)
            case .action, .toggle(false), .media:
                tint.withAlphaComponent(0.20).setFill()
                shape.fill()
            default:
                tint.setFill()
                shape.fill()
            }
        }
        if state.light(0.16, 0.30) > 0 {
            NSColor.white.withAlphaComponent(state.light(0.16, 0.30)).setFill()
            shape.fill()
        }
    }

    static func isLight(_ color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        let luma = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return luma * rgb.alphaComponent > 0.45
    }

    // MARK: Pieces of a tile

    private static func drawMini(_ readout: NotchReadout, in rect: NSRect, ink: Ink) {
        let hasLogo = !readout.symbol.isEmpty || readout.image != nil
        var label = readout.name
        switch readout.kind {
        case let .value(value), let .gauge(value, _): label = value
        default: break
        }
        let logo: CGFloat = !hasLogo ? 0 : label.isEmpty ? 18 : 15
        let gap: CGFloat = hasLogo && !label.isEmpty ? 5 : 0
        let room = rect.width - logo - gap - 10
        let words = min(room, width(label, nameFont) + 1)
        let start = rect.minX + max(5, (rect.width - logo - gap - max(0, words)) / 2)
        drawLogo(readout, in: NSRect(x: start, y: rect.midY - logo / 2, width: logo, height: logo), color: ink.tint)
        if words > 8 {
            text(label, nameFont, ink.text, in: NSRect(x: start + logo + gap, y: rect.midY - 7, width: words, height: 14))
        }
    }

    private static func drawFull(_ readout: NotchReadout, in rect: NSRect, look: NotchLook, ink: Ink) {
        let blocks = look == .blocks
        switch readout.kind {
        case let .media(title, artist, artwork, progress, isPlaying):
            guard !title.isEmpty else { return drawStacked(readout, in: rect, ink: ink) }
            let side: CGFloat = blocks ? 44 : 50
            let art = NSRect(x: rect.minX + (blocks ? 7 : 4), y: rect.midY - side / 2, width: side, height: side)
            drawArtwork(artwork, in: art, radius: blocks ? 9 : 12, ink: ink)
            let x = art.maxX + (blocks ? 9 : 11)
            let room = rect.maxX - x - (blocks ? 10 : 6)
            text(title, titleFont, ink.text, in: NSRect(x: x, y: rect.minY + 9, width: room, height: 17))
            text(artist.isEmpty ? (isPlaying ? "Playing" : "Paused") : artist, nameFont, ink.secondary,
                 in: NSRect(x: x, y: rect.minY + 27, width: room, height: 14))
            level(progress ?? 0, in: NSRect(x: x, y: rect.maxY - 13, width: room, height: 4), color: ink.tint, track: ink.track)
        case let .gauge(value, progress):
            if blocks { drawNumber(readout, value: value, progress: progress, in: rect, ink: ink) } else {
                drawDial(symbol: readout.symbol, value: value, progress: progress, ink: ink,
                         in: NSRect(x: rect.midX - dialSize / 2, y: rect.midY - dialSize / 2, width: dialSize, height: dialSize))
            }
        case let .gauges(list):
            let inset: CGFloat = blocks ? 6 : 0
            let each = (rect.width - inset * 2) / CGFloat(max(1, list.count))
            for (index, gauge) in list.enumerated() {
                let cell = NSRect(x: rect.minX + inset + CGFloat(index) * each, y: rect.minY, width: each, height: rect.height)
                if blocks {
                    logo(gauge.symbol, in: NSRect(x: cell.midX - 7, y: cell.minY + 6, width: 14, height: 14), color: ink.tint)
                    text(gauge.value, valueFont(gauge.value.count > 2 ? 14 : 17), ink.text,
                         in: NSRect(x: cell.minX, y: cell.minY + 23, width: cell.width, height: 21), align: .center)
                    level(gauge.progress, in: NSRect(x: cell.minX + 5, y: cell.maxY - 9, width: cell.width - 10, height: 4), color: ink.tint, track: ink.track)
                } else {
                    var dial = ink
                    dial.tint = NotchPieceColors.color([.sky, .violet, .accent, .coral][index % 4])
                    drawDial(symbol: gauge.symbol, value: gauge.value, progress: gauge.progress, ink: dial,
                             in: NSRect(x: cell.midX - dialSize / 2, y: cell.midY - dialSize / 2, width: dialSize, height: dialSize))
                }
            }
        case let .value(value):
            drawNumber(readout, value: value, progress: nil, in: rect, ink: ink)
        case let .rows(rows):
            let x = rect.minX + (blocks ? 10 : 6)
            for (index, row) in rows.prefix(2).enumerated() {
                let y = rect.minY + (index == 0 ? 10 : 31)
                logo(row.symbol, in: NSRect(x: x, y: y + 2, width: 13, height: 13), color: ink.tint)
                text(row.text, valueFont(12.5), ink.text, in: NSRect(x: x + 19, y: y, width: rect.maxX - x - 22, height: 17))
            }
        case let .files(count, thumbnails):
            drawFiles(readout, count: count, thumbnails: thumbnails, in: rect, ink: ink, blocks: blocks)
        case .toggle, .action:
            drawStacked(readout, in: rect, ink: ink)
        }
    }

    /// Logo over a name, for a plain button that has the whole height to itself.
    private static func drawStacked(_ readout: NotchReadout, in rect: NSRect, ink: Ink) {
        guard !readout.name.isEmpty else {
            drawLogo(readout, in: NSRect(x: rect.midX - 11, y: rect.midY - 11, width: 22, height: 22), color: ink.tint)
            return
        }
        let hasLogo = !readout.symbol.isEmpty || readout.image != nil
        if hasLogo { drawLogo(readout, in: NSRect(x: rect.midX - 11, y: rect.minY + 9, width: 22, height: 22), color: ink.tint) }
        text(readout.name, nameFont, ink.text,
             in: NSRect(x: rect.minX + 4, y: hasLogo ? rect.maxY - 21 : rect.midY - 7, width: rect.width - 8, height: 14), align: .center)
    }

    /// Small logo and name on top, the number underneath, and a level if it has one.
    private static func drawNumber(_ readout: NotchReadout, value: String, progress: Double?, in rect: NSRect, ink: Ink) {
        let x = rect.minX + 10
        let room = rect.width - 16
        let showsName = !readout.name.isEmpty && room >= 17 + width(readout.name, nameFont)
        let side: CGFloat = showsName ? 13 : 16
        drawLogo(readout, in: NSRect(x: x, y: rect.minY + (showsName ? 9 : 7), width: side, height: side), color: ink.tint)
        if showsName { text(readout.name, nameFont, ink.secondary, in: NSRect(x: x + 17, y: rect.minY + 8.5, width: room - 17, height: 14)) }
        var font = blockValueFont(value)
        while width(value, font) > room, font.pointSize > 11 { font = valueFont(font.pointSize - 1) }
        let line = font.ascender - font.descender
        let center = progress == nil ? rect.minY + 39 : rect.minY + 34.5
        text(value, font, ink.text, in: NSRect(x: x, y: center - line / 2, width: room, height: ceil(line)))
        if let progress {
            level(progress, in: NSRect(x: x, y: rect.maxY - 9, width: rect.width - 20, height: 4), color: ink.tint, track: ink.track)
        }
    }

    static func drawDial(symbol: String, value: String, progress: Double, ink: Ink, in rect: NSRect, lineWidth: CGFloat = 4.5) {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius = rect.width / 2 - 3
        let flipped = NSGraphicsContext.current?.isFlipped ?? true
        // 0.78 of a circle, open at the bottom where the logo sits.
        func arc(_ fraction: Double) -> NSBezierPath {
            let path = NSBezierPath()
            let start: CGFloat = flipped ? 130 : -130
            let sweep = CGFloat(fraction) * 280
            path.appendArc(withCenter: center, radius: radius, startAngle: start,
                           endAngle: flipped ? start + sweep : start - sweep, clockwise: !flipped)
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            return path
        }
        ink.track.setStroke()
        arc(1).stroke()
        let amount = min(1, max(0, progress.isFinite ? progress : 0))
        if amount > 0.004 {
            ink.tint.setStroke()
            arc(amount).stroke()
        }
        var font = dialFont(value)
        while width(value, font) > radius * 2 - 9, font.pointSize > 9 { font = valueFont(font.pointSize - 1) }
        let line = ceil(font.ascender - font.descender)
        text(value, font, ink.text, in: NSRect(x: rect.minX, y: center.y - line / 2 + (flipped ? -1 : 1), width: rect.width, height: line), align: .center)
        let logoY = flipped ? rect.maxY - 13 : rect.minY - 1
        logo(symbol, in: NSRect(x: rect.midX - 7, y: logoY, width: 14, height: 14), color: ink.tint)
    }

    private static func drawFiles(_ readout: NotchReadout, count: Int, thumbnails: [NSImage], in rect: NSRect, ink: Ink, blocks: Bool) {
        let pad: CGFloat = blocks ? 10 : 6
        guard count > 0 else {
            drawLogo(readout, in: NSRect(x: rect.midX - 11, y: rect.minY + 9, width: 22, height: 22), color: ink.tint)
            text(rect.width > 66 ? "Drop files" : "Shelf", nameFont, ink.text,
                 in: NSRect(x: rect.minX + 3, y: rect.maxY - 21, width: rect.width - 6, height: 14), align: .center)
            return
        }
        let number = width("\(count)", valueFont(20))
        let room = rect.width - pad * 2 - number - 8
        let shown = max(1, min(thumbnails.count, Int((room - 28) / 14) + 1))
        let list = Array(thumbnails.suffix(shown))
        for (index, image) in list.enumerated() {
            let angle = list.count == 1 ? 0 : [-9.0, 0, 8][min(2, index + (3 - min(3, list.count)))]
            let frame = NSRect(x: rect.minX + pad + CGFloat(index) * 14, y: rect.midY - 18, width: 30, height: 36)
            drawSheet(image, in: frame, degrees: angle)
        }
        text("\(count)", valueFont(20), ink.text,
             in: NSRect(x: rect.maxX - pad - number, y: rect.midY - 12, width: number + 1, height: 24))
    }

    /// A file as a little sheet of paper, or its picture if it has one.
    static func drawSheet(_ image: NSImage, in frame: NSRect, degrees: Double) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        defer { context.restoreGraphicsState() }
        let turn = NSAffineTransform()
        turn.translateX(by: frame.midX, yBy: frame.midY)
        turn.rotate(byDegrees: CGFloat(degrees))
        turn.translateX(by: -frame.midX, yBy: -frame.midY)
        turn.concat()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.45)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(frame.width / size.width, frame.height / size.height)
        let fitted = NSRect(x: frame.midX - size.width * scale / 2, y: frame.midY - size.height * scale / 2,
                            width: size.width * scale, height: size.height * scale)
        // On glass nothing on the bar casts a shadow.
        if !NotchGlass.isOn { shadow.set() }
        context.imageInterpolation = .high
        image.draw(in: fitted, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    static func drawArtwork(_ artwork: NSImage?, in rect: NSRect, radius: CGFloat, ink: Ink) {
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        shape.addClip()
        if let artwork, artwork.size.width > 0, artwork.size.height > 0 {
            context.imageInterpolation = .high
            let scale = max(rect.width / artwork.size.width, rect.height / artwork.size.height)
            let size = NSSize(width: artwork.size.width * scale, height: artwork.size.height * scale)
            artwork.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            NSGradient(starting: NSColor(srgbRed: 0.95, green: 0.50, blue: 0.62, alpha: 1),
                       ending: NSColor(srgbRed: 0.42, green: 0.27, blue: 0.68, alpha: 1))?.draw(in: rect, angle: 60)
            let side = rect.width * 0.5
            logo("music.note", in: NSRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side), color: .white)
        }
        context.restoreGraphicsState()
        NSColor(white: 1, alpha: 0.16).setStroke()
        shape.lineWidth = 0.5
        shape.stroke()
    }

    static func level(_ progress: Double, in rect: NSRect, color: NSColor, track: NSColor) {
        track.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        let amount = min(1, max(0, progress.isFinite ? progress : 0))
        guard amount > 0 else { return }
        color.setFill()
        let filled = NSRect(x: rect.minX, y: rect.minY, width: max(rect.height, rect.width * CGFloat(amount)), height: rect.height)
        NSBezierPath(roundedRect: filled, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
    }

    static func text(_ string: String, _ font: NSFont, _ color: NSColor, in rect: NSRect, align: NSTextAlignment = .left) {
        guard rect.width > 0 else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = align
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            .draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // MARK: Logos

    static func drawLogo(_ readout: NotchReadout, in rect: NSRect, color: NSColor) {
        if let image = readout.image {
            guard rect.width > 0, image.size.width > 0, image.size.height > 0 else { return }
            let scale = min(rect.width / image.size.width, rect.height / image.size.height)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            let frame = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
            if image.isTemplate {
                tinted(image, color: color, size: size).draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        } else if !readout.symbol.isEmpty {
            logo(readout.symbol, in: rect, color: color)
        }
    }

    private static let cache = NSCache<NSString, NSImage>()

    /// A solid two-tone symbol, sized to fill the box it is given.
    static func logo(_ name: String, in rect: NSRect, color: NSColor) {
        guard rect.width > 0 else { return }
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let key = "\(name)|\(Int(rect.width * 4))|\(rgb.redComponent),\(rgb.greenComponent),\(rgb.blueComponent),\(rgb.alphaComponent)" as NSString
        let image: NSImage
        if let cached = cache.object(forKey: key) { image = cached } else {
            let configuration = NSImage.SymbolConfiguration(pointSize: rect.width, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color, color.withAlphaComponent(color.alphaComponent * 0.68), color.withAlphaComponent(color.alphaComponent * 0.5)]))
            let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NotchGlass.privateSymbols?.image(forResource: name)
            guard let made = base?.withSymbolConfiguration(configuration) else { return }
            cache.setObject(made, forKey: key)
            image = made
        }
        let scale = min(rect.width * 1.18 / image.size.width, rect.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private static func tinted(_ image: NSImage, color: NSColor, size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}

// MARK: - Layout

/// Places tiles left to right and shares the room between the three pieces.
/// Pure geometry, so the checks can exercise it without a window.
enum NotchPieceLayout {
    static var padding: CGFloat { NotchGlass.isOn ? 6 : 5 }
    static var height: CGFloat { NotchTile.height + padding * 2 }
    /// Glass has larger buttons at the end of its tray.
    static var trayHeight: CGFloat { NotchGlass.isOn ? 112 : 96 }
    /// Attached, the pieces sit close under the camera. As a floating pill they are rounder and hang lower.
    static func radius(attached: Bool) -> CGFloat { attached ? 21 : 29 }
    /// In glass the pieces cannot be seen, so this is what keeps the sections apart.
    static var pieceGap: CGFloat { NotchGlass.isOn ? NotchGlass.sectionGap - padding * 2 : 8 }
    static func topGap(attached: Bool) -> CGFloat { attached ? 6 : 18 }
    static let sideMargin: CGFloat = 26
    /// Room under the pieces for their shadow and the name label.
    static let bottomMargin: CGFloat = 44

    /// Two half-height tiles that sit next to each other share one column.
    static func columns(_ sizes: [NotchTile.Size]) -> [[Int]] {
        var columns: [[Int]] = []
        for index in sizes.indices {
            if sizes[index].isMini, let last = columns.last, last.count == 1, sizes[last[0]].isMini,
               sizes[last[0]].startsPair || !sizes[index].startsPair {
                columns[columns.count - 1].append(index)
            } else {
                columns.append([index])
            }
        }
        return columns
    }

    /// The widgets to mark as keeping a whole place, so that exactly `pairs` share one. `rows` names
    /// each piece's widgets in order. The same rule as `standAlone` in notchColumns.js, and both are
    /// checked against notchColumns.cases.json.
    static func standAlone(_ rows: [[String]], pairs: [[String]], isShort: (String) -> Bool) -> [String] {
        var marked: [String] = []
        for row in rows {
            // Whether the column to the right begins with a widget that would pair.
            var open = false
            var index = row.count - 1
            while index >= 0 {
                if index > 0, pairs.contains([row[index - 1], row[index]]) {
                    open = true
                    index -= 2
                    continue
                }
                if open, isShort(row[index]) {
                    marked.append(row[index])
                    open = false
                } else {
                    open = isShort(row[index])
                }
                index -= 1
            }
        }
        return marked
    }

    /// Where a widget can be put: before `before` in a piece, sharing a place with `partner`, and
    /// with `out`, who had the top of that pair, moving on past it.
    typealias Spot = (zone: Int, before: String?, partner: String?, out: String?)

    /// The names in each piece, and the pairs to keep, once `name` is at `spot`, or gone when
    /// there is no spot. A pair it does not join is never touched.
    static func arrange(_ rows: [[String]], carrying name: String, to spot: Spot?, keeping pairs: [[String]]) -> (rows: [[String]], pairs: [[String]]) {
        var rows = rows.map { $0.filter { $0 != name } }
        var kept = pairs.filter { pair in !pair.contains(name) && !pair.contains { $0 == spot?.partner } }
        guard let spot else { return (rows, kept) }
        if let out = spot.out, let partner = spot.partner, rows[spot.zone].contains(out), rows[spot.zone].contains(partner) {
            rows[spot.zone].removeAll { $0 == out }
            rows[spot.zone].insert(out, at: rows[spot.zone].firstIndex(of: partner)! + 1)
        }
        rows[spot.zone].insert(name, at: spot.before.flatMap(rows[spot.zone].firstIndex) ?? rows[spot.zone].count)
        if let partner = spot.partner { kept.append(spot.before == partner ? [name, partner] : [partner, name]) }
        return (rows, kept)
    }

    static func width(_ sizes: [NotchTile.Size], shrink: CGFloat) -> CGFloat {
        let list = columns(sizes)
        guard !list.isEmpty else { return 0 }
        return list.reduce(0) { $0 + columnWidth($1, sizes, shrink) } + NotchTile.gap * CGFloat(list.count - 1)
    }

    private static func columnWidth(_ column: [Int], _ sizes: [NotchTile.Size], _ shrink: CGFloat) -> CGFloat {
        column.map { round(sizes[$0].ideal - (sizes[$0].ideal - sizes[$0].minimum) * shrink) }.max() ?? 0
    }

    /// Frames run left to right with the origin at the bottom, one per size.
    static func frames(_ sizes: [NotchTile.Size], shrink: CGFloat) -> [NSRect] {
        var frames = Array(repeating: NSRect.zero, count: sizes.count)
        var x: CGFloat = 0
        for column in columns(sizes) {
            let width = columnWidth(column, sizes, shrink)
            if column.count == 2 {
                frames[column[0]] = NSRect(x: x, y: NotchTile.height - NotchTile.miniHeight, width: width, height: NotchTile.miniHeight)
                frames[column[1]] = NSRect(x: x, y: 0, width: width, height: NotchTile.miniHeight)
            } else {
                frames[column[0]] = NSRect(x: x, y: 0, width: width, height: NotchTile.height)
            }
            x += width + NotchTile.gap
        }
        return frames
    }

    struct Fit: Equatable {
        /// Visible width inside each piece's padding.
        var widths: [CGFloat]
        var shrink: CGFloat
    }

    /// Liquid Glass has no widths in between: capsules become circles one at a time, the least
    /// important first and from the right, until the row fits.
    static func collapse(_ groups: [[NotchTile.Size]], available: CGFloat, emptyWidth: CGFloat = 0) -> [[NotchTile.Size]] {
        var groups = groups
        while true {
            let widths = groups.map { max(emptyWidth, width($0, shrink: 0)) }
            if widths.reduce(0, +) + chrome(widths) <= available { break }
            var next: (zone: Int, index: Int, rank: Int)?
            for (zone, sizes) in groups.enumerated() {
                for (index, size) in sizes.enumerated() {
                    if let step = size.steps.first, step.rank <= next?.rank ?? .max { next = (zone, index, step.rank) }
                }
            }
            guard let next else { break }
            groups[next.zone][next.index].ideal = groups[next.zone][next.index].steps.removeFirst().width
        }
        // What is left does not shrink; a section that is still too wide scrolls.
        return groups.map { $0.map { var size = $0; size.minimum = size.ideal; return size } }
    }

    private static func chrome(_ widths: [CGFloat]) -> CGFloat {
        let shown = widths.filter { $0 > 0 }.count
        return CGFloat(shown) * padding * 2 + CGFloat(max(0, shown - 1)) * pieceGap
    }

    /// Tiles give up spare width together first. If that is not enough, the widest
    /// pieces are capped and scroll sideways.
    static func fit(_ groups: [[NotchTile.Size]], available: CGFloat, emptyWidth: CGFloat = 0) -> Fit {
        let ideal = groups.map { max(emptyWidth, width($0, shrink: 0)) }
        let room = max(60, available - chrome(ideal))
        if ideal.reduce(0, +) <= room { return Fit(widths: ideal, shrink: 0) }
        let least = groups.map { max(emptyWidth, width($0, shrink: 1)) }
        let spare = ideal.reduce(0, +) - least.reduce(0, +)
        if spare > 0, least.reduce(0, +) <= room {
            let shrink = min(1, (ideal.reduce(0, +) - room) / spare)
            var widths = groups.map { max(emptyWidth, width($0, shrink: shrink)) }
            // Rounding can leave a point or two over; take it from the widest piece's padding.
            if widths.reduce(0, +) > room + 3 { widths = least }
            return Fit(widths: widths, shrink: widths == least ? 1 : shrink)
        }
        var low: CGFloat = 0, high = least.max() ?? 0
        for _ in 0..<24 {
            let cap = (low + high) / 2
            if least.reduce(0, { $0 + min($1, cap) }) > room { high = cap } else { low = cap }
        }
        return Fit(widths: least.map { floor(min($0, low)) }, shrink: 1)
    }
}
