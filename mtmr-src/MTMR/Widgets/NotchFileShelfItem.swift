//
//  NotchFileShelfItem.swift
//  MTMR
//

import Cocoa
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

// MARK: - Smart File Utilities (Native ImageIO, PDFKit, Vision OCR, Zip)

enum NotchFileUtilities {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"]
    static let workQueue = DispatchQueue(label: "nz.caylum.brim.fileUtilities", qos: .userInitiated)

    static func isImageFile(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    static func isPDFFile(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    static func outputDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BrimShelfOutput", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Compresses an image file to clean JPEG (max 1920px long edge) and strips all EXIF/GPS/camera metadata.
    static func shrinkImageAndStripEXIF(url: URL, maxDimension: CGFloat = 1920, quality: CGFloat = 0.78) -> URL? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let baseName = url.deletingPathExtension().lastPathComponent
        let stamp = Int(Date().timeIntervalSince1970) % 10000
        let outURL = outputDirectory().appendingPathComponent("\(baseName)-clean-\(stamp).jpg")
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        // Explicitly write clean properties without EXIF, GPS, TIFF, or MakerNote dictionaries.
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyExifDictionary: kCFNull as Any,
            kCGImagePropertyGPSDictionary: kCFNull as Any,
            kCGImagePropertyIPTCDictionary: kCFNull as Any,
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outURL
    }

    /// Merges 2+ PDF files natively with PDFKit (zero third-party tools or cloud upload).
    static func mergePDFs(urls: [URL]) -> URL? {
        guard urls.count >= 2 else { return nil }
        let merged = PDFDocument()
        var pageIndex = 0
        for url in urls {
            guard let doc = PDFDocument(url: url) else { continue }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i) {
                    merged.insert(page, at: pageIndex)
                    pageIndex += 1
                }
            }
        }
        guard pageIndex > 0 else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        let outURL = outputDirectory().appendingPathComponent("Merged-\(formatter.string(from: Date())).pdf")
        return merged.write(to: outURL) ? outURL : nil
    }

    /// Zips one or more files/folders into a single archive ready to drag into Mail/Slack/Discord.
    static func zipFiles(urls: [URL]) -> URL? {
        guard !urls.isEmpty else { return nil }
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        let archiveName = urls.count == 1
            ? "\(urls[0].deletingPathExtension().lastPathComponent).zip"
            : "Brim-Archive-\(formatter.string(from: Date())).zip"
        let outURL = outputDirectory().appendingPathComponent(archiveName)
        try? fm.removeItem(at: outURL)

        func isDirectory(_ url: URL) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }

        let hasFolder = urls.contains(where: isDirectory)
        let proc = Process()
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        if urls.count == 1 && hasFolder {
            // Preserve folder hierarchy and macOS metadata cleanly without flattening.
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            proc.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", urls[0].path, outURL.path]
            do {
                try proc.run()
                proc.waitUntilExit()
                return proc.terminationStatus == 0 && fm.fileExists(atPath: outURL.path) ? outURL : nil
            } catch {
                return nil
            }
        }

        if hasFolder {
            // Stage symlinks in a temp directory so subfolders stay intact and top-level collisions are avoided.
            let staging = fm.temporaryDirectory.appendingPathComponent("BrimZip-\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: staging) }
                var usedNames = Set<String>()
                for url in urls {
                    let base = url.deletingPathExtension().lastPathComponent
                    let ext = url.pathExtension
                    var candidate = url.lastPathComponent
                    var suffix = 2
                    while usedNames.contains(candidate.lowercased()) {
                        candidate = ext.isEmpty ? "\(base)-\(suffix)" : "\(base)-\(suffix).\(ext)"
                        suffix += 1
                    }
                    usedNames.insert(candidate.lowercased())
                    try fm.createSymbolicLink(at: staging.appendingPathComponent(candidate), withDestinationURL: url)
                }
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                proc.currentDirectoryURL = staging
                proc.arguments = ["-q", "-r", outURL.path, "."]
                try proc.run()
                proc.waitUntilExit()
                return proc.terminationStatus == 0 && fm.fileExists(atPath: outURL.path) ? outURL : nil
            } catch {
                return nil
            }
        }

        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.arguments = ["-q", "-j", outURL.path] + urls.map(\.path)
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0 && fm.fileExists(atPath: outURL.path) ? outURL : nil
        } catch {
            return nil
        }
    }

    /// Runs on-device Apple Vision OCR on a CGImage and returns recognized text.
    static func recognizeText(from cgImage: CGImage, completion: @escaping (String?) -> Void) {
        workQueue.async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async {
                    completion(joined.isEmpty ? nil : joined)
                }
            } catch {
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    static func recognizeText(fromFile url: URL, completion: @escaping (String?) -> Void) {
        workQueue.async {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            recognizeText(from: cgImage, completion: completion)
        }
    }

    static func recognizeText(fromImageData data: Data, completion: @escaping (String?) -> Void) {
        workQueue.async {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            recognizeText(from: cgImage, completion: completion)
        }
    }
}

// MARK: - Shelf Model

