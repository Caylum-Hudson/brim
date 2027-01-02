//
//  NotchFileShelfItem.swift
//  MTMR
//

import Cocoa
import ImageIO
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import Vision

// MARK: - Smart File Utilities (Native ImageIO, PDFKit, Vision OCR, Zip)

enum NotchFileUtilities {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"]
    static let archiveExtensions: Set<String> = ["zip", "jar", "epub"]
    static let workQueue = DispatchQueue(label: "nz.caylum.brim.fileUtilities", qos: .userInitiated)

    // MARK: Format Conversion Types

    enum ShelfImageFormat: String, CaseIterable {
        case png
        case jpg
        case heic
        case webp

        var displayName: String {
            switch self {
            case .png: return "PNG"
            case .jpg: return "JPG"
            case .heic: return "HEIC"
            case .webp: return "WebP"
            }
        }

        var fileExtension: String {
            switch self {
            case .png: return "png"
            case .jpg: return "jpg"
            case .heic: return "heic"
            case .webp: return "webp"
            }
        }

        var typeIdentifier: String {
            switch self {
            case .png: return UTType.png.identifier
            case .jpg: return UTType.jpeg.identifier
            case .heic: return UTType.heic.identifier
            case .webp: return UTType.webP.identifier
            }
        }

        var preservesAlpha: Bool {
            switch self {
            case .png, .webp, .heic: return true
            case .jpg: return false
            }
        }

        var isLossy: Bool {
            switch self {
            case .png: return false
            case .jpg, .heic, .webp: return true
            }
        }
    }

    enum ImageConversionResult {
        case success(URL)
        case unsupportedFormat(ShelfImageFormat)
        case failed(String)
    }

    struct ArchivePeekEntry {
        let name: String
        let sizeText: String?
    }

    struct ArchivePeekResult {
        let entries: [ArchivePeekEntry]
        let totalCount: Int
        let truncated: Bool
    }

    static func isImageFile(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    static func isPDFFile(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    static func isArchiveFile(_ url: URL) -> Bool {
        archiveExtensions.contains(url.pathExtension.lowercased())
    }

    static func supportedImageDestinationIdentifiers() -> Set<String> {
        guard let types = CGImageDestinationCopyTypeIdentifiers() as? [String] else {
            return []
        }
        return Set(types)
    }

    static func isFormatSupported(_ format: ShelfImageFormat) -> Bool {
        let supported = supportedImageDestinationIdentifiers()
        if supported.contains(format.typeIdentifier) {
            return true
        }
        if format == .webp && supported.contains("org.webmproject.webp") {
            return true
        }
        return false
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
        let suffix = String(UUID().uuidString.prefix(6)).lowercased()
        let outURL = outputDirectory().appendingPathComponent("\(baseName)-clean-\(suffix).jpg")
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

    /// Converts an image file to PNG, JPG, HEIC, or WebP via ImageIO while stripping EXIF/GPS/IPTC metadata.
    /// Preserves alpha for PNG/WebP/HEIC and checks encoder availability before writing.
    static func convertImage(
        url: URL,
        to format: ShelfImageFormat,
        maxDimension: CGFloat = 4096,
        quality: CGFloat = 0.88
    ) -> ImageConversionResult {
        guard isFormatSupported(format) else {
            return .unsupportedFormat(format)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return .failed("Could not read source image")
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let rawImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return .failed("Could not decode image")
        }

        let finalImage: CGImage
        let alpha = rawImage.alphaInfo
        let hasAlpha = (alpha == .first || alpha == .last || alpha == .premultipliedFirst || alpha == .premultipliedLast)
        if !format.preservesAlpha, hasAlpha,
           let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
           let ctx = CGContext(
               data: nil,
               width: rawImage.width,
               height: rawImage.height,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: colorSpace,
               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
           ) {
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: rawImage.width, height: rawImage.height))
            ctx.draw(rawImage, in: CGRect(x: 0, y: 0, width: rawImage.width, height: rawImage.height))
            finalImage = ctx.makeImage() ?? rawImage
        } else {
            finalImage = rawImage
        }

        let supported = supportedImageDestinationIdentifiers()
        let destinationType: String
        if supported.contains(format.typeIdentifier) {
            destinationType = format.typeIdentifier
        } else if format == .webp && supported.contains("org.webmproject.webp") {
            destinationType = "org.webmproject.webp"
        } else {
            return .unsupportedFormat(format)
        }

        let baseName = url.deletingPathExtension().lastPathComponent
        let suffix = String(UUID().uuidString.prefix(6)).lowercased()
        let outURL = outputDirectory().appendingPathComponent("\(baseName)-\(suffix).\(format.fileExtension)")
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, destinationType as CFString, 1, nil) else {
            return .unsupportedFormat(format)
        }
        var props: [CFString: Any] = [
            kCGImagePropertyExifDictionary: kCFNull as Any,
            kCGImagePropertyGPSDictionary: kCFNull as Any,
            kCGImagePropertyIPTCDictionary: kCFNull as Any,
        ]
        if format.isLossy {
            props[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(dest, finalImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: outURL)
            return .failed("Failed to encode \(format.displayName)")
        }
        return .success(outURL)
    }

    /// Converts HEIC / PNG / WebP / TIFF images to a clean JPEG (preserves original resolution up to 4096px, 0.88 quality).
    static func convertImageToJPG(url: URL, maxDimension: CGFloat = 4096, quality: CGFloat = 0.88) -> URL? {
        if case .success(let outURL) = convertImage(url: url, to: .jpg, maxDimension: maxDimension, quality: quality) {
            return outURL
        }
        return nil
    }

    /// Combines 1+ image files into a single PDF natively using PDFKit.
    static func imagesToPDF(urls: [URL]) -> URL? {
        guard !urls.isEmpty else { return nil }
        let pdf = PDFDocument()
        var pageIndex = 0
        for url in urls {
            let nsImage: NSImage?
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                let pw = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
                let ph = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
                let maxEdge = (pw == 0 || ph == 0) ? 4096 : min(max(pw, ph), 4096)
                let thumbOptions: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                    kCGImageSourceShouldCacheImmediately: true,
                ]
                if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
                    nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                } else {
                    nsImage = NSImage(contentsOf: url)
                }
            } else {
                nsImage = NSImage(contentsOf: url)
            }
            guard let image = nsImage, let page = PDFPage(image: image) else { continue }
            pdf.insert(page, at: pageIndex)
            pageIndex += 1
        }
        guard pageIndex > 0 else { return nil }
        let suffix = String(UUID().uuidString.prefix(6)).lowercased()
        let filename = urls.count == 1
            ? "\(urls[0].deletingPathExtension().lastPathComponent)-\(suffix).pdf"
            : "Images-\(suffix).pdf"
        let outURL = outputDirectory().appendingPathComponent(filename)
        return pdf.write(to: outURL) ? outURL : nil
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

    // MARK: Archive Peek (No Extraction)

    /// Lists entries inside a `.zip`, `.jar`, or `.epub` archive without extracting to disk.
    static func peekArchive(url: URL, limit: Int = 60, completion: @escaping (ArchivePeekResult?) -> Void) {
        workQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            proc.arguments = ["-l", url.path]
            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
                let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 || proc.terminationStatus == 1,
                      let output = String(data: data, encoding: .utf8) else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }

                let rawLines = output.components(separatedBy: .newlines)
                var parsed: [ArchivePeekEntry] = []
                var inBody = false
                for line in rawLines {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("----") {
                        if inBody { break }
                        inBody = true
                        continue
                    }
                    guard inBody, !trimmed.isEmpty else { continue }
                    // Expected unzip -l row: "<bytes>  <MM-DD-YYYY> <HH:MM>   <path>"
                    let scanner = Scanner(string: trimmed)
                    scanner.charactersToBeSkipped = .whitespaces
                    var byteCount: Int64 = 0
                    guard scanner.scanInt64(&byteCount) else { continue }
                    guard let _ = scanner.scanUpToCharacters(from: .whitespaces),
                          let _ = scanner.scanUpToCharacters(from: .whitespaces) else {
                        continue
                    }
                    let restStart = scanner.currentIndex
                    let name = String(trimmed[restStart...]).trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty,
                          !name.hasPrefix("__MACOSX/"),
                          !name.hasSuffix("/.DS_Store"),
                          name != ".DS_Store" else {
                        continue
                    }
                    let sizeText = name.hasSuffix("/")
                        ? "folder"
                        : ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
                    parsed.append(ArchivePeekEntry(name: name, sizeText: sizeText))
                }

                let totalCount = parsed.count
                let capped = totalCount > limit ? Array(parsed.prefix(limit)) : parsed
                let result = ArchivePeekResult(entries: capped, totalCount: totalCount, truncated: totalCount > limit)
                DispatchQueue.main.async { completion(result) }
            } catch {
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    // MARK: Custom Apple Shortcuts (On-Demand Only)

    /// Lists installed Apple Shortcuts via `/usr/bin/shortcuts list` on a background queue.
    static func listInstalledShortcuts(completion: @escaping ([String]) -> Void) {
        workQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            proc.arguments = ["list"]
            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0,
                      let output = String(data: data, encoding: .utf8) else {
                    DispatchQueue.main.async { completion([]) }
                    return
                }
                let names = Array(
                    Set(
                        output
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                    )
                ).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
                DispatchQueue.main.async { completion(names) }
            } catch {
                DispatchQueue.main.async { completion([]) }
            }
        }
    }

    /// Runs an Apple Shortcut with the given staged file URLs as `-i` input.
    static func runShortcut(named name: String, with files: [URL], completion: @escaping (Result<String, Error>) -> Void) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedName.hasPrefix("-") else {
            let err = NSError(
                domain: "nz.caylum.brim.shortcut",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid shortcut name"]
            )
            DispatchQueue.main.async { completion(.failure(err)) }
            return
        }
        workQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            var args = ["run", trimmedName]
            if !files.isEmpty {
                args.append("-i")
                args.append(contentsOf: files.map(\.path))
            }
            proc.arguments = args
            let errPipe = Pipe()
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = errPipe
            do {
                try proc.run()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    DispatchQueue.main.async { completion(.success(trimmedName)) }
                } else {
                    let message = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let fallback = message.isEmpty ? "Shortcut failed (exit \(proc.terminationStatus))" : message
                    let err = NSError(
                        domain: "nz.caylum.brim.shortcut",
                        code: Int(proc.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: fallback]
                    )
                    DispatchQueue.main.async { completion(.failure(err)) }
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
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

// MARK: - Shelf Store (TTL & Preferences)

final class NotchShelfStore {
    static let autoExpire24hKey = "brim.fileShelf.autoExpire24h"
    static let clearAfterDragOutKey = "brim.fileShelf.clearAfterDragOut"
    static let customShortcutNameKey = "brim.fileShelf.customShortcutName"
    static let expirationInterval: TimeInterval = 24 * 60 * 60

    /// The live shelf. Widgets are rebuilt whenever a layout is applied, so the
    /// files have to outlive them.
    static let shared = NotchShelfStore()
    static let itemsDidChangeNotification = Notification.Name("BrimShelfItemsDidChange")

    private(set) var items: [NotchShelfItem] = []
    /// Screenshots Brim added on its own. Only these can make room for new files.
    private var autoAddedIDs: Set<UUID> = []

    private let defaults: UserDefaults
    private(set) var stagedDates: [UUID: Date] = [:]
    /// Files dropped together share a pile, and are taken back out together.
    private(set) var piles: [UUID: UUID] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var autoExpire24h: Bool {
        get { defaults.bool(forKey: Self.autoExpire24hKey) }
        set { defaults.set(newValue, forKey: Self.autoExpire24hKey) }
    }

    var clearAfterDragOut: Bool {
        get { defaults.bool(forKey: Self.clearAfterDragOutKey) }
        set { defaults.set(newValue, forKey: Self.clearAfterDragOutKey) }
    }

    var customShortcutName: String? {
        get {
            let trimmed = defaults.string(forKey: Self.customShortcutNameKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                defaults.removeObject(forKey: Self.customShortcutNameKey)
            } else {
                defaults.set(trimmed, forKey: Self.customShortcutNameKey)
            }
        }
    }

    func setItems(_ newItems: [NotchShelfItem], from sender: AnyObject) {
        items = newItems
        let ids = Set(newItems.map(\.id))
        autoAddedIDs.formIntersection(ids)
        piles = piles.filter { ids.contains($0.key) }
        NotificationCenter.default.post(name: Self.itemsDidChangeNotification, object: self, userInfo: ["sender": ObjectIdentifier(sender)])
    }

    func isAutoAdded(_ id: UUID) -> Bool { autoAddedIDs.contains(id) }

    func pile(_ ids: [UUID]) {
        let pile = UUID()
        for id in ids { piles[id] = pile }
    }

    func unpile(_ pile: UUID) {
        piles = piles.filter { $0.value != pile }
    }

    func recordStaged(_ id: UUID, at date: Date = Date(), autoAdded: Bool = false) {
        stagedDates[id] = date
        if autoAdded { autoAddedIDs.insert(id) } else { autoAddedIDs.remove(id) }
    }

    func stagedDate(for id: UUID) -> Date? {
        stagedDates[id]
    }

    func removeTimestamp(for id: UUID) {
        stagedDates.removeValue(forKey: id)
    }

    func clearTimestamps() {
        stagedDates.removeAll()
    }

    func isExpired(_ id: UUID, now: Date = Date()) -> Bool {
        guard let stagedAt = stagedDates[id] else { return false }
        return now.timeIntervalSince(stagedAt) >= Self.expirationInterval
    }

    /// Lazily removes items older than 24h when `autoExpire24h` is enabled (zero background polling).
    func pruneExpired(from items: [NotchShelfItem], now: Date = Date()) -> [NotchShelfItem] {
        guard autoExpire24h else { return items }
        var kept: [NotchShelfItem] = []
        kept.reserveCapacity(items.count)
        for item in items {
            if isExpired(item.id, now: now) {
                stagedDates.removeValue(forKey: item.id)
            } else {
                kept.append(item)
            }
        }
        return kept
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

    var fileURL: URL? {
        if case .file(_, let url, _, _) = self { return url }
        return nil
    }

    var isPastedImage: Bool {
        if case .image = self { return true }
        return false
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

    /// What makes two items the same thing on the shelf.
    enum Key: Hashable {
        case file(URL), text(String), image(Data)
    }

    var key: Key {
        switch self {
        case .file(_, let url, _, _): return .file(url.standardizedFileURL)
        case .text(_, let value, _): return .text(value)
        case .image(_, _, let data, _, _): return .image(data)
        }
    }
}

// MARK: - Symbol Tinting Helper

private func tintedShelfSymbol(_ image: NSImage, color: NSColor, pointSize: CGFloat = 13, weight: NSFont.Weight = .medium) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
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
    /// A plainer symbol for Liquid Glass, where the usual one reads as a solid shape.
    var glassImage: NSImage?
    var isHovered = false { didSet { lights.set(0, isHovered) } }
    private lazy var lights = NotchLights(self)
    private var trackingAreaRef: NSTrackingArea?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { lights.rest() }
    }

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
        // In Liquid Glass they are circles with no outline, their symbols as bright as any label.
        let glass = NotchGlass.isOn
        let pillRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let r = glass ? pillRect.height / 2 : NotchPopoverStyle.microRadius
        let path = NSBezierPath(roundedRect: pillRect, xRadius: r, yRadius: r)
        let accent = NotchPalette.current.rim
        let lit = lights[0]
        if glass {
            NSColor(white: 1.0, alpha: isHighlighted ? 0.34 : 0.14 + 0.12 * lit).setFill()
            path.fill()
        } else if isHighlighted {
            accent.withAlphaComponent(0.30).setFill()
            path.fill()
            accent.withAlphaComponent(0.65).setStroke()
            path.lineWidth = 0.8
            path.stroke()
        } else {
            NSColor(white: 1.0, alpha: 0.08 + 0.08 * lit).setFill()
            path.fill()
            NSColor(white: 1.0, alpha: 0.14 + 0.10 * lit).setStroke()
            path.lineWidth = 0.7 + 0.05 * lit
            path.stroke()
        }

        if let img = glass ? glassImage ?? image : image {
            // One weight for all three, so that none looks heavier than the others.
            var iconSize: CGFloat = glass ? 14 : 13
            let color: NSColor = isHighlighted && !glass
                ? accent
                : NSColor(white: 1.0, alpha: glass ? 0.98 : 0.78 + 0.2 * lit)
            var rect = NSRect(x: (bounds.width - iconSize) / 2, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize)
            let weight: NSFont.Weight = glass ? .semibold : .medium
            var tinted = tintedShelfSymbol(img, color: color, pointSize: iconSize, weight: weight)
            // On glass all three are drawn equally large, centered by what can be seen.
            if glass {
                let measured = NotchGlassView.inkBox(tinted)
                if measured.height > 0 {
                    iconSize *= 16 / max(measured.width, measured.height)
                    tinted = tintedShelfSymbol(img, color: color, pointSize: iconSize, weight: weight)
                }
                let ink = NotchGlassView.inkBox(tinted)
                // On whole pixels, so that it stays sharp on a 1x screen.
                rect = backingAlignedRect(NSRect(x: bounds.midX - ink.midX, y: bounds.midY - (isFlipped ? tinted.size.height - ink.midY : ink.midY),
                                                 width: tinted.size.width, height: tinted.size.height), options: .alignAllEdgesNearest)
            }
            // A button's view is flipped, which without this turns the symbol upside down.
            if glass { tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil) }
            else { tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0) }
        }
    }
}