enum NotchShelfItem {
    case file(id: UUID, url: URL, icon: NSImage, displayName: String)
    case image(id: UUID, thumbnail: NSImage, data: Data, pasteboardType: NSPasteboard.PasteboardType, displayName: String)
    case text(id: UUID, value: String, displayName: String)

    var id: UUID {
        switch self {
        case .file(let id, _, _, _): return id
        case .image(let id, _, _, _, _): return id
        case .text(let id, _, _): return id
        }
    }

    var displayName: String {
        switch self {
        case .file(_, _, _, let name): return name
        case .image(_, _, _, _, let name): return name
        case .text(_, _, let name): return name
        }
    }

    var icon: NSImage {
        switch self {
        case .file(_, _, let icon, _): return icon
        case .image(_, let thumbnail, _, _, _): return thumbnail
        case .text:
            let symbol = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: "Text")
                ?? NSImage(size: NSSize(width: 14, height: 14))
            symbol.isTemplate = true
            return symbol
        }
    }

    var tooltipText: String {
        switch self {
        case .file(_, let url, _, _):
            return "\(url.lastPathComponent)\n\(url.path)\nRight-click or middle-click to remove"
        case .image(_, _, _, _, let name):
            return "\(name)\nRight-click or middle-click to remove"
        case .text(_, let value, _):
            let preview = value.count > 160 ? String(value.prefix(160)) + "…" : value
            return "\(preview)\nRight-click or middle-click to remove"
        }
    }

    var pasteboardWriter: NSPasteboardWriting {
        switch self {
        case .file(_, let url, _, _):
            return url as NSURL
        case .image(_, _, let data, let pasteboardType, _):
            let item = NSPasteboardItem()
            item.setData(data, forType: pasteboardType)
            if pasteboardType == .png, let nsImage = NSImage(data: data), let tiff = nsImage.tiffRepresentation {
                item.setData(tiff, forType: .tiff)
            } else if pasteboardType == .tiff,
                      let nsImage = NSImage(data: data),
                      let tiff = nsImage.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) {
                item.setData(png, forType: .png)
            }
            return item
        case .text(_, let value, _):
            let item = NSPasteboardItem()
            item.setString(value, forType: .string)
            if let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                item.setString(url.absoluteString, forType: .URL)
            }
            return item
        }
    }

    func matches(_ other: NotchShelfItem) -> Bool {
        switch (self, other) {
        case (.file(_, let lhs, _, _), .file(_, let rhs, _, _)):
            return lhs.standardizedFileURL == rhs.standardizedFileURL
        case (.text(_, let lhs, _), .text(_, let rhs, _)):
            return lhs == rhs
        case (.image(_, _, let lhs, _, _), .image(_, _, let rhs, _, _)):
            return lhs == rhs
        default:
            return false
        }
    }
}

// MARK: - Symbol Tinting Helper

private func tintedShelfSymbol(_ image: NSImage, color: NSColor, pointSize: CGFloat = 13) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    if let configured = image.withSymbolConfiguration(config) {
        return configured
    }
    let size = (image.size.width > 0 && image.size.height > 0) ? image.size : NSSize(width: pointSize, height: pointSize)
    return NSImage(size: size, flipped: false) { rect in
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        color.set()
        rect.fill(using: .sourceAtop)
        return true
    }
}

// MARK: - First-Mouse Button Helper

private final class ShelfActionButton: NSButton {
    var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let pillRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6)
        let accent = NotchPalette.current.rim
        if isHighlighted {
            accent.withAlphaComponent(0.30).setFill()
            path.fill()
            accent.withAlphaComponent(0.65).setStroke()
            path.lineWidth = 0.8
            path.stroke()
        } else if isHovered {
            NSColor(white: 1.0, alpha: 0.16).setFill()
            path.fill()
            NSColor(white: 1.0, alpha: 0.24).setStroke()
            path.lineWidth = 0.75
            path.stroke()
        } else {
            NSColor(white: 1.0, alpha: 0.08).setFill()
            path.fill()
            NSColor(white: 1.0, alpha: 0.14).setStroke()
            path.lineWidth = 0.7
            path.stroke()
        }

        if let img = image {
            let iconSize: CGFloat = 13
            let rect = NSRect(
                x: (bounds.width - iconSize) / 2,
                y: (bounds.height - iconSize) / 2,
                width: iconSize,
                height: iconSize
            )
            let color: NSColor = isHighlighted
                ? accent
                : NSColor(white: 1.0, alpha: isHovered ? 0.98 : 0.78)
            let tinted = tintedShelfSymbol(img, color: color, pointSize: iconSize)
            tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }
}

// MARK: - File Drop Shelf Bar Item

final class NotchFileShelfBarItem: NSCustomTouchBarItem {
    let shelfView: NotchFileShelfView

    var itemCount: Int { shelfView.items.count }

    override init(identifier: NSTouchBarItem.Identifier) {
        shelfView = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 136, height: 30))
        super.init(identifier: identifier)
        view = shelfView
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - File Drop Shelf View

final class NotchFileShelfView: NSView, NSDraggingSource, NSPopoverDelegate {
    static let maxItems = 6
    private static let maxImageBytes = 8 * 1024 * 1024