// MARK: - File Drop Shelf Bar Item

final class NotchFileShelfBarItem: NSCustomTouchBarItem {
    let shelfView: NotchFileShelfView

    var itemCount: Int { shelfView.items.count }

    override init(identifier: NSTouchBarItem.Identifier) {
        shelfView = NotchFileShelfView(frame: NSRect(x: 0, y: 0, width: 136, height: 30), store: .shared)
        super.init(identifier: identifier)
        view = shelfView
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - File Drop Shelf View

final class NotchFileShelfView: NSView, NSDraggingSource, NSPopoverDelegate {
    static let maxItems = 5_000
    /// Pasted images are held in memory, unlike files.
    static let maxPastedImages = 20
    /// The newest screenshots Brim added on its own.
    static let maxScreenshots = 6
    /// Files, or piles of them, that the open shelf shows at once.
    private static let placesShown = 6
    private static let maxImageBytes = 8 * 1024 * 1024

    private static let acceptedTypes: [NSPasteboard.PasteboardType] = [.fileURL, .string, .URL, .png, .tiff]
    private static let barHeight: CGFloat = 30
    private static let chipHeight: CGFloat = 22
    private static let chipGap: CGFloat = 4
    private static let tightChipGap: CGFloat = 2
    private static let minChipWidth: CGFloat = 24
    private static let overflowBadgeWidth: CGFloat = 24
    private static let outerPaddingX: CGFloat = 4
    private static let pinButtonSize: CGFloat = 22
    private static let pinLeadingGap: CGFloat = 5
    private static let dragThreshold: CGFloat = 3

    /// `bar` is the classic strip. In pieces the shelf is a `tile` that says how
    /// much it holds, and opens as a `tray` to show, drop and drag files.
    enum Presentation { case bar, tile, tray }
    var presentation = Presentation.bar {
        didSet {
            guard presentation != oldValue else { return }
            for button in [pinButton, recentButton, toolsButton] { button.isHidden = presentation == .tile }
            chipRects = []
            shownPlaces = []
            needsLayout = true
            needsDisplay = true
            if presentation == .tray { stopScreenshotWatcher() }
        }
    }
    /// Clicking the tile asks the notch to open the tray.
    var onOpenTray: (() -> Void)?
    private var isTileHovered = false { didSet { if isTileHovered != oldValue { needsDisplay = true; lights.set(-2, isTileHovered) } } }
    /// By place, and -1 for the badge of those that don't fit and -2 for the whole tile.
    private lazy var lights = NotchLights(self)
    var isGlassHovered: Bool { isTileHovered }
    var isGlassTargeted: Bool { isDragOver || isFlashingAccent }

    override func viewWillDraw() {
        super.viewWillDraw()
        if NotchGlass.isOn, presentation == .tile { NotchGlass.attachIfShown(self) }
        else { NotchGlass.glass(in: self)?.removeFromSuperview() }
    }

    static func thumbnail(for item: NotchShelfItem) -> NSImage {
        switch item {
        case let .image(_, thumbnail, data, _, _):
            return cachedThumbnail(item.id.uuidString) { NSImage(data: data) } ?? thumbnail
        case let .file(_, url, icon, _):
            return NotchShelfThumbnails.shared.image(for: url) ?? icon
        case .text:
            return textSheet
        }
    }

    private static let thumbnails: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 64
        return cache
    }()
    private static func cachedThumbnail(_ key: String, _ make: () -> NSImage?) -> NSImage? {
        if let cached = thumbnails.object(forKey: key as NSString) { return cached }
        guard let image = make() else { return nil }
        let small = image.resize(maxSize: NSSize(width: 160, height: 160))
        thumbnails.setObject(small, forKey: key as NSString)
        return small
    }

    /// A little page, for snippets of text that have no file of their own.
    private static let textSheet = NSImage(size: NSSize(width: 60, height: 74), flipped: true) { rect in
        NSGradient(starting: .white, ending: NSColor(srgbRed: 0.87, green: 0.90, blue: 0.92, alpha: 1))?
            .draw(in: NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6), angle: 90)
        for line in 0..<4 {
            NSColor(srgbRed: 0.50, green: 0.58, blue: 0.62, alpha: line == 0 ? 0.95 : 0.45).setFill()
            NSBezierPath(roundedRect: NSRect(x: 11, y: 15 + CGFloat(line) * 12, width: line == 3 ? 22 : 38, height: 5), xRadius: 2, yRadius: 2).fill()
        }
        return true
    }

    var notchReadout: NotchReadout {
        let identity = ItemType.notchFileShelf.notchIdentity
        return NotchReadout(symbol: identity.symbol, image: nil, name: identity.name, tint: identity.tint,
                            kind: .files(count: items.count, thumbnails: items.suffix(3).map(Self.thumbnail)),
                            detail: items.isEmpty ? "Drop files here" : items.suffix(3).map(\.displayName).joined(separator: ", "))
    }

    static func trayWidth(count: Int) -> CGFloat {
        let files = CGFloat(min(count, placesShown)) * (trayCell + 5)
        guard NotchGlass.isOn else { return files + trayDrop + 8 + pinButtonSize + 12 }
        // The files, the box to drop on and the row of buttons.
        let start = count > 0 ? trayLeading + files - 5 + trayGap : trayGap
        return start + trayDrop + trayAfterDrop + trayRow(count > 0 ? 3 : 2) + trayEnd
    }
    /// The narrowest the shelf can be drawn: the box to drop on and the buttons, with no room for files.
    static func trayLeastWidth(hasFiles: Bool) -> CGFloat {
        guard NotchGlass.isOn else { return trayWidth(count: 0) }
        return trayGap + trayDrop + trayAfterDrop + trayRow(hasFiles ? 3 : 2) + trayEnd
    }
    /// The glass tray's room: the same above and below the box to drop on as beside it, the
    /// buttons clear of the curve of the rim, and names and thumbnails near the other rim.
    private static let trayGap: CGFloat = 12, trayAfterDrop: CGFloat = 14, trayEnd: CGFloat = 9
    private static var trayLeading: CGFloat { NotchGlass.isOn ? 7 : 2 }
    /// The buttons at the end of the tray, in one row on glass.
    private static var trayButton: CGFloat { NotchGlass.isOn ? 32 : pinButtonSize }
    private static func trayRow(_ count: Int) -> CGFloat { CGFloat(count) * trayButton + CGFloat(count - 1) * trayGap }
    private static let trayCell: CGFloat = 56
    private static let trayDrop: CGFloat = 86

    /// Files stop short of the box to drop on while the shelf is not yet as wide as they need.
    private var trayFilesEnd: CGFloat { trayDropRect.minX - 8 }

    /// The part of the open shelf that files show in. With more than it holds, they scroll under it.
    private var trayWindow: NSRect {
        let all = Self.trayLeading + CGFloat(Self.placesShown) * (Self.trayCell + 5) - 5
        // Starting far enough in that a file scrolled past leaves no sliver behind.
        let start = max(0, Self.trayLeading - 3)
        return NSRect(x: start, y: 0, width: max(0, min(trayFilesEnd, all) - start), height: bounds.height)
    }
    private var trayScroll: CGFloat = 0
    private var trayRoom: CGFloat { CGFloat(max(0, places.count - Self.placesShown)) * (Self.trayCell + 5) }

    private func scrollFiles(to target: CGFloat) {
        trayScroll = min(max(0, target), trayRoom)
        recomputeChipRects()
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard presentation == .tray, trayRoom > 0 else { return super.scrollWheel(with: event) }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas {
            scrollFiles(to: trayScroll - sideways)
        } else if sideways != 0 {
            // A wheel that moves in notches goes a file at a time.
            let at = trayScroll / (Self.trayCell + 5)
            scrollFiles(to: (sideways < 0 ? floor(at) + 1 : ceil(at) - 1) * (Self.trayCell + 5))
        }
        // Something else is under the pointer now.
        mouseMoved(with: event)
    }

    private var trayDropRect: NSRect {
        let after = NotchGlass.isOn ? Self.trayEnd + Self.trayRow(items.isEmpty ? 2 : 3) + Self.trayAfterDrop : Self.trayButton + 10
        let above: CGFloat = NotchGlass.isOn ? Self.trayGap : 6
        return NSRect(x: bounds.width - after - Self.trayDrop, y: above, width: Self.trayDrop, height: bounds.height - above * 2)
    }