    private static let acceptedTypes: [NSPasteboard.PasteboardType] = [.fileURL, .string, .URL, .png, .tiff]
    private static let barHeight: CGFloat = 30
    private static let chipHeight: CGFloat = 22
    private static let chipGap: CGFloat = 4
    private static let outerPaddingX: CGFloat = 5
    private static let pinButtonSize: CGFloat = 22
    private static let pinLeadingGap: CGFloat = 5
    private static let dragThreshold: CGFloat = 3

    private(set) var items: [NotchShelfItem] = [] {
        didSet {
            chipRects = []
            invalidateIntrinsicContentSize()
            needsLayout = true
            needsDisplay = true
            onItemsDidChange?(items.count)
        }
    }

    var onItemsDidChange: ((Int) -> Void)?

    private var isDragOver = false {
        didSet {
            if isDragOver != oldValue {
                needsDisplay = true
            }
        }
    }

    private var isFlashingAccent = false {
        didSet {
            if isFlashingAccent != oldValue {
                needsDisplay = true
            }
        }
    }

    private var flashWorkItem: DispatchWorkItem?
    private var trackingAreaRef: NSTrackingArea?
    private var hoveredChipIndex: Int? {
        didSet {
            if hoveredChipIndex != oldValue {
                needsDisplay = true
            }
        }
    }

    private var chipRects: [NSRect] = []
    private var pendingDragIndex: Int?
    private var pendingDragStart: NSPoint?

    private let pinButton = ShelfActionButton()
    private let recentButton = ShelfActionButton()
    private let toolsButton = ShelfActionButton()
    private var recentPopover: NSPopover?
    private let recentScanQueue = DispatchQueue(label: "nz.caylum.brim.shelfRecent", qos: .userInitiated)
    private var statusBadgeText: String?
    private var statusResetWorkItem: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes(Self.acceptedTypes)

        pinButton.title = ""
        pinButton.isBordered = false
        pinButton.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Pin clipboard to shelf")
        pinButton.toolTip = "Pin current clipboard item to shelf"
        pinButton.target = self
        pinButton.action = #selector(pinClipboardAction)
        pinButton.setAccessibilityLabel("Pin clipboard to shelf")
        addSubview(pinButton)