    private func drawTile() {
        NotchTile.flipped(in: bounds) {
            var state = NotchTile.State()
            state.hover = isDragOver || isFlashingAccent ? 1 : lights[-2]
            NotchTile.draw(notchReadout, in: bounds, look: NotchLook.current, state: state)
        }
        // On glass, the module's own outline shows that files can be dropped.
        guard isDragOver, !NotchGlass.isOn else { return }
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: NotchTile.radius - 1, yRadius: NotchTile.radius - 1)
        outline.lineWidth = 1.5
        outline.setLineDash([5, 4], count: 2, phase: 0)
        NotchPalette.current.rim.setStroke()
        outline.stroke()
    }

    private func drawTray() {
        NSGraphicsContext.saveGraphicsState()
        let window = trayWindow
        window.clip()
        for (place, cell) in chipRects.enumerated() where places.indices.contains(place) && cell.intersects(window) {
            let lit = lights[place]
            if lit > 0 {
                NSColor(white: 1, alpha: 0.10 * lit).setFill()
                NSBezierPath(roundedRect: cell, xRadius: 10, yRadius: 10).fill()
            }
            NotchTile.flipped(in: bounds) {
                let top = bounds.height - cell.maxY
                let side: CGFloat = NotchGlass.isOn ? 3 : 6
                let sheet = NSRect(x: cell.minX + side, y: top + 5, width: cell.width - side * 2, height: 50)
                if places[place].isPile {
                    drawPile(places[place], in: sheet)
                } else {
                    NotchTile.drawSheet(Self.thumbnail(for: items[places[place].indices[0]]), in: sheet, degrees: [-4, 2, -1][place % 3] * Double(1 - lit))
                }
                NotchTile.text(places[place].name, .systemFont(ofSize: 10.5, weight: .medium), NotchPieceColors.text,
                               in: NSRect(x: cell.minX + 1, y: top + cell.height - 16, width: cell.width - 2, height: 14), align: .center)
                if lit > 0 {
                    NotchTile.logo("xmark.circle.fill", in: NSRect(x: cell.maxX - 16, y: top + 1, width: 15, height: 15), color: NSColor(white: 1, alpha: lit))
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        // A small arrow at an end with more beyond it, level with the pictures.
        if let first = chipRects.first {
            if trayScroll > 0.5 { drawMoreArrow("chevron.left", at: NSPoint(x: 0, y: first.maxY - 30)) }
            if trayScroll < trayRoom - 0.5 { drawMoreArrow("chevron.right", at: NSPoint(x: window.maxX - 5, y: first.maxY - 30)) }
        }
        // In Liquid Glass it is an empty place like any other on the notch: a soft fill and no
        // outline, with its sign and words quieter than the files'.
        let glass = NotchGlass.isOn
        let held = isDragOver || isFlashingAccent
        let rim = glass ? NSColor.white : NotchPalette.current.rim
        let drop = trayDropRect
        let outline = NSBezierPath(roundedRect: drop, xRadius: glass ? 16 : 13, yRadius: glass ? 16 : 13)
        rim.withAlphaComponent(held ? 0.30 : glass ? 0.17 : 0.12).setFill()
        outline.fill()
        if !glass {
            rim.withAlphaComponent(isDragOver ? 1 : 0.75).setStroke()
            outline.lineWidth = isDragOver ? 2 : 1.5
            outline.setLineDash([5, 4], count: 2, phase: 0)
            outline.stroke()
        }
        let ink = glass && !held ? rim.withAlphaComponent(0.85) : rim
        NotchTile.flipped(in: bounds) {
            let top = bounds.height - drop.maxY
            NotchTile.logo(isFlashingAccent ? "checkmark.circle.fill" : glass ? "tray.and.arrow.down" : "tray.and.arrow.down.fill",
                           in: NSRect(x: drop.midX - 14, y: top + drop.height / 2 - 26, width: 28, height: 28), color: ink)
            NotchTile.text(isFlashingAccent ? "Added" : glass ? "Drop Here" : "Drop here", .systemFont(ofSize: 11.5, weight: .medium), glass ? ink : NotchPieceColors.text,
                           in: NSRect(x: drop.minX, y: top + drop.height / 2 + 9, width: drop.width, height: 16), align: .center)
        }
    }

    /// Three of a pile's files, stacked, with how many there are.
    private func drawPile(_ place: Place, in sheet: NSRect) {
        let top = place.indices.suffix(3)
        for (order, index) in top.enumerated() {
            let layer = order + 3 - top.count
            let frame = NSRect(x: sheet.midX - 17 + [-4, 4, 0][layer], y: sheet.minY + [1, 2, 6][layer], width: 34, height: 40)
            NotchTile.drawSheet(Self.thumbnail(for: items[index]), in: frame, degrees: [-12, 11, -1][layer])
        }
        let count = "\(place.indices.count)"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        let width = max(17, ceil((count as NSString).size(withAttributes: [.font: font]).width) + 9)
        let badge = NSRect(x: min(sheet.maxX + 2, sheet.midX + 26) - width, y: sheet.maxY - 14, width: width, height: 15)
        let pill = NSBezierPath(roundedRect: badge, xRadius: 7.5, yRadius: 7.5)
        NSColor(white: 0.08, alpha: 0.94).setFill()
        pill.fill()
        NSColor(white: 1, alpha: 0.55).setStroke()
        pill.lineWidth = 0.75
        pill.stroke()
        NotchTile.text(count, font, .white, in: NSRect(x: badge.minX, y: badge.minY + 1, width: badge.width, height: 13), align: .center)
    }

    private func drawMoreArrow(_ symbol: String, at point: NSPoint) {
        let circle = NSRect(x: point.x, y: point.y - 7, width: 14, height: 14)
        NSColor(white: 0.08, alpha: 0.88).setFill()
        NSBezierPath(ovalIn: circle).fill()
        NotchTile.flipped(in: bounds) {
            NotchTile.logo(symbol, in: NSRect(x: circle.midX - 4, y: bounds.height - circle.midY - 4, width: 8, height: 8), color: .white)
        }
    }

    /// Where something sits on the shelf: one item, or a pile of files that came in together.
    private struct Place {
        let indices: [Int]
        let name: String
        /// The folder all of a pile's files are in, if it is one folder.
        var folder: String?
        var isPile: Bool { indices.count > 1 }
        var title: String { NotchFileShelfView.pileTitle(indices.count, folder) }
    }
    private static func pileTitle(_ count: Int, _ folder: String?) -> String {
        (count == 1 ? "1 file" : "\(count) files") + (folder.map { " from \($0)" } ?? "")
    }
    /// The folder all of these files are in, if it is one folder.
    private static func folder(of files: [NotchShelfItem]) -> String? {
        let parents = Set(files.map { $0.fileURL?.deletingLastPathComponent().path ?? "" })
        return parents.count == 1 ? parents.first.map { ($0 as NSString).lastPathComponent } : nil
    }
    private var places: [Place] = []
    var placeCount: Int { places.count }

    private func makePlaces() {
        var groups: [[Int]] = []
        var groupOfPile: [UUID: Int] = [:]
        for (index, item) in items.enumerated() {
            let pile = store.piles[item.id]
            if let pile, let group = groupOfPile[pile] {
                groups[group].append(index)
            } else {
                if let pile { groupOfPile[pile] = groups.count }
                groups.append([index])
            }
        }
        places = groups.map { indices in
            guard indices.count > 1 else { return Place(indices: indices, name: items[indices[0]].displayName) }
            let folder = Self.folder(of: indices.map { items[$0] })
            return Place(indices: indices, name: folder ?? "\(indices.count) files", folder: folder)
        }
    }

    private(set) var items: [NotchShelfItem] = [] {
        didSet {
            makePlaces()
            // Something new is shown at once, at the right-hand end.
            let known = Set(oldValue.map(\.id))
            trayScroll = items.allSatisfy { known.contains($0.id) } ? min(trayScroll, trayRoom) : trayRoom
            chipRects = []
            shownPlaces = []
            overflowBadgeRect = nil
            hiddenPlaces = []
            isOverflowHovered = false
            if let hovered = hoveredPlace, !places.indices.contains(hovered) {
                hoveredPlace = nil
            }
            invalidateIntrinsicContentSize()
            needsLayout = true
            needsDisplay = true
            if !isMirroringStore { store.setItems(items, from: self) }
            updatePileGrid()
            onItemsDidChange?(items.count)
        }
    }

    private var isMirroringStore = false
    private var storeObserver: NSObjectProtocol?
    private var thumbnailObserver: NSObjectProtocol?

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
    private var hoveredPlace: Int? {
        didSet {
            if hoveredPlace != oldValue {
                needsDisplay = true
                if let oldValue { lights.set(oldValue, false) }
                if let hoveredPlace { lights.set(hoveredPlace, true) }
            }
        }
    }

    private var chipRects: [NSRect] = []
    private var shownPlaces: [Int] = []
    private var overflowBadgeRect: NSRect?
    private var hiddenPlaces: [Int] = []
    private var isOverflowHovered = false {
        didSet {
            if isOverflowHovered != oldValue {
                needsDisplay = true
                lights.set(-1, isOverflowHovered)
            }
        }
    }
    private var pendingPlace: Int?
    private var pendingDragStart: NSPoint?
    private var draggedIDs: Set<UUID> = []
    private let store: NotchShelfStore
    private var notchOpenObserver: NSObjectProtocol?

    internal var debugChipRects: [NSRect] { chipRects }
    internal var debugOverflowBadgeRect: NSRect? { overflowBadgeRect }
    internal var debugDisplayedItemNames: [String] {
        shownPlaces.compactMap { places.indices.contains($0) ? places[$0].name : nil }
    }
    internal var debugPlaceNames: [String] { places.map(\.name) }
    internal var debugPlaceTitles: [String] { places.map(\.title) }
    internal var debugStatus: String? { statusBadgeText }
    internal var debugToolsButtonMinX: CGFloat { toolsButton.frame.minX }

    private let pinButton = ShelfActionButton()
    private let recentButton = ShelfActionButton()
    private let toolsButton = ShelfActionButton()
    private var recentPopover: NSPopover?
    private var quickLookPopover: NSPopover?
    private var quickLookItemID: UUID?
    private var pilePopover: NSPopover?
    private weak var pileGrid: NotchShelfPilePopoverVC?
    /// The press that closed a pile's pop-up, which must not open it again.
    private var pileClosed: (pile: UUID, at: TimeInterval)?
    private var pressedOpenPile = false
    private let recentScanQueue = DispatchQueue(label: "nz.caylum.brim.shelfRecent", qos: .userInitiated)
    private var recentScanGeneration: UInt = 0
    private var statusBadgeText: String?
    private var statusResetWorkItem: DispatchWorkItem?
    private var screenshotWatchSource: DispatchSourceFileSystemObject?
    private var screenshotWatchDirectory: URL?
    /// Opening the folder waits while macOS asks about the Desktop, so it has a queue of its own.
    /// Concurrent, so a folder that is still waiting never holds back another.
    private let screenshotOpenQueue = DispatchQueue(label: "nz.caylum.brim.shelfWatchOpen", qos: .utility, attributes: .concurrent)
    private var screenshotWatchGeneration: UInt = 0
    /// Folders being opened, each with the generation that still wants it.
    private var pendingScreenshotOpens: [String: UInt] = [:]
    var screenshotFolder: () -> URL = NotchRecentScanner.screenshotFolderURL
    var openScreenshotFolder: (String) -> Int32 = { open($0, O_EVTONLY) }
    private var pendingScreenshotScanWorkItem: DispatchWorkItem?
    private var knownScreenshotNames: Set<String> = []

    init(frame frameRect: NSRect, store: NotchShelfStore = NotchShelfStore()) {
        self.store = store
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes(Self.acceptedTypes)
        mirrorStoreItems()
        storeObserver = NotificationCenter.default.addObserver(
            forName: NotchShelfStore.itemsDidChangeNotification,
            object: store,
            queue: nil
        ) { [weak self] note in
            guard let self, note.userInfo?["sender"] as? ObjectIdentifier != ObjectIdentifier(self) else { return }
            self.mirrorStoreItems()
        }

        thumbnailObserver = NotificationCenter.default.addObserver(forName: NotchShelfThumbnails.didLoad, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.presentation != .bar else { return }
            self.needsDisplay = true
        }

        pinButton.title = ""
        pinButton.isBordered = false
        pinButton.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Pin clipboard to shelf")
        pinButton.glassImage = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Pin clipboard to shelf")
        pinButton.toolTip = "Pin current clipboard item to shelf"
        pinButton.target = self
        pinButton.action = #selector(pinClipboardAction)
        pinButton.setAccessibilityLabel("Pin clipboard to shelf")
        addSubview(pinButton)

        recentButton.title = ""
        recentButton.isBordered = false
        recentButton.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: "Recent Files")
        recentButton.toolTip = "Recent Files"
        recentButton.target = self
        recentButton.action = #selector(toggleRecentPopoverAction)
        recentButton.setAccessibilityLabel("Recent Files")
        addSubview(recentButton)

        toolsButton.title = ""
        toolsButton.isBordered = false
        toolsButton.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: "File actions")
        // Glass: the filled wand, which weighs as much as the two beside it.
        toolsButton.glassImage = NSImage(systemSymbolName: "wand.and.stars.inverse", accessibilityDescription: "File actions")
        toolsButton.toolTip = "More actions for these files"
        toolsButton.target = self
        toolsButton.action = #selector(openSmartActionsMenu(_:))
        toolsButton.setAccessibilityLabel("File actions")
        toolsButton.isHidden = true
        addSubview(toolsButton)

        setContentHuggingPriority(.required, for: .vertical)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        // Lazily prune expired shelf items whenever the notch opens (0% idle CPU, zero polling timer).
        notchOpenObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("StudioSimulatorDidOpen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pruneExpiredItemsIfNeeded()
        }
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func mirrorStoreItems() {
        isMirroringStore = true
        items = store.items
        isMirroringStore = false
    }

    deinit {
        if let storeObserver { NotificationCenter.default.removeObserver(storeObserver) }
        if let thumbnailObserver { NotificationCenter.default.removeObserver(thumbnailObserver) }
        if let observer = notchOpenObserver {
            NotificationCenter.default.removeObserver(observer)
            notchOpenObserver = nil
        }
        recentScanGeneration &+= 1
        screenshotWatchSource?.cancel()
        screenshotWatchSource = nil
        screenshotWatchDirectory = nil
        if let pop = recentPopover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        if let pop = quickLookPopover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        if let pop = pilePopover {
            NotchPopoverRegistry.shared.unregister(pop)
            pop.delegate = nil
            pop.close()
        }
        flashWorkItem?.cancel()
        flashWorkItem = nil
        statusResetWorkItem?.cancel()
        statusResetWorkItem = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window is StudioSimulator, presentation != .tray {
            startScreenshotWatcher()
        } else {
            stopScreenshotWatcher()
        }
    }

    func startScreenshotWatcher() {
        let folder = screenshotFolder()
        if screenshotWatchSource != nil,
           screenshotWatchDirectory?.standardizedFileURL == folder.standardizedFileURL {
            return
        }
        stopScreenshotWatcher()

        let key = folder.standardizedFileURL.path
        let generation = screenshotWatchGeneration
        let isOpening = pendingScreenshotOpens[key] != nil
        pendingScreenshotOpens[key] = generation
        guard !isOpening else { return }

        let openFolder = openScreenshotFolder
        screenshotOpenQueue.async { [weak self] in
            let fd = openFolder(folder.path)
            // Listed before watching, so files already there are never added to the shelf.
            let existing = fd >= 0 ? Self.currentDirectoryEntryNames(in: folder) : []
            DispatchQueue.main.async {
                guard let self, self.pendingScreenshotOpens.removeValue(forKey: key) == self.screenshotWatchGeneration else {
                    if fd >= 0 { close(fd) }
                    return
                }
                if fd >= 0 { self.watchScreenshots(in: folder, descriptor: fd, existing: existing) }
            }
        }
    }

    private func watchScreenshots(in folder: URL, descriptor fd: Int32, existing: Set<String>) {
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: .write,
            queue: recentScanQueue
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            self.scheduleScreenshotFolderScan(in: folder, source: source)
        }
        source.setCancelHandler {
            close(fd)
        }

        screenshotWatchDirectory = folder
        screenshotWatchSource = source
        // The baseline goes on the serial recentScanQueue before the source can report anything.
        recentScanQueue.async { [weak self, weak source] in
            guard let self, let source, !source.isCancelled else { return }
            self.knownScreenshotNames = existing
        }
        source.resume()
    }

    func stopScreenshotWatcher() {
        screenshotWatchGeneration &+= 1
        let oldSource = screenshotWatchSource
        screenshotWatchSource = nil
        screenshotWatchDirectory = nil
        oldSource?.cancel()
        guard oldSource != nil else { return }
        recentScanQueue.async { [weak self] in
            self?.pendingScreenshotScanWorkItem?.cancel()
            self?.pendingScreenshotScanWorkItem = nil
        }
    }

#if STUDIO_SELF_TEST
    var debugIsWatchingScreenshots: Bool { screenshotWatchSource != nil }
    var debugRecentScanQueue: DispatchQueue { recentScanQueue }
    var debugKnownScreenshotNames: Set<String> { recentScanQueue.sync { knownScreenshotNames } }
#endif

    private func scheduleScreenshotFolderScan(in folder: URL, source: DispatchSourceFileSystemObject) {
        pendingScreenshotScanWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self, weak source] in
            guard let self, let source, !source.isCancelled else { return }
            self.pendingScreenshotScanWorkItem = nil
            self.scanForNewScreenshots(in: folder, source: source)
        }
        pendingScreenshotScanWorkItem = work
        recentScanQueue.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private static let screenshotResourceKeys: Set<URLResourceKey> = [
        .contentModificationDateKey,
        .addedToDirectoryDateKey,
        .isRegularFileKey,
        .isHiddenKey,
        .fileSizeKey,
    ]

    private static func currentDirectoryEntryNames(in folder: URL) -> Set<String> {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }
        return Set(urls.map(\.lastPathComponent))
    }

    private func scanForNewScreenshots(in folder: URL, source: DispatchSourceFileSystemObject) {
        guard !source.isCancelled else { return }
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Array(Self.screenshotResourceKeys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return
        }

        let now = Date()
        var currentNames = Set<String>()
        var candidates: [(url: URL, date: Date)] = []

        for url in urls {
            let name = url.lastPathComponent
            currentNames.insert(name)
            guard !knownScreenshotNames.contains(name) else { continue }

            let ext = url.pathExtension.lowercased()
            guard NotchFileUtilities.isImageFile(url) || ext == "mov" || ext == "mp4" else { continue }
            guard let values = try? url.resourceValues(forKeys: Self.screenshotResourceKeys),
                  values.isRegularFile == true,
                  values.isHidden != true,
                  (values.fileSize ?? 0) > 0 else {
                continue
            }
            let addedDate = values.addedToDirectoryDate ?? values.contentModificationDate ?? Date.distantPast
            guard now.timeIntervalSince(addedDate) <= 20 else { continue }
            candidates.append((url: url, date: addedDate))
        }

        knownScreenshotNames = currentNames
        guard !candidates.isEmpty, !source.isCancelled else { return }

        candidates.sort { $0.date < $1.date }
        let newURLs = candidates.map(\.url)
        DispatchQueue.main.async { [weak self, weak source] in
            guard let self, let source, !source.isCancelled, self.window is StudioSimulator else { return }
            let shelfItems: [NotchShelfItem] = newURLs.map { url in
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                return .file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)
            }
            if self.addItems(shelfItems, autoAdded: true) {
                self.flashMintConfirmation()
            }
        }
    }

    /// A file is being held over the shelf itself. `isDragOver` also lights it while one is only near.
    private(set) var hasDragOver = false {
        didSet { if oldValue && !hasDragOver { onDragGone?() } }
    }
    var onDragGone: (() -> Void)?

    func forgetHover() { hoveredPlace = nil }

    /// Lights up the Drop files border when StudioSimulator detects a file dragged near the top edge.
    func setDragHighlight(_ active: Bool) {
        isDragOver = active
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        if presentation == .tile { return NSSize(width: NotchTile.size(of: notchReadout, look: NotchLook.current).ideal, height: NotchTile.height) }
        if presentation == .tray { return NSSize(width: Self.trayWidth(count: places.count), height: NotchPieceLayout.trayHeight - 10) }
        let buttonCount: CGFloat = items.isEmpty ? 2 : 3
        let buttonsWidth = buttonCount * Self.pinButtonSize + (buttonCount - 1) * 4
        let pinReserve = Self.pinLeadingGap + buttonsWidth + Self.outerPaddingX
        if items.isEmpty {
            return NSSize(width: 96 + pinReserve, height: Self.barHeight)
        }
        let count = min(places.count, Self.placesShown)
        let chipsTotal = CGFloat(count) * currentChipWidth(forCount: count) + CGFloat(max(0, count - 1)) * Self.chipGap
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
        if presentation != .bar {
            for button in [pinButton, recentButton, toolsButton] { button.isHidden = presentation == .tile }
            toolsButton.isHidden = presentation == .tile || items.isEmpty
            if presentation == .tray && NotchGlass.isOn {
                let shown = items.isEmpty ? [pinButton, recentButton] : [pinButton, recentButton, toolsButton]
                var x = bounds.width - Self.trayEnd - Self.trayRow(shown.count)
                for button in shown {
                    button.frame = NSRect(x: x, y: (bounds.height - Self.trayButton) / 2, width: Self.trayButton, height: Self.trayButton)
                    x += Self.trayButton + Self.trayGap
                }
                recomputeChipRects()
                return
            }
            let side = presentation == .tray ? Self.trayButton : Self.pinButtonSize
            let x = bounds.width - side - 3
            let gap: CGFloat = 4
            let count: CGFloat = items.isEmpty ? 2 : 3
            let top = (bounds.height + count * (side + gap) - gap) / 2 - side
            for (index, button) in [pinButton, recentButton, toolsButton].enumerated() {
                button.frame = NSRect(x: x, y: top - CGFloat(index) * (side + gap), width: side, height: side)
            }
            recomputeChipRects()
            return
        }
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
        guard !items.isEmpty, presentation != .tile else {
            chipRects = []
            shownPlaces = []
            overflowBadgeRect = nil
            hiddenPlaces = []
            return
        }
        if presentation == .tray {
            overflowBadgeRect = nil
            hiddenPlaces = []
            shownPlaces = Array(places.indices)
            // A taller tray keeps its files in the middle of it.
            let tall = NotchGlass.isOn ? min(bounds.height - 6, 78) : bounds.height - 6
            chipRects = places.indices.map {
                NSRect(x: Self.trayLeading + CGFloat($0) * (Self.trayCell + 5) - trayScroll, y: (bounds.height - tall) / 2, width: Self.trayCell, height: tall)
            }
            return
        }
        let trailingAnchor = toolsButton.isHidden ? recentButton.frame.minX : toolsButton.frame.minX
        let maxRight = max(Self.outerPaddingX, trailingAnchor - Self.pinLeadingGap)
        let available = max(0, maxRight - Self.outerPaddingX)
        let y = (bounds.height - Self.chipHeight) / 2
        let count = places.count
        let idealWidth = currentChipWidth(forCount: count)

        let regularGapTotal = CGFloat(max(0, count - 1)) * Self.chipGap
        let tightGapTotal = CGFloat(max(0, count - 1)) * Self.tightChipGap

        if available >= CGFloat(count) * Self.minChipWidth + regularGapTotal {
            let fittedWidth = min(idealWidth, (available - regularGapTotal) / CGFloat(count))
            layoutAllChips(width: fittedWidth, gap: Self.chipGap, y: y, maxRight: maxRight)
            return
        }

        if available >= CGFloat(count) * Self.minChipWidth + tightGapTotal {
            let fittedWidth = min(idealWidth, (available - tightGapTotal) / CGFloat(count))
            layoutAllChips(width: fittedWidth, gap: Self.tightChipGap, y: y, maxRight: maxRight)
            return
        }

        // Not all items fit at minChipWidth: reserve a compact +N overflow badge on the left
        // and display the newest k items right next to the trailing action buttons.
        guard available > 0 else {
            chipRects = []
            shownPlaces = []
            overflowBadgeRect = nil
            hiddenPlaces = Array(places.indices)
            return
        }

        // Wider for a number of three figures.
        let widestBadge = count > 99 ? Self.overflowBadgeWidth + 8 : Self.overflowBadgeWidth
        let remainingAfterBadge = available - widestBadge
        let fitRegular = max(0, Int(floor(remainingAfterBadge / (Self.minChipWidth + Self.chipGap))))
        let fitTight = max(0, Int(floor(remainingAfterBadge / (Self.minChipWidth + Self.tightChipGap))))
        let useGap: CGFloat = (fitRegular >= 1 && fitRegular >= fitTight) ? Self.chipGap : Self.tightChipGap
        let maxFit = useGap == Self.chipGap ? fitRegular : fitTight

        guard maxFit >= 1 else {
            let badgeWidth = min(widestBadge, available)
            overflowBadgeRect = NSRect(x: Self.outerPaddingX, y: y, width: badgeWidth, height: Self.chipHeight)
            chipRects = []
            shownPlaces = []
            hiddenPlaces = Array(places.indices)
            return
        }

        let visibleCount = min(count - 1, maxFit)
        let hiddenCount = count - visibleCount
        let badgeWidth = widestBadge
        let badgeRect = NSRect(
            x: Self.outerPaddingX,
            y: y,
            width: min(badgeWidth, max(0, maxRight - Self.outerPaddingX)),
            height: Self.chipHeight
        )
        let chipAreaStart = badgeRect.maxX + useGap
        let chipAreaWidth = max(0, maxRight - chipAreaStart)
        let chipGapTotal = CGFloat(max(0, visibleCount - 1)) * useGap
        let visibleIdeal = currentChipWidth(forCount: visibleCount)
        let fittedWidth = min(visibleIdeal, max(0, (chipAreaWidth - chipGapTotal) / CGFloat(visibleCount)))

        var rects: [NSRect] = []
        var visibleIndices: [Int] = []
        var x = chipAreaStart
        for idx in hiddenCount..<count {
            let clampedWidth = min(fittedWidth, max(0, maxRight - x))
            rects.append(NSRect(x: x, y: y, width: clampedWidth, height: Self.chipHeight))
            visibleIndices.append(idx)
            x += clampedWidth + useGap
        }

        overflowBadgeRect = badgeRect
        hiddenPlaces = Array(0..<hiddenCount)
        shownPlaces = visibleIndices
        chipRects = rects
    }

    private func layoutAllChips(width: CGFloat, gap: CGFloat, y: CGFloat, maxRight: CGFloat) {
        var rects: [NSRect] = []
        var indices: [Int] = []
        var x = Self.outerPaddingX
        for idx in places.indices {
            let clampedWidth = min(width, max(0, maxRight - x))
            rects.append(NSRect(x: x, y: y, width: clampedWidth, height: Self.chipHeight))
            indices.append(idx)
            x += clampedWidth + gap
        }
        overflowBadgeRect = nil
        hiddenPlaces = []
        shownPlaces = indices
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

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard presentation == .tile else { return }
        isTileHovered = true
        (window as? StudioSimulator)?.showTileLabel(for: notchReadout, under: self)
    }

    override func mouseMoved(with event: NSEvent) {
        guard presentation != .tile else { return }
        let point = convert(event.locationInWindow, from: nil)
        isOverflowHovered = overflowBadgeRect?.contains(point) == true
        hoveredPlace = isOverflowHovered ? nil : placeIndex(at: point)
        updateToolTip(for: hoveredPlace)
    }

    override func mouseExited(with event: NSEvent) {
        isOverflowHovered = false
        hoveredPlace = nil
        if presentation == .tile {
            isTileHovered = false
            (window as? StudioSimulator)?.hideTileLabel()
            return
        }
        toolTip = items.isEmpty ? "Drop files, links, images, or text snippets" : nil
    }

    private func updateToolTip(for place: Int?) {
        if isOverflowHovered, !hiddenPlaces.isEmpty {
            let hiddenCount = hiddenPlaces.count
            toolTip = "\(hiddenCount) more item\(hiddenCount == 1 ? "" : "s"). Click to see them."
            return
        }
        guard let place, places.indices.contains(place) else {
            toolTip = items.isEmpty ? "Drop files, links, images, or text snippets" : nil
            return
        }
        toolTip = places[place].isPile
            ? "\(places[place].title)\nDrag to take them all out. Click to open."
            : items[places[place].indices[0]].tooltipText
    }

    private func placeIndex(at point: NSPoint) -> Int? {
        if presentation == .tray, !trayWindow.contains(point) { return nil }
        for (slot, rect) in chipRects.enumerated() where rect.contains(point) {
            return shownPlaces.indices.contains(slot) ? shownPlaces[slot] : nil
        }
        return nil
    }

    private func chipRect(forPlace place: Int) -> NSRect? {
        guard let slot = shownPlaces.firstIndex(of: place),
              chipRects.indices.contains(slot) else {
            return nil
        }
        return chipRects[slot]
    }