        recentButton.title = ""
        recentButton.isBordered = false
        recentButton.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: "Recent Screenshots and Downloads")
        recentButton.toolTip = "Recent Screenshots & Downloads — drag out, stage to shelf, copy, OCR, or trash"
        recentButton.target = self
        recentButton.action = #selector(toggleRecentPopoverAction)
        recentButton.setAccessibilityLabel("Recent Screenshots and Downloads")
        addSubview(recentButton)

        toolsButton.title = ""
        toolsButton.isBordered = false
        toolsButton.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: "Smart Drop Actions")
        toolsButton.toolTip = "Smart Actions: Shrink & Strip EXIF, Merge PDFs, Zip, or OCR Text"
        toolsButton.target = self
        toolsButton.action = #selector(openSmartActionsMenu(_:))
        toolsButton.setAccessibilityLabel("Smart Drop Actions")
        toolsButton.isHidden = true
        addSubview(toolsButton)

        setContentHuggingPriority(.required, for: .vertical)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        recentPopover?.delegate = nil
        recentPopover?.close()
        flashWorkItem?.cancel()
        flashWorkItem = nil
        statusResetWorkItem?.cancel()
        statusResetWorkItem = nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        let buttonCount: CGFloat = items.isEmpty ? 2 : 3
        let buttonsWidth = buttonCount * Self.pinButtonSize + (buttonCount - 1) * 4
        let pinReserve = Self.pinLeadingGap + buttonsWidth + Self.outerPaddingX
        if items.isEmpty {
            return NSSize(width: 96 + pinReserve, height: Self.barHeight)
        }
        let chipWidth = currentChipWidth(forCount: items.count)
        let chipsTotal = CGFloat(items.count) * chipWidth + CGFloat(max(0, items.count - 1)) * Self.chipGap
        return NSSize(width: Self.outerPaddingX + chipsTotal + pinReserve, height: Self.barHeight)
    }

    private func currentChipWidth(forCount count: Int) -> CGFloat {
        switch count {
        case 0: return 0
        case 1: return 86
        case 2: return 74
        case 3: return 62
        case 4: return 50
        default: return 34
        }
    }

    override func layout() {
        super.layout()
        let y = (bounds.height - Self.pinButtonSize) / 2
        pinButton.frame = NSRect(
            x: bounds.width - Self.outerPaddingX - Self.pinButtonSize,
            y: y,
            width: Self.pinButtonSize,
            height: Self.pinButtonSize
        )
        recentButton.frame = NSRect(
            x: pinButton.frame.minX - 4 - Self.pinButtonSize,
            y: y,
            width: Self.pinButtonSize,
            height: Self.pinButtonSize
        )
        toolsButton.isHidden = items.isEmpty
        toolsButton.frame = NSRect(
            x: recentButton.frame.minX - 4 - Self.pinButtonSize,
            y: y,
            width: Self.pinButtonSize,
            height: Self.pinButtonSize
        )
        recomputeChipRects()
    }

    private func recomputeChipRects() {
        guard !items.isEmpty else {
            chipRects = []
            return
        }
        let trailingAnchor = toolsButton.isHidden ? recentButton.frame.minX : toolsButton.frame.minX
        let available = max(0, trailingAnchor - Self.pinLeadingGap - Self.outerPaddingX)
        let gapTotal = CGFloat(max(0, items.count - 1)) * Self.chipGap
        let idealWidth = currentChipWidth(forCount: items.count)
        let fittedWidth = min(idealWidth, max(24, (available - gapTotal) / CGFloat(items.count)))
        let y = (bounds.height - Self.chipHeight) / 2

        var rects: [NSRect] = []
        var x = Self.outerPaddingX
        for _ in items {
            rects.append(NSRect(x: x, y: y, width: fittedWidth, height: Self.chipHeight))
            x += fittedWidth + Self.chipGap
        }
        chipRects = rects
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoveredChipIndex = chipIndex(at: point)
        updateToolTip(for: hoveredChipIndex)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredChipIndex = nil
        toolTip = items.isEmpty ? "Drop files, links, images, or text snippets" : nil
    }

    private func updateToolTip(for index: Int?) {
        guard let index, items.indices.contains(index) else {
            toolTip = items.isEmpty ? "Drop files, links, images, or text snippets" : nil
            return
        }
        toolTip = items[index].tooltipText
    }

    private func chipIndex(at point: NSPoint) -> Int? {
        for (index, rect) in chipRects.enumerated() where rect.contains(point) {
            return index
        }
        return nil
    }

    private func closeBadgeRect(for chipRect: NSRect) -> NSRect {
        NSRect(x: chipRect.maxX - 13, y: chipRect.midY - 6, width: 11, height: 12)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let pillRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let radius = min(9, pillRect.height / 2)
        let containerPath = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)

        if isDragOver || isFlashingAccent {
            let top = NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.28 : 0.22)
            let bottom = NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.14 : 0.10)
            NSGradient(starting: top, ending: bottom)?.draw(in: containerPath, angle: 90)
            NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.85 : 0.65).setStroke()
            containerPath.lineWidth = isDragOver ? 1.2 : 1.0
            if items.isEmpty && isDragOver {
                containerPath.setLineDash([4, 2.5], count: 2, phase: 0)
            }
            containerPath.stroke()
        } else if items.isEmpty {
            NSColor.black.withAlphaComponent(0.32).setFill()
            containerPath.fill()
            NotchPalette.current.rim.withAlphaComponent(0.8).setStroke()
            containerPath.lineWidth = 0.9
            containerPath.setLineDash([3.5, 2.5], count: 2, phase: 0)
            containerPath.stroke()
        } else {
            let top = NSColor(white: 1.0, alpha: 0.12)
            let bottom = NSColor(white: 1.0, alpha: 0.06)
            NSGradient(starting: top, ending: bottom)?.draw(in: containerPath, angle: 90)
            NSColor(white: 1.0, alpha: 0.14).setStroke()
            containerPath.lineWidth = 0.85
            containerPath.stroke()
        }

        if items.isEmpty {
            drawEmptyState()
        } else {
            if chipRects.count != items.count {
                recomputeChipRects()
            }
            for (index, item) in items.enumerated() where index < chipRects.count {
                drawChip(item, in: chipRects[index], isHovered: hoveredChipIndex == index)
            }
        }
    }

    private func drawEmptyState() {
        let dropAreaMaxX = max(Self.outerPaddingX, recentButton.frame.minX - Self.pinLeadingGap)
        let contentRect = NSRect(x: Self.outerPaddingX + 4, y: 0, width: dropAreaMaxX - Self.outerPaddingX - 4, height: bounds.height)

        let iconSize: CGFloat = 14
        let labelText = "Drop files"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: isDragOver ? NotchPalette.current.rim : NSColor.white,
        ]
        let attributed = NSAttributedString(string: labelText, attributes: attrs)
        let textSize = attributed.size()
        let gap: CGFloat = 5
        let totalWidth = iconSize + gap + textSize.width
        let startX = contentRect.minX + max(0, (contentRect.width - totalWidth) / 2)

        if let symbol = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: "Drop files") {
            let iconRect = NSRect(x: startX, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize)
            let color = NotchPalette.current.rim
            let tinted = tintedShelfSymbol(symbol, color: color, pointSize: iconSize)
            tinted.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }

        let textRect = NSRect(
            x: startX + iconSize + gap,
            y: (bounds.height - textSize.height) / 2,
            width: textSize.width,
            height: textSize.height
        )
        attributed.draw(in: textRect)
    }

    private func drawChip(_ item: NotchShelfItem, in rect: NSRect, isHovered: Bool) {
        let chipPath = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        let topAlpha: CGFloat = isHovered ? 0.24 : 0.14
        let bottomAlpha: CGFloat = isHovered ? 0.15 : 0.08
        NSGradient(
            starting: NSColor(white: 1.0, alpha: topAlpha),
            ending: NSColor(white: 1.0, alpha: bottomAlpha)
        )?.draw(in: chipPath, angle: 90)
        NSColor(white: 1.0, alpha: isHovered ? 0.34 : 0.16).setStroke()
        chipPath.lineWidth = 0.75
        chipPath.stroke()

        let showText = rect.width >= 44
        let iconSize: CGFloat = 14
        let iconX = showText ? rect.minX + 4 : rect.midX - iconSize / 2
        let iconRect = NSRect(x: iconX, y: rect.midY - iconSize / 2, width: iconSize, height: iconSize)
        drawIcon(item.icon, in: iconRect)

        if showText {
            let trailingReserve: CGFloat = isHovered ? 13 : 4
            let textX = iconRect.maxX + 3
            let textWidth = max(0, rect.maxX - textX - trailingReserve)
            if textWidth > 4 {
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineBreakMode = .byTruncatingMiddle
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                    .foregroundColor: NSColor(white: 1.0, alpha: 0.92),
                    .paragraphStyle: paragraph,
                ]
                let str = NSAttributedString(string: item.displayName, attributes: attrs)
                let textHeight = str.size().height
                str.draw(in: NSRect(x: textX, y: rect.midY - textHeight / 2, width: textWidth, height: textHeight))
            }
        }

        if isHovered {
            let badge = closeBadgeRect(for: rect)
            let symbolRect = badge.insetBy(dx: 1.5, dy: 2)
            let xPath = NSBezierPath()
            xPath.lineWidth = 1.25
            xPath.lineCapStyle = .round
            xPath.move(to: NSPoint(x: symbolRect.minX, y: symbolRect.minY))
            xPath.line(to: NSPoint(x: symbolRect.maxX, y: symbolRect.maxY))
            xPath.move(to: NSPoint(x: symbolRect.minX, y: symbolRect.maxY))
            xPath.line(to: NSPoint(x: symbolRect.maxX, y: symbolRect.minY))
            if showText {
                NSColor(white: 1.0, alpha: 0.78).setStroke()
                xPath.stroke()
            } else {
                // Compact icon-only chip: place tiny dark badge pill behind the ×
                let dotRect = NSRect(x: rect.maxX - 10, y: rect.maxY - 10, width: 10, height: 10)
                NSColor(white: 0.10, alpha: 0.92).setFill()
                NSBezierPath(ovalIn: dotRect).fill()
                NSColor(white: 1.0, alpha: 0.35).setStroke()
                let dotBorder = NSBezierPath(ovalIn: dotRect)
                dotBorder.lineWidth = 0.6
                dotBorder.stroke()

                let mini = dotRect.insetBy(dx: 2.8, dy: 2.8)
                let miniX = NSBezierPath()
                miniX.lineWidth = 1.1
                miniX.lineCapStyle = .round
                miniX.move(to: NSPoint(x: mini.minX, y: mini.minY))
                miniX.line(to: NSPoint(x: mini.maxX, y: mini.maxY))
                miniX.move(to: NSPoint(x: mini.minX, y: mini.maxY))
                miniX.line(to: NSPoint(x: mini.maxX, y: mini.minY))
                NSColor(white: 1.0, alpha: 0.92).setStroke()
                miniX.stroke()
            }
        }
    }

    private func drawIcon(_ image: NSImage, in rect: NSRect) {
        if image.isTemplate {
            let tinted = tintedShelfSymbol(image, color: NSColor(white: 1.0, alpha: 0.88), pointSize: min(rect.width, rect.height))
            tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        } else {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    // MARK: Actions & Item Management

    @objc private func pinClipboardAction() {
        _ = pinClipboard()
    }

    @discardableResult
    func pinClipboard() -> Bool {
        let extracted = Self.extractItems(from: NSPasteboard.general)
        guard !extracted.isEmpty else {
            NSSound.beep()
            return false
        }
        addItems(extracted)
        flashMintConfirmation()
        return true
    }

    func addItems(_ newItems: [NotchShelfItem]) {
        guard !newItems.isEmpty else { return }
        var updated = items
        for item in newItems {
            updated.removeAll { $0.matches(item) }
            updated.append(item)
        }
        if updated.count > Self.maxItems {
            updated.removeFirst(updated.count - Self.maxItems)
        }
        items = updated
    }

    func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        var updated = items
        updated.remove(at: index)
        items = updated
        hoveredChipIndex = nil
    }

    @objc func clearAll() {
        items = []
        hoveredChipIndex = nil
    }

    private func flashMintConfirmation() {
        flashWorkItem?.cancel()
        isFlashingAccent = true
        let work = DispatchWorkItem { [weak self] in
            self?.isFlashingAccent = false
            self?.flashWorkItem = nil
        }
        flashWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: Mouse Handling (Drag-Out & Clear)

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = chipIndex(at: point), index < chipRects.count else {
            pendingDragIndex = nil
            pendingDragStart = nil
            return
        }
        let chipRect = chipRects[index]
        let closeRect = chipRect.width >= 44
            ? closeBadgeRect(for: chipRect)
            : NSRect(x: chipRect.maxX - 11, y: chipRect.maxY - 11, width: 11, height: 11)
        if hoveredChipIndex == index && closeRect.contains(point) {
            removeItem(at: index)
            pendingDragIndex = nil
            pendingDragStart = nil
            return
        }
        pendingDragIndex = index
        pendingDragStart = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard let index = pendingDragIndex,
              let start = pendingDragStart,
              items.indices.contains(index) else {
            return
        }
        let current = convert(event.locationInWindow, from: nil)
        let dx = current.x - start.x
        let dy = current.y - start.y
        guard hypot(dx, dy) >= Self.dragThreshold else { return }

        pendingDragIndex = nil
        pendingDragStart = nil

        let item = items[index]
        let draggingItem = NSDraggingItem(pasteboardWriter: item.pasteboardWriter)
        let previewImage = renderDragPreview(for: item)
        let dragFrame = NSRect(
            x: current.x - previewImage.size.width / 2,
            y: current.y - previewImage.size.height / 2,
            width: previewImage.size.width,
            height: previewImage.size.height
        )
        draggingItem.setDraggingFrame(dragFrame, contents: previewImage)

        let session = beginDraggingSession(with: [draggingItem], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        pendingDragIndex = nil
        pendingDragStart = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let clickedIndex = chipIndex(at: point)
        let menu = buildSmartActionsMenu(focusedIndex: clickedIndex)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func toggleRecentPopoverAction() {
        if let recentPopover, recentPopover.isShown {
            recentPopover.performClose(nil)
            return
        }
        guard window != nil else { return }
        recentScanQueue.async { [weak self] in
            let files = NotchRecentScanner.scanRecentFiles(limit: 6)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                let vc = NotchRecentTrayPopoverViewController(
                    files: files,
                    onStageToShelf: { [weak self] url in
                        guard let self else { return }
                        let icon = NSWorkspace.shared.icon(forFile: url.path)
                        icon.size = NSSize(width: 16, height: 16)
                        self.addItems([.file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)])
                        self.flashMintConfirmation()
                    },
                    onDismiss: { [weak self] in
                        self?.recentPopover?.performClose(nil)
                    }
                )
                let pop = NSPopover()
                pop.behavior = .transient
                pop.animates = true
                pop.delegate = self
                pop.appearance = NSAppearance(named: .darkAqua)
                pop.contentViewController = vc
                self.recentPopover = pop
                pop.show(relativeTo: self.recentButton.bounds, of: self.recentButton, preferredEdge: .minY)
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        recentPopover = nil
    }

    @objc private func openSmartActionsMenu(_ sender: NSButton) {
        let menu = buildSmartActionsMenu(focusedIndex: nil)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: sender)
    }

    private func buildSmartActionsMenu(focusedIndex: Int?) -> NSMenu {
        let menu = NSMenu()
        let fileURLs: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0 { return url }
            return nil
        }
        let imageFiles = fileURLs.filter(NotchFileUtilities.isImageFile)
        let pdfFiles = fileURLs.filter(NotchFileUtilities.isPDFFile)
        let hasPastedImage = items.contains { if case .image = $0 { return true }; return false }

        if !imageFiles.isEmpty {
            let shrink = menu.addItem(
                withTitle: imageFiles.count == 1 ? "Shrink Image & Strip EXIF" : "Shrink \(imageFiles.count) Images & Strip EXIF",
                action: #selector(shrinkStagedImagesAction),
                keyEquivalent: ""
            )
            shrink.target = self
            shrink.image = NSImage(systemSymbolName: "photo.badge.arrow.down", accessibilityDescription: nil)
        }

        if !imageFiles.isEmpty || hasPastedImage {
            let ocr = menu.addItem(withTitle: "Grab Text (OCR → Clipboard)", action: #selector(ocrStagedImageAction), keyEquivalent: "")
            ocr.target = self
            ocr.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: nil)
        }

        if pdfFiles.count >= 2 {
            let merge = menu.addItem(withTitle: "Merge \(pdfFiles.count) PDFs into 1", action: #selector(mergeStagedPDFsAction), keyEquivalent: "")
            merge.target = self
            merge.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        }

        if !fileURLs.isEmpty {
            let zip = menu.addItem(
                withTitle: fileURLs.count == 1 ? "Zip File" : "Zip \(fileURLs.count) Files",
                action: #selector(zipStagedFilesAction),
                keyEquivalent: ""
            )
            zip.target = self
            zip.image = NSImage(systemSymbolName: "doc.zipper", accessibilityDescription: nil)

            let airDrop = menu.addItem(withTitle: "AirDrop Staged Files", action: #selector(airDropStagedAction), keyEquivalent: "")
            airDrop.target = self
            airDrop.image = NSImage(systemSymbolName: "antenna.radiowaves.left.and.right", accessibilityDescription: nil)
        }

        if !menu.items.isEmpty { menu.addItem(.separator()) }

        if let idx = focusedIndex, items.indices.contains(idx) {
            let remove = menu.addItem(withTitle: "Remove \"\(items[idx].displayName)\"", action: #selector(removeFocusedItemAction(_:)), keyEquivalent: "")
            remove.tag = idx
            remove.target = self
        }

        let pin = menu.addItem(withTitle: "Pin Clipboard", action: #selector(pinClipboardAction), keyEquivalent: "")
        pin.target = self
        if !items.isEmpty {
            let clear = menu.addItem(withTitle: "Clear Shelf", action: #selector(clearAll), keyEquivalent: "")
            clear.target = self
        }
        return menu
    }

    @objc private func removeFocusedItemAction(_ sender: NSMenuItem) {
        removeItem(at: sender.tag)
    }

    @objc private func shrinkStagedImagesAction() {
        let targets: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0, NotchFileUtilities.isImageFile(url) { return url }
            return nil
        }
        guard !targets.isEmpty else { return }
        NotchFileUtilities.workQueue.async { [weak self] in
            let outputs = targets.compactMap { NotchFileUtilities.shrinkImageAndStripEXIF(url: $0) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !outputs.isEmpty else { return }
                let shelfItems = outputs.map { url -> NotchShelfItem in
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    return .file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)
                }
                self.addItems(shelfItems)
                self.flashMintConfirmation()
            }
        }
    }

    @objc private func mergeStagedPDFsAction() {
        let pdfs: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0, NotchFileUtilities.isPDFFile(url) { return url }
            return nil
        }
        guard pdfs.count >= 2 else { return }
        NotchFileUtilities.workQueue.async { [weak self] in
            guard let merged = NotchFileUtilities.mergePDFs(urls: pdfs) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let icon = NSWorkspace.shared.icon(forFile: merged.path)
                icon.size = NSSize(width: 16, height: 16)
                self.addItems([.file(id: UUID(), url: merged, icon: icon, displayName: merged.lastPathComponent)])
                self.flashMintConfirmation()
            }
        }
    }

    @objc private func zipStagedFilesAction() {
        let files: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0 { return url }
            return nil
        }
        guard !files.isEmpty else { return }
        NotchFileUtilities.workQueue.async { [weak self] in
            guard let archive = NotchFileUtilities.zipFiles(urls: files) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let icon = NSWorkspace.shared.icon(forFile: archive.path)
                icon.size = NSSize(width: 16, height: 16)
                self.addItems([.file(id: UUID(), url: archive, icon: icon, displayName: archive.lastPathComponent)])
                self.flashMintConfirmation()
            }
        }
    }

    @objc private func ocrStagedImageAction() {
        for item in items.reversed() {
            switch item {
            case .file(_, let url, _, _) where NotchFileUtilities.isImageFile(url):
                NotchFileUtilities.recognizeText(fromFile: url) { [weak self] text in
                    self?.finishOCR(text)
                }
                return
            case .image(_, _, let data, _, _):
                NotchFileUtilities.recognizeText(fromImageData: data) { [weak self] text in
                    self?.finishOCR(text)
                }
                return
            default:
                continue
            }
        }
    }

    private func finishOCR(_ text: String?) {
        guard let text, !text.isEmpty else {
            NSSound.beep()
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        let preview = text.count > 18 ? String(text.prefix(17)) + "…" : text
        addItems([.text(id: UUID(), value: text, displayName: "OCR: \(preview)")])
        flashMintConfirmation()
    }

    @objc private func airDropStagedAction() {
        let files: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0 { return url }
            return nil
        }
        guard !files.isEmpty else { return }
        NotchAirDropView.performAirDrop(items: files)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseDown(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        if let index = chipIndex(at: point) {
            removeItem(at: index)
        }
    }

    private func renderDragPreview(for item: NotchShelfItem) -> NSImage {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let label = item.displayName.count > 22 ? String(item.displayName.prefix(21)) + "…" : item.displayName
        let text = NSAttributedString(string: label, attributes: attrs)
        let size = NSSize(width: min(160, 28 + text.size().width + 8), height: 24)
        let preview = NSImage(size: size)
        preview.lockFocus()
        let path = NSBezierPath(roundedRect: NSRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSColor(white: 0.14, alpha: 0.92).setFill()
        path.fill()
        NotchPalette.current.rim.withAlphaComponent(0.65).setStroke()
        path.lineWidth = 1.0
        path.stroke()
        drawIcon(item.icon, in: NSRect(x: 6, y: 4, width: 16, height: 16))
        text.draw(in: NSRect(x: 26, y: (size.height - text.size().height) / 2, width: size.width - 32, height: text.size().height))
        preview.unlockFocus()
        return preview
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .copy
    }

    // MARK: NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender.draggingPasteboard) else {
            isDragOver = false
            return []
        }
        isDragOver = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragOver = false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragOver = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        canAccept(sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragOver = false
        let extracted = Self.extractItems(from: sender.draggingPasteboard)
        guard !extracted.isEmpty else { return false }
        addItems(extracted)
        flashMintConfirmation()
        return true
    }

    private func canAccept(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: Self.acceptedTypes) != nil
    }

    // MARK: Pasteboard Extraction

    private static func extractItems(from pasteboard: NSPasteboard) -> [NotchShelfItem] {
        var result: [NotchShelfItem] = []

        if let fileURLs = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !fileURLs.isEmpty {
            for url in fileURLs.prefix(maxItems) {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                result.append(.file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent))
            }
            return result
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            for url in urls.prefix(maxItems) {
                if url.isFileURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    result.append(.file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent))
                } else {
                    let label = url.host ?? url.absoluteString
                    result.append(.text(id: UUID(), value: url.absoluteString, displayName: label))
                }
            }
            return result
        }

        if let pngData = pasteboard.data(forType: .png),
           pngData.count <= maxImageBytes,
           let image = NSImage(data: pngData) {
            let thumb = image.resize(maxSize: NSSize(width: 16, height: 16))
            result.append(.image(id: UUID(), thumbnail: thumb, data: pngData, pasteboardType: .png, displayName: "Image.png"))
            return result
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           tiffData.count <= maxImageBytes,
           let image = NSImage(data: tiffData) {
            let thumb = image.resize(maxSize: NSSize(width: 16, height: 16))
            if let rep = NSBitmapImageRep(data: tiffData),
               let pngData = rep.representation(using: .png, properties: [:]),
               pngData.count <= maxImageBytes {
                result.append(.image(id: UUID(), thumbnail: thumb, data: pngData, pasteboardType: .png, displayName: "Image.png"))
            } else {
                result.append(.image(id: UUID(), thumbnail: thumb, data: tiffData, pasteboardType: .tiff, displayName: "Image.tiff"))
            }
            return result
        }

        if let raw = pasteboard.string(forType: .string) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let singleLine = trimmed
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                let shortName = singleLine.count > 18 ? String(singleLine.prefix(17)) + "…" : singleLine
                result.append(.text(id: UUID(), value: raw, displayName: shortName))
                return result
            }
        }

        return result
    }
}

// MARK: - AirDrop Drop Zone Bar Item

final class NotchAirDropBarItem: NSCustomTouchBarItem {
    let airDropView: NotchAirDropView

    override init(identifier: NSTouchBarItem.Identifier) {
        airDropView = NotchAirDropView(frame: NSRect(x: 0, y: 0, width: 88, height: 30))
        super.init(identifier: identifier)
        view = airDropView
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - AirDrop Drop Zone View

final class NotchAirDropView: NSView {
    private static let acceptedTypes: [NSPasteboard.PasteboardType] = [.fileURL, .string, .URL]

    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false {
        didSet {
            if isHovered != oldValue { needsDisplay = true }
        }
    }
    private var isDragOver = false {
        didSet {
            if isDragOver != oldValue { needsDisplay = true }
        }
    }
    private var isPressed = false {
        didSet {
            if isPressed != oldValue { needsDisplay = true }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes(Self.acceptedTypes)
        toolTip = "Drop files to AirDrop, or click to choose files"
        setAccessibilityLabel("AirDrop drop zone")
        setContentHuggingPriority(.required, for: .vertical)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 88, height: 30)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = inside
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        if inside {
            openFilePickerForAirDrop()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let pillRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let radius = min(9, pillRect.height / 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)

        if isDragOver || isPressed {
            let top = NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.34 : 0.28)
            let bottom = NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.18 : 0.14)
            NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: 90)
            NotchPalette.current.rim.withAlphaComponent(0.75).setStroke()
            path.lineWidth = 1.05
            path.stroke()
        } else {
            let fill = isHovered ? NotchPalette.current.rim.withAlphaComponent(0.20) : NSColor.black.withAlphaComponent(0.32)
            fill.setFill()
            path.fill()
            if isHovered {
                NotchPalette.current.rim.withAlphaComponent(0.94).setStroke()
                path.lineWidth = 1.25
                path.stroke()
            }
        }

        let iconSize: CGFloat = 14
        let tint: NSColor = (isDragOver || isPressed) ? NotchPalette.current.rim : NSColor(white: 1.0, alpha: isHovered ? 1.0 : 0.90)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: tint,
        ]
        let label = NSAttributedString(string: "AirDrop", attributes: attrs)
        let textSize = label.size()
        let gap: CGFloat = 4
        let startX = (bounds.width - (iconSize + gap + textSize.width)) / 2