#if STUDIO_SELF_TEST
    /// Where the first pile is drawn, so that filming can click it.
    var pileRect: NSRect? { places.indices.first { places[$0].isPile }.flatMap(chipRect(forPlace:)) }
#endif

    private func closeBadgeRect(for chipRect: NSRect) -> NSRect {
        if presentation == .tray { return NSRect(x: chipRect.maxX - 18, y: chipRect.maxY - 18, width: 18, height: 18) }
        return barCloseBadgeRect(for: chipRect)
    }

    private func barCloseBadgeRect(for chipRect: NSRect) -> NSRect {
        NSRect(x: chipRect.maxX - 13, y: chipRect.midY - 6, width: 11, height: 12)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        if presentation == .tile { return drawTile() }
        if presentation == .tray {
            if chipRects.count != places.count { recomputeChipRects() }
            drawTray()
            if let statusBadgeText { drawStatusOverlay(statusBadgeText) }
            return
        }
        let pillRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let radius = min(NotchPopoverStyle.controlRadius, pillRect.height / 2)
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
            let needsRecompute = (shownPlaces.isEmpty && overflowBadgeRect == nil)
                || chipRects.count != shownPlaces.count
                || (shownPlaces.count + hiddenPlaces.count != places.count)
            if needsRecompute {
                recomputeChipRects()
            }
            if let badgeRect = overflowBadgeRect, !hiddenPlaces.isEmpty {
                drawOverflowBadge(count: hiddenPlaces.count, in: badgeRect, isHovered: isOverflowHovered)
            }
            for (slot, place) in shownPlaces.enumerated()
            where slot < chipRects.count && places.indices.contains(place) {
                drawChip(places[place], in: chipRects[slot], isHovered: hoveredPlace == place, lit: lights[place])
            }
        }

        if let statusText = statusBadgeText, !statusText.isEmpty {
            drawStatusOverlay(statusText)
        }
    }

    private func drawStatusOverlay(_ text: String) {
        let trailingAnchor = toolsButton.isHidden ? recentButton.frame.minX : toolsButton.frame.minX
        let maxWidth = max(60, trailingAnchor - Self.outerPaddingX - Self.pinLeadingGap)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NotchPopoverStyle.accent,
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let measured = attrStr.size()
        let badgeWidth = min(maxWidth, measured.width + 14)
        let badgeHeight: CGFloat = 18
        let rect = NSRect(
            x: Self.outerPaddingX,
            y: (bounds.height - badgeHeight) / 2,
            width: badgeWidth,
            height: badgeHeight
        )
        let path = NSBezierPath(roundedRect: rect, xRadius: NotchPopoverStyle.microRadius, yRadius: NotchPopoverStyle.microRadius)
        NSColor(white: 0.08, alpha: 0.94).setFill()
        path.fill()
        NotchPopoverStyle.accent.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 0.75
        path.stroke()

        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        var drawAttrs = attrs
        drawAttrs[.paragraphStyle] = para
        let drawStr = NSAttributedString(string: text, attributes: drawAttrs)
        drawStr.draw(in: NSRect(
            x: rect.minX + 7,
            y: rect.midY - measured.height / 2,
            width: max(0, rect.width - 14),
            height: measured.height
        ))
    }

    private func drawOverflowBadge(count: Int, in rect: NSRect, isHovered: Bool) {
        let path = NSBezierPath(roundedRect: rect, xRadius: NotchPopoverStyle.microRadius, yRadius: NotchPopoverStyle.microRadius)
        let accent = NotchPalette.current.rim
        let lit = lights[-1]
        func mixed(_ rest: NSColor, _ under: NSColor) -> NSColor { rest.blended(withFraction: lit, of: under) ?? (isHovered ? under : rest) }
        mixed(NSColor(white: 1.0, alpha: 0.14), accent.withAlphaComponent(0.28)).setFill()
        path.fill()
        mixed(NSColor(white: 1.0, alpha: 0.22), accent.withAlphaComponent(0.75)).setStroke()
        path.lineWidth = 0.75
        path.stroke()

        let text = NSAttributedString(
            string: "+\(count)",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: isHovered ? accent : NSColor(white: 1.0, alpha: 0.90),
            ]
        )
        let size = text.size()
        text.draw(in: NSRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        ))
    }

    private func drawEmptyState() {
        let dropAreaMaxX = max(Self.outerPaddingX, recentButton.frame.minX - Self.pinLeadingGap)
        let contentRect = NSRect(x: Self.outerPaddingX + 4, y: 0, width: dropAreaMaxX - Self.outerPaddingX - 4, height: bounds.height)

        let iconSize: CGFloat = 13
        let labelText = contentRect.width >= 104 ? "Drop a file here" : "Drop files"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: isDragOver ? NotchPopoverStyle.accent : NotchPopoverStyle.primaryText,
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

    private func drawChip(_ place: Place, in rect: NSRect, isHovered: Bool, lit: CGFloat) {
        let item = items[place.indices[0]]
        let chipPath = NSBezierPath(roundedRect: rect, xRadius: NotchPopoverStyle.microRadius, yRadius: NotchPopoverStyle.microRadius)
        let topAlpha = 0.14 + 0.10 * lit
        let bottomAlpha = 0.08 + 0.07 * lit
        NSGradient(
            starting: NSColor(white: 1.0, alpha: topAlpha),
            ending: NSColor(white: 1.0, alpha: bottomAlpha)
        )?.draw(in: chipPath, angle: 90)
        NSColor(white: 1.0, alpha: 0.16 + 0.18 * lit).setStroke()
        chipPath.lineWidth = 0.75
        chipPath.stroke()

        let showText = rect.width >= 44
        let iconSize: CGFloat = 14
        let iconX = showText ? rect.minX + 4 : rect.midX - iconSize / 2
        let iconRect = NSRect(x: iconX, y: rect.midY - iconSize / 2, width: iconSize, height: iconSize)
        if place.isPile && !showText {
            // Too narrow for both, so a pile says how many it holds.
            NotchTile.flipped(in: bounds) {
                NotchTile.text("\(place.indices.count)", .monospacedDigitSystemFont(ofSize: 9, weight: .bold), .white,
                               in: NSRect(x: rect.minX, y: bounds.height - rect.midY - 6, width: rect.width, height: 12), align: .center)
            }
        } else {
            drawIcon(item.icon, in: iconRect)
        }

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
                let str = NSAttributedString(string: place.isPile ? "\(place.indices.count)" : item.displayName, attributes: attrs)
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
        guard addItems(extracted) else { return false }
        flashMintConfirmation()
        return true
    }

    /// Adds what fits. A full shelf drops its own auto-added screenshots to make
    /// room, but never a file the user put there. Returns false if any were refused.
    @discardableResult
    func addItems(_ newItems: [NotchShelfItem], autoAdded: Bool = false) -> Bool {
        guard !newItems.isEmpty else { return true }
        pruneExpiredItemsIfNeeded()
        NotchPopoverRegistry.shared.recordFileActivity()
        let now = Date()
        // Those that leave are emptied, not removed, so that one pass does for hundreds of files.
        var slots: [NotchShelfItem?] = items
        var found: [NotchShelfItem.Key: [Int]] = [:]
        for (index, item) in items.enumerated() { found[item.key, default: []].append(index) }
        var count = items.count
        var images = items.filter(\.isPastedImage).count
        // Where the screenshots are, the oldest first.
        var screenshots = items.indices.filter { store.isAutoAdded(items[$0].id) }
        var screenshotCount = screenshots.count
        var oldest = 0
        var refused = 0
        func leave(_ index: Int) {
            guard let old = slots[index] else { return }
            store.removeTimestamp(for: old.id)
            count -= 1
            if old.isPastedImage { images -= 1 }
            if store.isAutoAdded(old.id) { screenshotCount -= 1 }
            slots[index] = nil
        }
        func dropOldestScreenshot() -> Bool {
            while oldest < screenshots.count, slots[screenshots[oldest]] == nil { oldest += 1 }
            guard oldest < screenshots.count else { return false }
            leave(screenshots[oldest])
            return true
        }
        for item in newItems {
            let key = item.key
            let existing = (found[key] ?? []).filter { slots[$0] != nil }
            let keepsUserFile = autoAdded && existing.contains { !store.isAutoAdded(slots[$0]!.id) }
            if keepsUserFile { continue }
            if existing.isEmpty {
                if item.isPastedImage && images >= Self.maxPastedImages || count >= Self.maxItems && !dropOldestScreenshot() {
                    refused += 1
                    continue
                }
            }
            existing.forEach(leave)
            if autoAdded && screenshotCount >= Self.maxScreenshots { _ = dropOldestScreenshot() }
            found[key] = [slots.count]
            if autoAdded {
                screenshots.append(slots.count)
                screenshotCount += 1
            }
            slots.append(item)
            count += 1
            if item.isPastedImage { images += 1 }
            store.recordStaged(item.id, at: now, autoAdded: autoAdded)
        }
        let updated = slots.compactMap { $0 }
        // Files dropped together are a pile, to be taken back out in one drag.
        if !autoAdded {
            let kept = Set(updated.map(\.id))
            let dropped = newItems.filter { $0.fileURL != nil && kept.contains($0.id) }.map(\.id)
            if dropped.count > 1 { store.pile(dropped) }
        }
        if updated.map(\.id) != items.map(\.id) { items = updated }
        if refused > 0, !autoAdded {
            NSSound.beep()
            showStatus("Shelf is full")
        }
        return refused == 0
    }

    func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        removeItems([items[index].id])
    }

    private func removePlace(_ place: Int) {
        guard places.indices.contains(place) else { return }
        removeItems(Set(places[place].indices.map { items[$0].id }))
    }

    func removeItems(_ ids: Set<UUID>) {
        for id in ids { store.removeTimestamp(for: id) }
        if let shown = quickLookItemID, ids.contains(shown) {
            quickLookPopover?.performClose(nil)
        }
        items = items.filter { !ids.contains($0.id) }
        hoveredPlace = nil
    }

    func replaceFileItem(id: UUID, with newURL: URL) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let icon = NSWorkspace.shared.icon(forFile: newURL.path)
        icon.size = NSSize(width: 16, height: 16)
        var updated = items
        updated[idx] = .file(id: id, url: newURL, icon: icon, displayName: newURL.lastPathComponent)
        items = updated
    }

    @objc func clearAll() {
        quickLookPopover?.performClose(nil)
        quickLookItemID = nil
        pilePopover?.performClose(nil)
        store.clearTimestamps()
        items = []
        hoveredPlace = nil
    }

    @discardableResult
    private func pruneExpiredItemsIfNeeded() -> Int {
        guard store.autoExpire24h, !items.isEmpty else { return 0 }
        let kept = store.pruneExpired(from: items)
        let removedCount = items.count - kept.count
        if removedCount > 0 {
            if let qid = quickLookItemID, !kept.contains(where: { $0.id == qid }) {
                quickLookPopover?.performClose(nil)
                quickLookItemID = nil
            }
            items = kept
            showStatus("Expired \(removedCount) item\(removedCount == 1 ? "" : "s")")
        }
        return removedCount
    }

    private func showStatus(_ text: String, duration: TimeInterval = 2.2) {
        statusResetWorkItem?.cancel()
        statusBadgeText = text
        needsDisplay = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.statusBadgeText = nil
            self.statusResetWorkItem = nil
            self.needsDisplay = true
        }
        statusResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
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

    override func accessibilityPerformPress() -> Bool {
        if let notch = window as? StudioSimulator, notch.selectsInsteadOfActing(self) { return true }
        guard presentation == .tile, let onOpenTray else { return super.accessibilityPerformPress() }
        onOpenTray()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        if presentation == .tile { return }
        let point = convert(event.locationInWindow, from: nil)
        if let badgeRect = overflowBadgeRect, badgeRect.contains(point), !hiddenPlaces.isEmpty {
            pendingPlace = nil
            pendingDragStart = nil
            openOverflowMenu(relativeTo: badgeRect)
            return
        }
        guard let place = placeIndex(at: point), let rect = chipRect(forPlace: place) else {
            pendingPlace = nil
            pendingDragStart = nil
            return
        }
        let closeRect = rect.width >= 44
            ? closeBadgeRect(for: rect)
            : NSRect(x: rect.maxX - 11, y: rect.maxY - 11, width: 11, height: 11)
        if hoveredPlace == place && closeRect.contains(point) {
            removePlace(place)
            pendingPlace = nil
            pendingDragStart = nil
            return
        }
        pendingPlace = place
        pendingDragStart = point
        // The pop-up is transient, so this press may have closed it already.
        let pile = places[place].isPile ? store.piles[items[places[place].indices[0]].id] : nil
        pressedOpenPile = pile.map { pile in
            pilePopover?.isShown == true && pileGrid?.pile == pile || pileClosed?.pile == pile && pileClosed?.at == event.timestamp
        } ?? false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let place = pendingPlace,
              let start = pendingDragStart,
              places.indices.contains(place) else {
            return
        }
        let current = convert(event.locationInWindow, from: nil)
        let dx = current.x - start.x
        let dy = current.y - start.y
        guard hypot(dx, dy) >= Self.dragThreshold else { return }

        NotchPopoverRegistry.shared.recordFileActivity()
        pendingPlace = nil
        pendingDragStart = nil

        let dragging = draggingItems(forPlace: place, at: current)
        guard !dragging.isEmpty else { return }
        let session = beginDraggingSession(with: dragging, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    /// What a drag from this place carries, noted so that it can be cleared afterwards. A pile
    /// gives one for each file that is still there, and only the first has a picture, so that
    /// hundreds cost little.
    func draggingItems(forPlace place: Int, at point: NSPoint) -> [NSDraggingItem] {
        guard places.indices.contains(place) else { return [] }
        let held = places[place].indices.map { items[$0] }
        let writers: [NSPasteboardWriting]
        let preview: NSImage
        if places[place].isPile {
            let urls = filesStillThere(held)
            guard !urls.isEmpty else { return [] }
            writers = urls.map { $0 as NSURL }
            preview = renderDragPreview(urls.count == 1 ? "1 file" : "\(urls.count) files", icon: held[0].icon)
        } else {
            writers = [held[0].pasteboardWriter]
            preview = renderDragPreview(held[0].displayName, icon: held[0].icon)
        }
        draggedIDs = Set(held.map(\.id))
        let frame = NSRect(x: point.x - preview.size.width / 2, y: point.y - preview.size.height / 2,
                           width: preview.size.width, height: preview.size.height)
        return writers.enumerated().map { index, writer in
            let item = NSDraggingItem(pasteboardWriter: writer)
            item.setDraggingFrame(frame, contents: index == 0 ? preview : nil)
            return item
        }
    }

    /// The files that are still where they were, saying how many are not.
    func filesStillThere(_ held: [NotchShelfItem]) -> [URL] {
        let urls = held.compactMap(\.fileURL).filter { FileManager.default.fileExists(atPath: $0.path) }
        let moved = held.count - urls.count
        if moved > 0 { showStatus(moved == 1 ? "1 file has moved" : "\(moved) files have moved") }
        if urls.isEmpty { NSSound.beep() }
        return urls
    }

    override func mouseUp(with event: NSEvent) {
        if presentation == .tile {
            if bounds.contains(convert(event.locationInWindow, from: nil)) { onOpenTray?() }
            return
        }
        let clicked = pendingPlace
        pendingPlace = nil
        pendingDragStart = nil
        guard let place = clicked,
              places.indices.contains(place),
              let rect = chipRect(forPlace: place) else {
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard rect.insetBy(dx: -4, dy: -4).contains(point) else { return }
        if places[place].isPile {
            guard let pile = store.piles[items[places[place].indices[0]].id] else { return }
            if pressedOpenPile { pilePopover?.performClose(nil) } else { openPile(pile) }
        } else {
            openQuickLookPopover(forItemAt: places[place].indices[0])
        }
    }

    // MARK: Piles

    /// What can be done with a pile as one.
    func pileMenu(forPlace place: Int) -> NSMenu {
        let menu = NSMenu()
        addPileEntries(place, to: menu)
        return menu
    }

    private func addPileEntries(_ place: Int, to menu: NSMenu) {
        guard places.indices.contains(place), places[place].isPile,
              let pile = store.piles[items[places[place].indices[0]].id] else { return }
        addEntries(for: pile, to: menu, opens: true)
    }

    /// The same entries for the menu in a pile's grid, which is open already.
    func openPileMenu(_ pile: UUID) -> NSMenu {
        let menu = NSMenu()
        addEntries(for: pile, to: menu, opens: false)
        return menu
    }

    private func addEntries(for pile: UUID, to menu: NSMenu, opens: Bool) {
        let files = pileFiles(pile)
        guard !files.isEmpty else { return }
        menu.addItem(withTitle: Self.pileTitle(files.count, Self.folder(of: files)), action: nil, keyEquivalent: "").isEnabled = false
        func add(_ title: String, _ action: Selector, _ symbol: String) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.representedObject = pile
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if opens { add("Open", #selector(openPileAction(_:)), "arrow.up.forward.square") }
        add("Show in Finder", #selector(showPileInFinderAction(_:)), "folder")
        add("Copy All", #selector(copyPileAction(_:)), "doc.on.doc")
        add("AirDrop All", #selector(airDropPileAction(_:)), "antenna.radiowaves.left.and.right")
        if files.count <= 20 {
            add("Show Separately", #selector(showPileSeparatelyAction(_:)), "square.grid.2x2")
        }
        menu.addItem(.separator())
        add("Remove All", #selector(removePileAction(_:)), "trash")
    }

    private func pileEntry(_ place: Int) -> NSMenuItem {
        let entry = NSMenuItem(title: places[place].title, action: nil, keyEquivalent: "")
        entry.image = NSImage(systemSymbolName: "square.stack", accessibilityDescription: nil)
        entry.submenu = pileMenu(forPlace: place)
        return entry
    }

    private func pileFiles(_ pile: UUID) -> [NotchShelfItem] {
        items.filter { store.piles[$0.id] == pile }
    }

    private func pileItems(_ sender: NSMenuItem) -> [NotchShelfItem] {
        (sender.representedObject as? UUID).map(pileFiles) ?? []
    }

    /// Opens a pile as a grid, to take single files out of it.
    func openPile(_ pile: UUID) {
        pruneExpiredItemsIfNeeded()
        guard window != nil, let index = items.firstIndex(where: { store.piles[$0.id] == pile }),
              let anchorRect = popoverAnchor(forItemAt: index) else { return }
        recentPopover?.performClose(nil)
        quickLookPopover?.performClose(nil)
        pilePopover?.performClose(nil)

        let grid = makePileGrid(pile)
        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = grid
        grid.hostPopover = pop
        pilePopover = pop
        pop.show(relativeTo: anchorRect, of: self, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .clipboardAndFiles)
    }

    func makePileGrid(_ pile: UUID) -> NotchShelfPilePopoverVC {
        let files = pileFiles(pile)
        let grid = NotchShelfPilePopoverVC(shelf: self, pile: pile, files: files, title: Self.pileTitle(files.count, Self.folder(of: files)))
        grid.close = { [weak self] in self?.pilePopover?.performClose(nil) }
        pileGrid = grid
        return grid
    }

    /// Files can leave an open pile from anywhere. With none left, its grid closes.
    private func updatePileGrid() {
        guard let grid = pileGrid else { return }
        let files = pileFiles(grid.pile)
        if files.isEmpty {
            pileGrid = nil
            grid.close()
        } else {
            grid.show(files, title: Self.pileTitle(files.count, Self.folder(of: files)))
        }
    }

    /// A drag out of a pile's grid, noted like one from the shelf so that it can be cleared afterwards.
    func startDrag(of ids: Set<UUID>) {
        draggedIDs = ids
        NotchPopoverRegistry.shared.recordFileActivity()
    }

    func openPreview(of id: UUID) {
        pruneExpiredItemsIfNeeded()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        openQuickLookPopover(forItemAt: index)
    }

    func showInFinder(_ held: [NotchShelfItem]) {
        let urls = filesStillThere(held)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyFiles(_ held: [NotchShelfItem]) {
        let urls = filesStillThere(held)
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls.map { $0 as NSURL })
        flashMintConfirmation()
    }

    @objc private func openPileAction(_ sender: NSMenuItem) {
        guard let pile = sender.representedObject as? UUID else { return }
        openPile(pile)
    }

    @objc private func showPileInFinderAction(_ sender: NSMenuItem) {
        showInFinder(pileItems(sender))
    }

    @objc private func copyPileAction(_ sender: NSMenuItem) {
        copyFiles(pileItems(sender))
    }

    @objc private func airDropPileAction(_ sender: NSMenuItem) {
        let urls = filesStillThere(pileItems(sender))
        guard !urls.isEmpty else { return }
        NotchAirDropView.performAirDrop(items: urls)
    }

    @objc private func showPileSeparatelyAction(_ sender: NSMenuItem) {
        guard let pile = sender.representedObject as? UUID else { return }
        store.unpile(pile)
        hoveredPlace = nil
        // Only the piles changed: setting the files again tells the other views and the tray.
        let same = items
        items = same
    }

    @objc private func removePileAction(_ sender: NSMenuItem) {
        removeItems(Set(pileItems(sender).map(\.id)))
    }

    /// Its chip, or the chip of its pile. A file that is scrolled out of sight opens by the buttons.
    private func popoverAnchor(forItemAt index: Int) -> NSRect? {
        var anchor = places.firstIndex { $0.indices.contains(index) }.flatMap { chipRect(forPlace: $0) }
        if presentation == .tray {
            let seen = anchor?.intersection(trayWindow) ?? .zero
            anchor = seen.isEmpty ? toolsButton.frame : seen
        }
        return anchor ?? overflowBadgeRect
    }

    private func openQuickLookPopover(
        forItemAt index: Int,
        initialMode: NotchShelfQuickLookPopoverVC.Mode = .preview
    ) {
        pruneExpiredItemsIfNeeded()
        guard items.indices.contains(index), window != nil else { return }
        guard let anchorRect = popoverAnchor(forItemAt: index) else { return }
        let item = items[index]
        if initialMode == .preview, let existing = quickLookPopover, existing.isShown, quickLookItemID == item.id {
            existing.performClose(nil)
            return
        }
        recentPopover?.performClose(nil)
        quickLookPopover?.performClose(nil)
        pilePopover?.performClose(nil)

        let vc = NotchShelfQuickLookPopoverVC(
            item: item,
            initialMode: initialMode,
            onCopy: { [weak self] in
                self?.copyItemToPasteboard(item)
                self?.flashMintConfirmation()
            },
            onAirDrop: {
                Self.airDropShelfItem(item)
            },
            onRename: { [weak self] newURL in
                self?.replaceFileItem(id: item.id, with: newURL)
                self?.flashMintConfirmation()
                self?.showStatus("Renamed ✓")
            },
            onStatus: { [weak self] msg in
                self?.showStatus(msg)
            },
            onRemove: { [weak self] in
                guard let self else { return }
                if let currentIdx = self.items.firstIndex(where: { $0.id == item.id }) {
                    self.removeItem(at: currentIdx)
                }
                self.quickLookPopover?.performClose(nil)
            },
            onDismiss: { [weak self] in
                self?.quickLookPopover?.performClose(nil)
            },
            onBuildExtraMenu: { [weak self] in
                guard let self else { return nil }
                return self.buildItemUtilityMenu(for: item)
            }
        )

        let pop = NotchPopover()
        NotchPopoverStyle.dress(pop)
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentViewController = vc
        quickLookPopover = pop
        quickLookItemID = item.id
        pop.show(relativeTo: anchorRect, of: self, preferredEdge: .minY)
        NotchPopoverRegistry.shared.register(pop, activity: .clipboardAndFiles)
    }

    private func openOverflowMenu(relativeTo badgeRect: NSRect) {
        let menu = NSMenu()
        for place in hiddenPlaces.reversed() where places.indices.contains(place) {
            if places[place].isPile {
                menu.addItem(pileEntry(place))
                continue
            }
            let idx = places[place].indices[0]
            let item = items[idx]
            let entry = NSMenuItem(title: item.displayName, action: nil, keyEquivalent: "")
            let iconCopy = item.icon.copy() as? NSImage ?? item.icon
            iconCopy.size = NSSize(width: 14, height: 14)
            entry.image = iconCopy

            let submenu = NSMenu()
            let bringFront = submenu.addItem(withTitle: "Bring to Front", action: #selector(bringItemToFrontAction(_:)), keyEquivalent: "")
            bringFront.tag = idx
            bringFront.target = self
            bringFront.image = NSImage(systemSymbolName: "arrow.right.to.line", accessibilityDescription: nil)

            let preview = submenu.addItem(withTitle: "Open Preview", action: #selector(previewFocusedItemAction(_:)), keyEquivalent: "")
            preview.tag = idx
            preview.target = self
            preview.image = NSImage(systemSymbolName: "arrow.up.forward.square", accessibilityDescription: nil)

            let copy = submenu.addItem(withTitle: "Copy", action: #selector(copyOverflowItemAction(_:)), keyEquivalent: "")
            copy.tag = idx
            copy.target = self
            copy.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)

            let airDrop = submenu.addItem(withTitle: "AirDrop", action: #selector(airDropOverflowItemAction(_:)), keyEquivalent: "")
            airDrop.tag = idx
            airDrop.target = self
            airDrop.image = NSImage(systemSymbolName: "antenna.radiowaves.left.and.right", accessibilityDescription: nil)

            submenu.addItem(.separator())

            let remove = submenu.addItem(withTitle: "Remove", action: #selector(removeFocusedItemAction(_:)), keyEquivalent: "")
            remove.tag = idx
            remove.target = self
            remove.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)

            entry.submenu = submenu
            menu.addItem(entry)
        }
        if !menu.items.isEmpty {
            menu.addItem(.separator())
            let clear = menu.addItem(withTitle: "Clear Shelf", action: #selector(clearAll), keyEquivalent: "")
            clear.target = self
        }
        menu.popUp(positioning: nil, at: NSPoint(x: badgeRect.minX, y: badgeRect.minY - 4), in: self)
    }

    @objc private func bringItemToFrontAction(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard items.indices.contains(idx) else { return }
        var updated = items
        let moved = updated.remove(at: idx)
        updated.append(moved)
        items = updated
        flashMintConfirmation()
    }

    @objc private func copyOverflowItemAction(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard items.indices.contains(idx) else { return }
        copyItemToPasteboard(items[idx])
        flashMintConfirmation()
    }

    @objc private func airDropOverflowItemAction(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard items.indices.contains(idx) else { return }
        Self.airDropShelfItem(items[idx])
    }

    private func copyItemToPasteboard(_ item: NotchShelfItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item.pasteboardWriter])
    }

    private static func airDropShelfItem(_ item: NotchShelfItem) {
        switch item {
        case .file(_, let url, _, _):
            NotchAirDropView.performAirDrop(items: [url])
        case .image(_, _, let data, let pbType, let name):
            if let img = NSImage(data: data) {
                NotchAirDropView.performAirDrop(items: [img])
            } else {
                let ext = pbType == .tiff ? "tiff" : "png"
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(Int(Date().timeIntervalSince1970)).\(ext)")
                if (try? data.write(to: tmp)) != nil {
                    NotchAirDropView.performAirDrop(items: [tmp])
                } else {
                    NSSound.beep()
                }
            }
        case .text(_, let value, _):
            if let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                NotchAirDropView.performAirDrop(items: [url])
            } else {
                NotchAirDropView.performAirDrop(items: [value])
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let badgeRect = overflowBadgeRect, badgeRect.contains(point), !hiddenPlaces.isEmpty {
            openOverflowMenu(relativeTo: badgeRect)
            return
        }
        let menu = buildSmartActionsMenu(focusedPlace: placeIndex(at: point))
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func toggleRecentPopoverAction() {
        pruneExpiredItemsIfNeeded()
        if let recentPopover, recentPopover.isShown {
            recentScanGeneration &+= 1
            recentPopover.performClose(nil)
            return
        }
        guard window != nil, (window as? StudioSimulator)?.isNotchOpen != false else { return }
        recentScanGeneration &+= 1
        let gen = recentScanGeneration
        NotchPopoverRegistry.shared.beginPendingPopover()
        recentScanQueue.async { [weak self] in
            guard self != nil else {
                DispatchQueue.main.async {
                    NotchPopoverRegistry.shared.endPendingPopover()
                }
                return
            }
            let files = NotchRecentScanner.scanRecentFiles(limit: 6)
            DispatchQueue.main.async { [weak self] in
                defer { NotchPopoverRegistry.shared.endPendingPopover() }
                guard let self,
                      self.recentScanGeneration == gen,
                      self.window != nil,
                      (self.window as? StudioSimulator)?.isNotchOpen != false else { return }
                if let existing = self.recentPopover {
                    NotchPopoverRegistry.shared.unregister(existing)
                    existing.delegate = nil
                    existing.close()
                    self.recentPopover = nil
                }
                let vc = NotchRecentTrayPopoverViewController(
                    files: files,
                    onStageToShelf: { [weak self] url in
                        guard let self else { return }
                        let icon = NSWorkspace.shared.icon(forFile: url.path)
                        icon.size = NSSize(width: 16, height: 16)
                        if self.addItems([.file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)]) {
                            self.flashMintConfirmation()
                        }
                    },
                    onDismiss: { [weak self] in
                        self?.recentPopover?.performClose(nil)
                    }
                )
                let pop = NotchPopover()
                NotchPopoverStyle.dress(pop)
                pop.behavior = .transient
                pop.delegate = self
                pop.appearance = NSAppearance(named: .darkAqua)
                pop.contentViewController = vc
                vc.hostPopover = pop
                self.recentPopover = pop
                pop.show(relativeTo: self.recentButton.bounds, of: self.recentButton, preferredEdge: .minY)
                NotchPopoverRegistry.shared.register(pop, activity: .clipboardAndFiles)
            }
        }
    }

    func popoverWillClose(_ notification: Notification) {
        guard let grid = (notification.object as? NSPopover)?.contentViewController as? NotchShelfPilePopoverVC,
              let event = NSApp.currentEvent else { return }
        pileClosed = (grid.pile, event.timestamp)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover {
            NotchPopoverRegistry.shared.unregister(closed)
            if closed === recentPopover {
                recentPopover = nil
            } else if closed === quickLookPopover {
                quickLookPopover = nil
                quickLookItemID = nil
            } else if closed === pilePopover {
                pilePopover = nil
                pileGrid = nil
            }
        } else {
            if let recentPopover { NotchPopoverRegistry.shared.unregister(recentPopover) }
            if let quickLookPopover { NotchPopoverRegistry.shared.unregister(quickLookPopover) }
            if let pilePopover { NotchPopoverRegistry.shared.unregister(pilePopover) }
            recentPopover = nil
            pilePopover = nil
            quickLookPopover = nil
            quickLookItemID = nil
        }
    }

    @objc private func openSmartActionsMenu(_ sender: NSButton) {
        pruneExpiredItemsIfNeeded()
        NotchPopoverRegistry.shared.recordFileActivity()
        let menu = buildSmartActionsMenu(focusedPlace: nil)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: sender)
    }

    func buildSmartActionsMenu(focusedPlace: Int?) -> NSMenu {
        let menu = NSMenu()
        let focused = focusedPlace.flatMap { places.indices.contains($0) ? places[$0] : nil }
        let focusedIndex = focused.flatMap { $0.isPile ? nil : $0.indices[0] }
        // A pile's own entries go on top. Without one in focus, each pile is listed, so that
        // the keyboard and VoiceOver can reach them.
        if let focusedPlace, focused?.isPile == true {
            addPileEntries(focusedPlace, to: menu)
            menu.addItem(.separator())
        } else if focused == nil {
            for place in places.indices where places[place].isPile { menu.addItem(pileEntry(place)) }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
        }
        let fileURLs: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0 { return url }
            return nil
        }
        let imageFiles = fileURLs.filter(NotchFileUtilities.isImageFile)
        let pdfFiles = fileURLs.filter(NotchFileUtilities.isPDFFile)
        let hasPastedImage = items.contains { if case .image = $0 { return true }; return false }

        if let idx = focusedIndex, items.indices.contains(idx) {
            let preview = menu.addItem(withTitle: "Open Preview", action: #selector(previewFocusedItemAction(_:)), keyEquivalent: "")
            preview.tag = idx
            preview.target = self
            preview.image = NSImage(systemSymbolName: "arrow.up.forward.square", accessibilityDescription: nil)

            if case .file(_, let url, _, _) = items[idx] {
                if NotchFileUtilities.isArchiveFile(url) {
                    let peek = menu.addItem(withTitle: "Peek Archive Contents", action: #selector(peekArchiveFocusedItemAction(_:)), keyEquivalent: "")
                    peek.tag = idx
                    peek.target = self
                    peek.image = NSImage(systemSymbolName: "doc.zipper", accessibilityDescription: nil)
                }
                let rename = menu.addItem(withTitle: "Rename…", action: #selector(renameFocusedItemAction(_:)), keyEquivalent: "")
                rename.tag = idx
                rename.target = self
                rename.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
            }
            menu.addItem(.separator())
        } else if let firstArchiveIdx = items.firstIndex(where: {
            if case .file(_, let url, _, _) = $0 { return NotchFileUtilities.isArchiveFile(url) }
            return false
        }) {
            let peek = menu.addItem(withTitle: "Peek Archive Contents", action: #selector(peekArchiveFocusedItemAction(_:)), keyEquivalent: "")
            peek.tag = firstArchiveIdx
            peek.target = self
            peek.image = NSImage(systemSymbolName: "doc.zipper", accessibilityDescription: nil)
        }

        if focusedIndex == nil,
           let singleFileIdx = items.count == 1 ? items.firstIndex(where: { if case .file = $0 { return true }; return false }) : nil {
            let rename = menu.addItem(withTitle: "Rename…", action: #selector(renameFocusedItemAction(_:)), keyEquivalent: "")
            rename.tag = singleFileIdx
            rename.target = self
            rename.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        }

        if !imageFiles.isEmpty {
            let shrink = menu.addItem(
                withTitle: imageFiles.count == 1 ? "Shrink Image & Remove Location" : "Shrink \(imageFiles.count) Images & Remove Location",
                action: #selector(shrinkStagedImagesAction),
                keyEquivalent: ""
            )
            shrink.target = self
            shrink.image = NSImage(systemSymbolName: "photo.badge.arrow.down", accessibilityDescription: nil)

            let convertSubmenu = NSMenu()
            for format in NotchFileUtilities.ShelfImageFormat.allCases {
                let isSupported = NotchFileUtilities.isFormatSupported(format)
                let title = isSupported
                    ? "Convert to \(format.displayName)"
                    : "Convert to \(format.displayName) (Unavailable)"
                let item = convertSubmenu.addItem(
                    withTitle: title,
                    action: #selector(convertImagesFormatAction(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = format.rawValue
                item.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            }
            let convertEntry = menu.addItem(withTitle: "Convert Image Format", action: nil, keyEquivalent: "")
            convertEntry.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
            convertEntry.submenu = convertSubmenu

            let toPDF = menu.addItem(
                withTitle: imageFiles.count == 1 ? "Convert Image to PDF" : "Convert \(imageFiles.count) Images to PDF",
                action: #selector(convertImagesToPDFAction),
                keyEquivalent: ""
            )
            toPDF.target = self
            toPDF.image = NSImage(systemSymbolName: "doc.richtext", accessibilityDescription: nil)
        }

        if !imageFiles.isEmpty || hasPastedImage {
            let ocr = menu.addItem(withTitle: "Copy Text from Image", action: #selector(ocrStagedImageAction), keyEquivalent: "")
            ocr.target = self
            ocr.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: nil)
        }

        if pdfFiles.count >= 2 {
            let merge = menu.addItem(withTitle: "Merge \(pdfFiles.count) PDFs into One", action: #selector(mergeStagedPDFsAction), keyEquivalent: "")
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

            let airDrop = menu.addItem(withTitle: "AirDrop These Files", action: #selector(airDropStagedAction), keyEquivalent: "")
            airDrop.target = self
            airDrop.image = NSImage(systemSymbolName: "antenna.radiowaves.left.and.right", accessibilityDescription: nil)
        }

        if let shortcutName = store.customShortcutName, !fileURLs.isEmpty {
            let runShortcut = menu.addItem(
                withTitle: "Run \"\(shortcutName)\"",
                action: #selector(runCustomShortcutAction),
                keyEquivalent: ""
            )
            runShortcut.target = self
            runShortcut.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        }

        if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }

        // Custom Shortcut slot configuration
        let shortcutMenu = NSMenu()
        if let current = store.customShortcutName {
            let currentItem = shortcutMenu.addItem(withTitle: current, action: nil, keyEquivalent: "")
            currentItem.state = .on
            currentItem.isEnabled = false
            shortcutMenu.addItem(.separator())
        }
        let pickShortcut = shortcutMenu.addItem(withTitle: "Choose Shortcut…", action: #selector(chooseCustomShortcutAction), keyEquivalent: "")
        pickShortcut.target = self
        if store.customShortcutName != nil {
            let clearShortcut = shortcutMenu.addItem(withTitle: "Clear Custom Shortcut", action: #selector(clearCustomShortcutAction), keyEquivalent: "")
            clearShortcut.target = self
        }
        let shortcutEntry = menu.addItem(withTitle: "Custom Drop Shortcut", action: nil, keyEquivalent: "")
        shortcutEntry.image = NSImage(systemSymbolName: "bolt.circle", accessibilityDescription: nil)
        shortcutEntry.submenu = shortcutMenu

        // Shelf Options (persisted in UserDefaults)
        let expireItem = menu.addItem(withTitle: "Auto-Expire Items (24h)", action: #selector(toggleAutoExpire24hAction), keyEquivalent: "")
        expireItem.target = self
        expireItem.state = store.autoExpire24h ? .on : .off

        let clearOnDragItem = menu.addItem(withTitle: "Clear After Drag Out", action: #selector(toggleClearAfterDragOutAction), keyEquivalent: "")
        clearOnDragItem.target = self
        clearOnDragItem.state = store.clearAfterDragOut ? .on : .off

        menu.addItem(.separator())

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

    private func buildItemUtilityMenu(for targetItem: NotchShelfItem) -> NSMenu? {
        let menu = NSMenu()
        let fileURLs: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0 { return url }
            return nil
        }
        let imageFiles = fileURLs.filter(NotchFileUtilities.isImageFile)
        let pdfFiles = fileURLs.filter(NotchFileUtilities.isPDFFile)

        switch targetItem {
        case .file(_, let url, _, _) where NotchFileUtilities.isImageFile(url):
            let shrink = menu.addItem(
                withTitle: "Shrink & Remove Location",
                action: #selector(shrinkStagedImagesAction),
                keyEquivalent: ""
            )
            shrink.target = self
            shrink.image = NSImage(systemSymbolName: "photo.badge.arrow.down", accessibilityDescription: nil)

            let convertSubmenu = NSMenu()
            for format in NotchFileUtilities.ShelfImageFormat.allCases {
                let isSupported = NotchFileUtilities.isFormatSupported(format)
                let title = isSupported
                    ? "Convert to \(format.displayName)"
                    : "Convert to \(format.displayName) (Unavailable)"
                let entry = convertSubmenu.addItem(
                    withTitle: title,
                    action: #selector(convertImagesFormatAction(_:)),
                    keyEquivalent: ""
                )
                entry.target = self
                entry.representedObject = format.rawValue
                entry.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            }
            let convertEntry = menu.addItem(withTitle: "Convert Format", action: nil, keyEquivalent: "")
            convertEntry.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
            convertEntry.submenu = convertSubmenu

            let toPDF = menu.addItem(
                withTitle: imageFiles.count > 1 ? "Convert \(imageFiles.count) Images to PDF" : "Convert to PDF",
                action: #selector(convertImagesToPDFAction),
                keyEquivalent: ""
            )
            toPDF.target = self
            toPDF.image = NSImage(systemSymbolName: "doc.richtext", accessibilityDescription: nil)

            let ocr = menu.addItem(withTitle: "Copy Text from Image", action: #selector(ocrStagedImageAction), keyEquivalent: "")
            ocr.target = self
            ocr.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: nil)

        case .image:
            let ocr = menu.addItem(withTitle: "Copy Text from Image", action: #selector(ocrStagedImageAction), keyEquivalent: "")
            ocr.target = self
            ocr.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: nil)

        case .file(_, let url, _, _) where NotchFileUtilities.isPDFFile(url) && pdfFiles.count >= 2:
            let merge = menu.addItem(withTitle: "Merge \(pdfFiles.count) PDFs", action: #selector(mergeStagedPDFsAction), keyEquivalent: "")
            merge.target = self
            merge.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)

        default:
            break
        }

        if case .file = targetItem {
            let zip = menu.addItem(
                withTitle: fileURLs.count > 1 ? "Zip \(fileURLs.count) Files" : "Zip File",
                action: #selector(zipStagedFilesAction),
                keyEquivalent: ""
            )
            zip.target = self
            zip.image = NSImage(systemSymbolName: "doc.zipper", accessibilityDescription: nil)

            if let shortcutName = store.customShortcutName {
                let runShortcut = menu.addItem(
                    withTitle: "Run \"\(shortcutName)\"",
                    action: #selector(runCustomShortcutAction),
                    keyEquivalent: ""
                )
                runShortcut.target = self
                runShortcut.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
            }
            let chooseShortcut = menu.addItem(
                withTitle: store.customShortcutName == nil ? "Set Custom Shortcut…" : "Change Shortcut…",
                action: #selector(chooseCustomShortcutAction),
                keyEquivalent: ""
            )
            chooseShortcut.target = self
            chooseShortcut.image = NSImage(systemSymbolName: "bolt.circle", accessibilityDescription: nil)
        }

        return menu.items.isEmpty ? nil : menu
    }

    @objc private func previewFocusedItemAction(_ sender: NSMenuItem) {
        openQuickLookPopover(forItemAt: sender.tag, initialMode: .preview)
    }

    @objc private func peekArchiveFocusedItemAction(_ sender: NSMenuItem) {
        openQuickLookPopover(forItemAt: sender.tag, initialMode: .peekArchive)
    }

    @objc private func renameFocusedItemAction(_ sender: NSMenuItem) {
        openQuickLookPopover(forItemAt: sender.tag, initialMode: .rename)
    }

    @objc private func removeFocusedItemAction(_ sender: NSMenuItem) {
        removeItem(at: sender.tag)
    }

    @objc private func toggleAutoExpire24hAction() {
        store.autoExpire24h.toggle()
        if store.autoExpire24h {
            let removed = pruneExpiredItemsIfNeeded()
            if removed == 0 {
                showStatus("24h auto-expire on")
            }
        } else {
            showStatus("24h auto-expire off")
        }
    }

    @objc private func toggleClearAfterDragOutAction() {
        store.clearAfterDragOut.toggle()
        showStatus(store.clearAfterDragOut ? "Clear on drag on" : "Clear on drag off")
    }

    @objc private func chooseCustomShortcutAction() {
        showStatus("Loading shortcuts…", duration: 1.5)
        NotchFileUtilities.listInstalledShortcuts { [weak self] names in
            guard let self else { return }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Custom Drop Shortcut"
            alert.informativeText = names.isEmpty
                ? "No Apple Shortcuts were found. Enter a shortcut name manually or create one in the Shortcuts app."
                : "Choose an Apple Shortcut to run on the files in your shelf."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")

            let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
            let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            textField.placeholderString = "Shortcut name"
            if names.isEmpty {
                textField.stringValue = self.store.customShortcutName ?? ""
                alert.accessoryView = textField
            } else {
                popup.addItems(withTitles: names)
                if let current = self.store.customShortcutName, let idx = names.firstIndex(of: current) {
                    popup.selectItem(at: idx)
                }
                alert.accessoryView = popup
            }

            let response: NSApplication.ModalResponse = {
                NotchApprovalHold.begin()
                defer { NotchApprovalHold.end() }
                return alert.runModal()
            }()
            guard response == .alertFirstButtonReturn else { return }
            let chosen = names.isEmpty ? textField.stringValue : (popup.titleOfSelectedItem ?? "")
            let trimmed = chosen.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            self.store.customShortcutName = trimmed
            self.showStatus("Shortcut: \(trimmed)")
        }
    }

    @objc private func clearCustomShortcutAction() {
        store.customShortcutName = nil
        showStatus("Shortcut cleared")
    }

    @objc private func runCustomShortcutAction() {
        guard let shortcutName = store.customShortcutName else { return }
        let files: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0 { return url }
            return nil
        }
        guard !files.isEmpty else {
            showStatus("No files on the shelf")
            return
        }
        showStatus("Running \(shortcutName)…", duration: 4.0)
        NotchFileUtilities.runShortcut(named: shortcutName, with: files) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let name):
                self.flashMintConfirmation()
                self.showStatus("Ran \(name) ✓")
            case .failure(let error):
                NSSound.beep()
                self.showStatus(error.localizedDescription, duration: 3.0)
            }
        }
    }

    @objc private func convertImagesFormatAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let format = NotchFileUtilities.ShelfImageFormat(rawValue: raw) else {
            return
        }
        let targets: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0, NotchFileUtilities.isImageFile(url) { return url }
            return nil
        }
        guard !targets.isEmpty else { return }
        guard NotchFileUtilities.isFormatSupported(format) else {
            NSSound.beep()
            showStatus("\(format.displayName) encoder unsupported", duration: 3.0)
            return
        }

        NotchFileUtilities.workQueue.async { [weak self] in
            var outputs: [URL] = []
            var unsupported = false
            var lastError: String?
            for url in targets {
                switch NotchFileUtilities.convertImage(url: url, to: format) {
                case .success(let outURL):
                    outputs.append(outURL)
                case .unsupportedFormat:
                    unsupported = true
                case .failed(let msg):
                    lastError = msg
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if !outputs.isEmpty {
                    let shelfItems = outputs.map { url -> NotchShelfItem in
                        let icon = NSWorkspace.shared.icon(forFile: url.path)
                        icon.size = NSSize(width: 16, height: 16)
                        return .file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)
                    }
                    if self.addItems(shelfItems) {
                        self.flashMintConfirmation()
                        self.showStatus("Converted → \(format.displayName)")
                    }
                } else if unsupported {
                    NSSound.beep()
                    self.showStatus("\(format.displayName) encoder unsupported", duration: 3.0)
                } else {
                    NSSound.beep()
                    self.showStatus(lastError ?? "Conversion failed", duration: 2.8)
                }
            }
        }
    }

    @objc private func convertImagesToJPGAction() {
        let allImages: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0, NotchFileUtilities.isImageFile(url) { return url }
            return nil
        }
        guard !allImages.isEmpty else { return }
        let nonJpeg = allImages.filter {
            let ext = $0.pathExtension.lowercased()
            return ext != "jpg" && ext != "jpeg"
        }
        let targets = nonJpeg.isEmpty ? allImages : nonJpeg
        NotchFileUtilities.workQueue.async { [weak self] in
            let outputs = targets.compactMap { NotchFileUtilities.convertImageToJPG(url: $0) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !outputs.isEmpty else { return }
                let shelfItems = outputs.map { url -> NotchShelfItem in
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    return .file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)
                }
                if self.addItems(shelfItems) {
                    self.flashMintConfirmation()
                    self.showStatus("Converted → JPG")
                }
            }
        }
    }

    @objc private func convertImagesToPDFAction() {
        let targets: [URL] = items.compactMap {
            if case .file(_, let url, _, _) = $0, NotchFileUtilities.isImageFile(url) { return url }
            return nil
        }
        guard !targets.isEmpty else { return }
        NotchFileUtilities.workQueue.async { [weak self] in
            guard let pdfURL = NotchFileUtilities.imagesToPDF(urls: targets) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let icon = NSWorkspace.shared.icon(forFile: pdfURL.path)
                icon.size = NSSize(width: 16, height: 16)
                if self.addItems([.file(id: UUID(), url: pdfURL, icon: icon, displayName: pdfURL.lastPathComponent)]) {
                    self.flashMintConfirmation()
                }
            }
        }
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
                if self.addItems(shelfItems) {
                    self.flashMintConfirmation()
                }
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
                if self.addItems([.file(id: UUID(), url: merged, icon: icon, displayName: merged.lastPathComponent)]) {
                    self.flashMintConfirmation()
                }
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
                if self.addItems([.file(id: UUID(), url: archive, icon: icon, displayName: archive.lastPathComponent)]) {
                    self.flashMintConfirmation()
                }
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
        if addItems([.text(id: UUID(), value: text, displayName: "Text: \(preview)")]) {
            flashMintConfirmation()
        }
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
        if let place = placeIndex(at: point) {
            removePlace(place)
        }
    }

    private func renderDragPreview(_ name: String, icon: NSImage) -> NSImage {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let label = name.count > 22 ? String(name.prefix(21)) + "…" : name
        let text = NSAttributedString(string: label, attributes: attrs)
        let size = NSSize(width: min(160, 28 + text.size().width + 8), height: 24)
        let preview = NSImage(size: size)
        preview.lockFocus()
        let r = NotchPopoverStyle.controlRadius
        let path = NSBezierPath(roundedRect: NSRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
        NSColor(white: 0.14, alpha: 0.92).setFill()
        path.fill()
        NotchPalette.current.rim.withAlphaComponent(0.65).setStroke()
        path.lineWidth = 1.0
        path.stroke()
        drawIcon(icon, in: NSRect(x: 6, y: 4, width: 16, height: 16))
        text.draw(in: NSRect(x: 26, y: (size.height - text.size().height) / 2, width: size.width - 32, height: text.size().height))
        preview.unlockFocus()
        return preview
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        finishDrag(operation)
    }

    func finishDrag(_ operation: NSDragOperation) {
        defer { draggedIDs = [] }
        guard store.clearAfterDragOut, operation != [], items.contains(where: { draggedIDs.contains($0.id) }) else { return }
        removeItems(draggedIDs)
        showStatus("Cleared after drag")
    }

    // MARK: NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender.draggingPasteboard) else {
            isDragOver = false
            hasDragOver = false
            return []
        }
        isDragOver = true
        hasDragOver = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragOver = false
        hasDragOver = false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragOver = false
        hasDragOver = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        canAccept(sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragOver = false
        hasDragOver = false
        let extracted = Self.extractItems(from: sender.draggingPasteboard)
        guard !extracted.isEmpty else { return false }
        NotchPopoverRegistry.shared.recordFileActivity()
        if addItems(extracted) {
            flashMintConfirmation()
            return true
        }
        let added = Set(items.map(\.id))
        return extracted.contains { added.contains($0.id) }
    }

    private func canAccept(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: Self.acceptedTypes) != nil
    }

    // MARK: Pasteboard Extraction

    private static func fileItems(_ urls: [URL]) -> [NotchShelfItem] {
        // Asking for hundreds of files' own icons is slow, so several share one for each kind.
        var kinds: [String: NSImage] = [:]
        return urls.map { url in
            let icon: NSImage
            if urls.count == 1 {
                icon = NSWorkspace.shared.icon(forFile: url.path)
            } else {
                let kind = url.hasDirectoryPath ? "/" : url.pathExtension.lowercased()
                let type = url.hasDirectoryPath ? UTType.folder : UTType(filenameExtension: kind) ?? .data
                icon = kinds[kind] ?? NSWorkspace.shared.icon(for: type).copy() as! NSImage
                kinds[kind] = icon
            }
            icon.size = NSSize(width: 16, height: 16)
            return .file(id: UUID(), url: url, icon: icon, displayName: url.lastPathComponent)
        }
    }

    private static func extractItems(from pasteboard: NSPasteboard) -> [NotchShelfItem] {
        var result: [NotchShelfItem] = []

        if let fileURLs = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !fileURLs.isEmpty {
            return fileItems(fileURLs)
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            for url in urls {
                if url.isFileURL {
                    result += fileItems([url])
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

/// Small previews of the files on the shelf, made once and redrawn when ready.
final class NotchShelfThumbnails {
    static let shared = NotchShelfThumbnails()
    static let didLoad = Notification.Name("BrimShelfThumbnailDidLoad")
    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        // Room for the shelf's own and a screenful of a pile's grid, with some to scroll back to.
        cache.countLimit = 128
        return cache
    }()
    /// Previews being made. The grid drops those it alone asked for once they scroll away.
    private var making: [String: (request: QLThumbnailGenerator.Request, droppable: Bool)] = [:]
    /// Files found to have no picture, not asked about again for a while.
    private var without = Set<String>()

    /// Call on the main thread. Returns nil until the preview is ready.
    func image(for url: URL, droppable: Bool = false) -> NSImage? {
        let key = url.path
        if let image = cache.object(forKey: key as NSString) { return image }
        if making[key] != nil {
            if !droppable { making[key]?.droppable = false }
            return nil
        }
        guard !without.contains(key) else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 80, height: 80), scale: 2, representationTypes: .thumbnail)
        making[key] = (request, droppable)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let self, self.making[key]?.request === request else { return }
                self.making[key] = nil
                guard let result else {
                    if self.without.count >= 200 { self.without = [] }
                    self.without.insert(key)
                    return
                }
                // Made again if the cache lets it go.
                self.cache.setObject(result.nsImage, forKey: key as NSString)
                NotificationCenter.default.post(name: Self.didLoad, object: nil)
            }
        }
        return nil
    }

    func drop(_ url: URL) {
        guard let made = making[url.path], made.droppable else { return }
        making[url.path] = nil
        QLThumbnailGenerator.shared.cancel(made.request)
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

#if STUDIO_SELF_TEST
extension NotchFileShelfView {
    /// What the open shelf shows, for the checks: its files, the box to drop on and its buttons.
    var trayParts: (files: [NSRect], drop: NSRect, buttons: [NSView]) {
        (chipRects, trayDropRect, [pinButton, recentButton, toolsButton].filter { !$0.isHidden })
    }
    /// Where files show, and how far they are scrolled.
    var trayView: (window: NSRect, scroll: CGFloat, room: CGFloat) { (trayWindow, trayScroll, trayRoom) }
    func trayFile(at point: NSPoint) -> Int? { placeIndex(at: point) }
}
#endif

// MARK: - AirDrop Drop Zone View

final class NotchAirDropView: NSView {
    private static let acceptedTypes: [NSPasteboard.PasteboardType] = [.fileURL, .string, .URL]

    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false {
        didSet {
            if isHovered != oldValue { needsDisplay = true; lights.set(0, isHovered) }
        }
    }
    private lazy var lights = NotchLights(self)
    private var isDragOver = false {
        didSet {
            if isDragOver != oldValue { needsDisplay = true }
        }
    }
    private var isPressed = false {
        didSet {
            guard isPressed != oldValue else { return }
            needsDisplay = true
            // Glass is never scaled.
            if !NotchGlass.isOn { NotchPopoverMotion.press(self, isPressed) }
        }
    }
    private(set) var hasDragOver = false {
        didSet { if oldValue && !hasDragOver { onDragGone?() } }
    }
    var onDragGone: (() -> Void)?
    var isGlassHovered: Bool { isHovered }
    var isGlassPressed: Bool { isPressed }
    var isGlassTargeted: Bool { isDragOver }

    var presentation = NotchFileShelfView.Presentation.bar { didSet { needsDisplay = true } }

    override func viewWillDraw() {
        super.viewWillDraw()
        if NotchGlass.isOn, presentation == .tile { NotchGlass.attachIfShown(self) }
        else { NotchGlass.glass(in: self)?.removeFromSuperview() }
    }

    var notchReadout: NotchReadout {
        let identity = ItemType.notchAirDrop.notchIdentity
        return NotchReadout(symbol: identity.symbol, image: nil, name: identity.name, tint: identity.tint, kind: .action,
                            detail: "Drop files on it, or click to choose")
    }

    private func drawPiece() {
        NotchTile.flipped(in: bounds) {
            if presentation == .tile {
                NotchTile.draw(notchReadout, in: bounds, look: NotchLook.current,
                               state: .init(hover: isDragOver ? 1 : lights[0], press: isPressed ? 1 : 0, selected: isDragOver))
                return
            }
            let rim = NotchGlass.isOn ? NSColor.white : NotchPalette.current.rim
            if isDragOver || isHovered || isPressed {
                let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 16, yRadius: 16)
                rim.withAlphaComponent(isDragOver ? 0.30 : 0.14).setFill()
                shape.fill()
                if isDragOver {
                    rim.setStroke()
                    shape.lineWidth = 2
                    shape.stroke()
                }
            }
            let symbol = "dot.radiowaves.left.and.right"
            NotchTile.logo(NotchGlass.isOn ? NotchGlass.controlCenterSymbol(symbol) : symbol, in: NSRect(x: bounds.midX - 17, y: bounds.midY - 28, width: 34, height: 34), color: rim)
            NotchTile.text("AirDrop", .systemFont(ofSize: 11.5, weight: .medium), NotchPieceColors.text,
                           in: NSRect(x: 0, y: bounds.midY + 13, width: bounds.width, height: 16), align: .center)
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
        if presentation == .tile { (window as? StudioSimulator)?.showTileLabel(for: notchReadout, under: self) }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if presentation == .tile { (window as? StudioSimulator)?.hideTileLabel() }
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
        if presentation != .bar { return drawPiece() }
        let pillRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let radius = min(NotchPopoverStyle.controlRadius, pillRect.height / 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)

        if isDragOver || isPressed {
            let top = NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.34 : 0.28)
            let bottom = NotchPalette.current.rim.withAlphaComponent(isDragOver ? 0.18 : 0.14)
            NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: 90)
            NotchPalette.current.rim.withAlphaComponent(0.75).setStroke()
            path.lineWidth = 1.05
            path.stroke()
        } else {
            let lit = lights[0]
            let rest = NSColor.black.withAlphaComponent(0.32), under = NotchPalette.current.rim.withAlphaComponent(0.20)
            (rest.blended(withFraction: lit, of: under) ?? (isHovered ? under : rest)).setFill()
            path.fill()
            if lit > 0 {
                NotchPalette.current.rim.withAlphaComponent(0.94 * lit).setStroke()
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
            hasDragOver = false
            return []
        }
        isDragOver = true
        hasDragOver = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragOver = false
        hasDragOver = false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragOver = false
        hasDragOver = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        canAccept(sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragOver = false
        hasDragOver = false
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

// MARK: - Shelf Chip Quick Look Preview Popover

final class NotchShelfQuickLookPopoverVC: NSViewController, NSTextFieldDelegate {
    enum Mode {
        case preview
        case rename
        case peekArchive
    }

    /// Bounded thumbnail cache (countLimit = 48) so repeated Quick Look previews stay instant without unbounded RAM growth.
    private static let thumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        return cache
    }()

    private var item: NotchShelfItem
    private let initialMode: Mode
    private let onCopy: () -> Void
    private let onAirDrop: () -> Void
    private let onRename: ((URL) -> Void)?
    private let onStatus: ((String) -> Void)?
    private let onRemove: () -> Void
    private let onDismiss: () -> Void
    private let onBuildExtraMenu: (() -> NSMenu?)?

    private let previewImageView = NSImageView()
    private let previewTextView = NSTextView()
    private let previewScrollView = NotchFadingScrollView()
    private var missingStateView: NSView?
    private let titleLabel = NSTextField(labelWithString: "")
    private let renameField = FirstMouseTextField.make()
    private let metaLabel = NSTextField(wrappingLabelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private var statusResetWorkItem: DispatchWorkItem?
    private var isPeekingArchive = false
    private var isRenaming = false

    init(
        item: NotchShelfItem,
        initialMode: Mode = .preview,
        onCopy: @escaping () -> Void,
        onAirDrop: @escaping () -> Void,
        onRename: ((URL) -> Void)? = nil,
        onStatus: ((String) -> Void)? = nil,
        onRemove: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        onBuildExtraMenu: (() -> NSMenu?)? = nil
    ) {
        self.item = item
        self.initialMode = initialMode
        self.onCopy = onCopy
        self.onAirDrop = onAirDrop
        self.onRename = onRename
        self.onStatus = onStatus
        self.onRemove = onRemove
        self.onDismiss = onDismiss
        self.onBuildExtraMenu = onBuildExtraMenu
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        statusResetWorkItem?.cancel()
        statusResetWorkItem = nil
        renameField.delegate = nil
    }

    override func loadView() {
        let width: CGFloat = NotchPopoverStyle.standardWidth
        let height: CGFloat = 312
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        NotchPopoverStyle.surface(root)

        statusLabel.font = NotchPopoverStyle.secondaryFont
        statusLabel.textColor = NotchPopoverStyle.accent
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let overflowButton = NotchPopoverStyle.makeOverflowMenuButton(
            symbolName: "ellipsis.circle",
            accessibilityLabel: "More Actions"
        ) { [weak self] in
            self?.buildOverflowMenu() ?? NSMenu()
        }

        let headerSubtitle: String
        switch item {
        case .file: headerSubtitle = "File"
        case .image: headerSubtitle = "Image"
        case .text: headerSubtitle = "Text"
        }
        let header = NotchPopoverStyle.makeHeader(
            title: "File Shelf",
            subtitle: headerSubtitle,
            trailingViews: [statusLabel, overflowButton],
            showsDivider: true
        )
        root.addSubview(header)

        let previewBox = NotchPopoverStyle.makeCardContainer(cornerRadius: NotchPopoverStyle.groupRadius)
        previewBox.layer?.masksToBounds = true
        previewBox.layer?.backgroundColor = (NotchGlass.isOn ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0.05, alpha: 1.0)).cgColor
        root.addSubview(previewBox)

        previewImageView.imageScaling = .scaleProportionallyUpOrDown
        previewImageView.imageAlignment = .alignCenter
        previewImageView.translatesAutoresizingMaskIntoConstraints = false
        previewBox.addSubview(previewImageView)

        previewScrollView.translatesAutoresizingMaskIntoConstraints = false
        previewScrollView.drawsBackground = false
        previewScrollView.hasVerticalScroller = true
        previewScrollView.autohidesScrollers = true
        previewScrollView.borderType = .noBorder
        previewTextView.isEditable = false
        previewTextView.isSelectable = true
        previewTextView.drawsBackground = false
        previewTextView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        previewTextView.textColor = NotchPopoverStyle.primaryText
        previewTextView.textContainerInset = NSSize(width: NotchGlass.isOn ? 3 : 8, height: 8)
        previewTextView.isVerticallyResizable = true
        previewTextView.isHorizontallyResizable = false
        previewTextView.autoresizingMask = [.width]
        previewTextView.textContainer?.widthTracksTextView = true
        previewScrollView.documentView = previewTextView
        previewScrollView.isHidden = true
        previewBox.addSubview(previewScrollView)

        let emptyState = NotchPopoverStyle.makeEmptyState(
            symbolName: "doc.questionmark",
            title: "File not found",
            subtitle: "This item may have been moved or deleted."
        )
        emptyState.isHidden = true
        previewBox.addSubview(emptyState)
        missingStateView = emptyState

        titleLabel.stringValue = item.displayName
        titleLabel.font = NotchPopoverStyle.titleFont
        titleLabel.textColor = NotchPopoverStyle.primaryText
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(titleLabel)

        renameField.font = NotchPopoverStyle.bodyMediumFont
        renameField.textColor = NotchPopoverStyle.primaryText
        renameField.backgroundColor = NSColor(white: 0.16, alpha: 1.0)
        renameField.focusRingType = .exterior
        renameField.isBezeled = true
        renameField.bezelStyle = .roundedBezel
        renameField.placeholderString = "New file name"
        renameField.delegate = self
        renameField.isHidden = true
        renameField.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(renameField)

        metaLabel.font = NotchPopoverStyle.secondaryFont
        metaLabel.textColor = NotchPopoverStyle.secondaryText
        metaLabel.maximumNumberOfLines = 2
        metaLabel.lineBreakMode = .byTruncatingMiddle
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(metaLabel)

        let divider = NotchPopoverStyle.makeDivider()
        root.addSubview(divider)

        let openButton = NotchPopoverStyle.makeActionButton(
            title: "Open",
            symbolName: "arrow.up.forward.square",
            style: .primary,
            target: self,
            action: #selector(handleQuickLook)
        )
        let copyButton = NotchPopoverStyle.makeActionButton(
            title: "Copy",
            symbolName: "doc.on.doc",
            style: .secondary,
            target: self,
            action: #selector(handleCopy)
        )
        let airDropButton = NotchPopoverStyle.makeActionButton(
            title: "AirDrop",
            symbolName: "antenna.radiowaves.left.and.right",
            style: .secondary,
            target: self,
            action: #selector(handleAirDrop)
        )
        // AirDrop's own sign, as macOS draws it.
        if NotchGlass.isOn, let own = NotchGlass.privateSymbols?.image(forResource: "airdrop") {
            let sign = own.withSymbolConfiguration(.init(pointSize: 12, weight: .medium)) ?? own
            sign.isTemplate = true
            airDropButton.image = sign
        }

        let buttonRow = NSStackView(views: [openButton, copyButton, airDropButton])
        buttonRow.orientation = .horizontal
        buttonRow.distribution = .fillEqually
        buttonRow.spacing = 6
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            previewBox.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            previewBox.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: NotchPopoverStyle.textInset),
            previewBox.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.textInset),
            previewBox.heightAnchor.constraint(equalToConstant: 152),

            previewImageView.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 8),
            previewImageView.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 8),
            previewImageView.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -8),
            previewImageView.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -8),

            previewScrollView.topAnchor.constraint(equalTo: previewBox.topAnchor),
            previewScrollView.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor),
            previewScrollView.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor),
            previewScrollView.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor),

            emptyState.centerXAnchor.constraint(equalTo: previewBox.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: previewBox.centerYAnchor),
            emptyState.leadingAnchor.constraint(greaterThanOrEqualTo: previewBox.leadingAnchor, constant: inset),
            emptyState.trailingAnchor.constraint(lessThanOrEqualTo: previewBox.trailingAnchor, constant: -inset),

            titleLabel.topAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: 10),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.textInset),

            renameField.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            renameField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),
            renameField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.textInset),

            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            metaLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + NotchPopoverStyle.rowPad(0)),
            metaLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset - NotchPopoverStyle.rowPad(0)),

            divider.topAnchor.constraint(equalTo: metaLabel.bottomAnchor, constant: 10),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            buttonRow.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 8),
            buttonRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: NotchPopoverStyle.textInset),
            buttonRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -NotchPopoverStyle.textInset),
            buttonRow.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: NotchGlass.isOn ? -NotchPopoverStyle.bottomRoom : -inset),
            buttonRow.heightAnchor.constraint(equalToConstant: NotchPopoverStyle.actionButtonHeight),
        ])

        view = root
        populatePreview()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        switch initialMode {
        case .preview:
            break
        case .rename:
            beginRename()
        case .peekArchive:
            if case .file(_, let url, _, _) = item, NotchFileUtilities.isArchiveFile(url) {
                loadArchivePeek(for: url)
            }
        }
    }

    private func buildOverflowMenu() -> NSMenu {
        let menu = NSMenu()
        if case .file(_, let url, _, _) = item {
            if NotchFileUtilities.isArchiveFile(url) {
                let peekItem = menu.addItem(
                    withTitle: isPeekingArchive ? "Show Preview Icon" : "Peek Archive Contents",
                    action: #selector(handleTogglePeekArchive),
                    keyEquivalent: ""
                )
                peekItem.target = self
                peekItem.image = NSImage(systemSymbolName: isPeekingArchive ? "photo" : "doc.zipper", accessibilityDescription: nil)
            }
            let renameItem = menu.addItem(
                withTitle: isRenaming ? "Cancel Rename" : "Rename…",
                action: #selector(handleToggleRename),
                keyEquivalent: ""
            )
            renameItem.target = self
            renameItem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        }

        if let extraMenu = onBuildExtraMenu?(), !extraMenu.items.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for extra in extraMenu.items {
                extraMenu.removeItem(extra)
                menu.addItem(extra)
            }
        }

        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let removeItem = menu.addItem(withTitle: "Remove from Shelf", action: #selector(handleRemove), keyEquivalent: "")
        removeItem.target = self
        removeItem.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        return menu
    }

    private func populatePreview() {
        missingStateView?.isHidden = true
        switch item {
        case .file(_, let url, let icon, _):
            let fm = FileManager.default
            if !fm.fileExists(atPath: url.path) {
                previewImageView.isHidden = true
                previewScrollView.isHidden = true
                missingStateView?.isHidden = false
                metaLabel.stringValue = url.deletingLastPathComponent().path
                return
            }

            previewImageView.isHidden = false
            previewScrollView.isHidden = true
            previewImageView.imageScaling = .scaleProportionallyDown
            previewImageView.image = icon

            var parts: [String] = []
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .localizedTypeDescriptionKey, .isDirectoryKey]) {
                if values.isDirectory == true {
                    parts.append("Folder")
                } else {
                    if let size = values.fileSize {
                        parts.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    }
                    if let typeDesc = values.localizedTypeDescription, !typeDesc.isEmpty {
                        parts.append(typeDesc)
                    }
                }
            }
            let summary = parts.isEmpty ? url.pathExtension.uppercased() : parts.joined(separator: " · ")
            metaLabel.stringValue = "\(summary)\n\(url.deletingLastPathComponent().path)"

            loadFileThumbnail(for: url)

        case .image(_, let thumb, let data, _, _):
            previewImageView.isHidden = false
            previewScrollView.isHidden = true
            previewImageView.imageScaling = .scaleProportionallyDown
            if let full = NSImage(data: data) {
                previewImageView.image = full
                let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
                metaLabel.stringValue = "\(Int(full.size.width))×\(Int(full.size.height)) · \(sizeStr)"
            } else {
                previewImageView.image = thumb
                metaLabel.stringValue = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
            }

        case .text(_, let value, _):
            previewImageView.isHidden = true
            previewScrollView.isHidden = false
            previewTextView.string = value.count > 2000 ? String(value.prefix(2000)) + "\n…" : value
            let lines = value.components(separatedBy: .newlines).count
            metaLabel.stringValue = "\(value.count) characters · \(lines) line\(lines == 1 ? "" : "s")"
        }
    }

    private func loadFileThumbnail(for url: URL) {
        let cacheKey = url.standardizedFileURL.path as NSString
        if let cached = Self.thumbnailCache.object(forKey: cacheKey) {
            previewImageView.image = cached
            return
        }

        if NotchFileUtilities.isImageFile(url) {
            NotchFileUtilities.workQueue.async { [weak self] in
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 560,
                    kCGImageSourceShouldCacheImmediately: true,
                ]
                var result: NSImage?
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                    result = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                } else {
                    result = NSImage(contentsOf: url)
                }
                guard let image = result else { return }
                Self.thumbnailCache.setObject(image, forKey: cacheKey)
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.isPeekingArchive else { return }
                    self.previewImageView.image = image
                }
            }
            return
        }

        if NotchFileUtilities.isPDFFile(url) {
            NotchFileUtilities.workQueue.async { [weak self] in
                guard let doc = PDFDocument(url: url),
                      let page = doc.page(at: 0) else { return }
                let thumb = page.thumbnail(of: NSSize(width: 260, height: 140), for: .mediaBox)
                let count = doc.pageCount
                Self.thumbnailCache.setObject(thumb, forKey: cacheKey)
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.isPeekingArchive else { return }
                    self.previewImageView.image = thumb
                    let existing = self.metaLabel.stringValue
                    if !existing.contains("page") {
                        self.metaLabel.stringValue = "\(count) page\(count == 1 ? "" : "s") · \(existing)"
                    }
                }
            }
            return
        }

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: NSSize(width: 260, height: 140),
            scale: scale,
            representationTypes: .all
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let img = rep?.nsImage else { return }
            Self.thumbnailCache.setObject(img, forKey: cacheKey)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isPeekingArchive else { return }
                self.previewImageView.image = img
            }
        }
    }

    // MARK: Archive Peek (Inline, No Extraction)

    @objc private func handleTogglePeekArchive() {
        guard case .file(_, let url, _, _) = item, NotchFileUtilities.isArchiveFile(url) else { return }
        if isPeekingArchive {
            isPeekingArchive = false
            previewScrollView.isHidden = true
            previewImageView.isHidden = false
            return
        }
        loadArchivePeek(for: url)
    }

    private func loadArchivePeek(for url: URL) {
        isPeekingArchive = true
        previewImageView.isHidden = true
        previewScrollView.isHidden = false
        previewTextView.string = "Reading archive contents…"

        NotchFileUtilities.peekArchive(url: url, limit: 60) { [weak self] result in
            guard let self, self.isPeekingArchive else { return }
            guard let result else {
                self.previewTextView.string = "Unable to inspect archive."
                return
            }
            if result.entries.isEmpty {
                self.previewTextView.string = "Archive is empty."
                return
            }
            var lines: [String] = []
            let summary = result.truncated
                ? "Archive · showing \(result.entries.count) of \(result.totalCount) entries"
                : "Archive · \(result.totalCount) entr\(result.totalCount == 1 ? "y" : "ies")"
            lines.append(summary)
            lines.append(String(repeating: "─", count: 36))
            for entry in result.entries {
                if let sizeText = entry.sizeText {
                    lines.append("\(entry.name)  (\(sizeText))")
                } else {
                    lines.append(entry.name)
                }
            }
            if result.truncated {
                lines.append("… \(result.totalCount - result.entries.count) more entries")
            }
            self.previewTextView.string = lines.joined(separator: "\n")
        }
    }

    // MARK: Inline Rename (FirstMouseTextField)

    @objc private func handleToggleRename() {
        if isRenaming {
            cancelRename()
        } else {
            beginRename()
        }
    }

    private func beginRename() {
        guard case .file(_, let url, _, _) = item else { return }
        isRenaming = true
        let stem = url.deletingPathExtension().lastPathComponent
        renameField.stringValue = stem.isEmpty ? url.lastPathComponent : stem
        titleLabel.isHidden = true
        renameField.isHidden = false
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKey()
        view.window?.makeFirstResponder(renameField)
        renameField.selectText(nil)
        NotchPopoverRegistry.shared.recordTypingActivity()
    }

    func closeInnerStep() -> Bool {
        guard isRenaming else { return false }
        cancelRename()
        return true
    }

    private func cancelRename() {
        isRenaming = false
        renameField.isHidden = true
        titleLabel.isHidden = false
    }

    private func commitRename() {
        guard case .file(let id, let url, let icon, _) = item else {
            cancelRename()
            return
        }
        let rawInput = renameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty, !rawInput.contains("/"), !rawInput.contains(":") else {
            NSSound.beep()
            flashStatus("Invalid name")
            return
        }

        let originalExt = url.pathExtension
        let finalName: String
        if !originalExt.isEmpty && (rawInput as NSString).pathExtension.isEmpty {
            finalName = "\(rawInput).\(originalExt)"
        } else {
            finalName = rawInput
        }

        let destURL = url.deletingLastPathComponent().appendingPathComponent(finalName)
        if destURL.standardizedFileURL == url.standardizedFileURL {
            cancelRename()
            return
        }
        if FileManager.default.fileExists(atPath: destURL.path) {
            NSSound.beep()
            flashStatus("Name exists")
            return
        }

        do {
            try FileManager.default.moveItem(at: url, to: destURL)
            item = .file(id: id, url: destURL, icon: icon, displayName: destURL.lastPathComponent)
            titleLabel.stringValue = destURL.lastPathComponent
            cancelRename()
            populatePreview()
            flashStatus("Renamed ✓")
            onRename?(destURL)
        } catch {
            NSSound.beep()
            flashStatus("Rename failed")
            onStatus?(error.localizedDescription)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if isRenaming {
            NotchPopoverRegistry.shared.recordTypingActivity()
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === renameField else { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitRename()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelRename()
            return true
        }
        return false
    }

    private func flashStatus(_ text: String) {
        statusResetWorkItem?.cancel()
        statusLabel.stringValue = text
        let work = DispatchWorkItem { [weak self] in
            self?.statusLabel.stringValue = ""
            self?.statusResetWorkItem = nil
        }
        statusResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private static func sanitizedTempStem(_ raw: String, fallback: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let stem = cleaned.isEmpty ? fallback : String(cleaned.prefix(48))
        return stem
    }

    @objc private func handleQuickLook() {
        switch item {
        case .file(_, let url, _, _):
            if !NSWorkspace.shared.open(url) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            onDismiss()

        case .image(_, _, let data, let pbType, let name):
            let ext = pbType == .tiff ? "tiff" : "png"
            let stem = Self.sanitizedTempStem((name as NSString).deletingPathExtension, fallback: "Shelf-Image")
            let suffix = String(UUID().uuidString.prefix(6)).lowercased()
            let tmp = NotchFileUtilities.outputDirectory().appendingPathComponent("\(stem)-\(suffix).\(ext)")
            if (try? data.write(to: tmp)) != nil {
                if !NSWorkspace.shared.open(tmp) {
                    NSWorkspace.shared.activateFileViewerSelecting([tmp])
                }
            } else {
                NSSound.beep()
            }
            onDismiss()

        case .text(_, let value, _):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                NSWorkspace.shared.open(url)
                onDismiss()
            } else {
                let suffix = String(UUID().uuidString.prefix(6)).lowercased()
                let tmp = NotchFileUtilities.outputDirectory().appendingPathComponent("Shelf-Text-\(suffix).txt")
                if (try? value.write(to: tmp, atomically: true, encoding: .utf8)) != nil {
                    if !NSWorkspace.shared.open(tmp) {
                        NSWorkspace.shared.activateFileViewerSelecting([tmp])
                    }
                }
                onDismiss()
            }
        }
    }

    @objc private func handleCopy() {
        onCopy()
        flashStatus("Copied ✓")
    }

    @objc private func handleAirDrop() {
        onAirDrop()
    }

    @objc private func handleRemove() {
        onRemove()
    }
}