        if let symbol = NSImage(systemSymbolName: "antenna.radiowaves.left.and.right", accessibilityDescription: "AirDrop") {
            let tinted = tintedShelfSymbol(symbol, color: tint, pointSize: iconSize)
            tinted.draw(
                in: NSRect(x: startX, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
        }

        label.draw(in: NSRect(
            x: startX + iconSize + gap,
            y: (bounds.height - textSize.height) / 2,
            width: textSize.width,
            height: textSize.height
        ))
    }

    private func openFilePickerForAirDrop() {
        let panel = NSOpenPanel()
        panel.title = "Send via AirDrop"
        panel.prompt = "AirDrop"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            Self.performAirDrop(items: panel.urls)
        }
    }

    static func performAirDrop(items: [Any]) {
        guard let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: items) else {
            NSSound.beep()
            return
        }
        service.perform(withItems: items)
    }

    // MARK: NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender.draggingPasteboard) else {
            isDragOver = false
            return []
        }
        isDragOver = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragOver = false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragOver = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        canAccept(sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragOver = false
        let pb = sender.draggingPasteboard
        var itemsToShare: [Any] = []

        if let fileURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !fileURLs.isEmpty {
            itemsToShare = fileURLs
        } else if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            itemsToShare = urls
        } else if let text = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            itemsToShare = [text]
        }

        guard !itemsToShare.isEmpty else { return false }
        Self.performAirDrop(items: itemsToShare)
        return true
    }

    private func canAccept(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: Self.acceptedTypes) != nil
    }
}
