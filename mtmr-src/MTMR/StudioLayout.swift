import Cocoa

/// A shared 1085-unit layout scales to the width macOS gives the custom bar.
enum StudioLayout {
    static let width: CGFloat = 1085
    static func precise(_ definitions: [BarItemDefinition]) -> Bool {
        definitions.contains { if case .studioPosition? = $0.additionalParameters[.studioPosition] { return true }; return false }
    }
    static func frames(_ definitions: [BarItemDefinition], preferredContentWidths: [Int: CGFloat] = [:]) -> [CGRect] {
        var frames = Array(repeating:CGRect.zero,count:definitions.count)
        func isAutoResizingDock(_ index: Int) -> Bool {
            if case let .dock(autoResize: enabled, filter: _) = definitions[index].type { return enabled }
            return false
        }
        func isAutoFitSystemMonitor(_ index: Int) -> Bool {
            guard case .systemMonitor(metrics: _) = definitions[index].type,
                  case let .autoFitContent(enabled)? = definitions[index].additionalParameters[.autoFitContent] else { return false }
            return enabled
        }
        for alignment: Align in [.left,.center,.right] {
            let indices = definitions.indices.filter { definitions[$0].align == alignment }
            func itemWidth(_ index: Int) -> CGFloat {
                if isAutoResizingDock(index), let preferred = preferredContentWidths[index] {
                    return min(width, max(0, preferred))
                }
                if isAutoFitSystemMonitor(index), let preferred = preferredContentWidths[index] {
                    return min(width, max(24, preferred))
                }
                let configured: CGFloat
                if case let .width(value)? = definitions[index].additionalParameters[.width] {
                    configured = min(width, max(24, value))
                } else {
                    configured = 64
                }
                return min(width, max(configured, preferredContentWidths[index] ?? 0))
            }
            let total = indices.reduce(CGFloat(0)) { $0 + itemWidth($1) } + CGFloat(max(0,indices.count-1))*4
            var cursor: CGFloat = alignment == .left ? 0 : alignment == .right ? width-total : (width-total)/2
            for index in indices {
                let itemWidth = itemWidth(index)
                var x = cursor
                let hasSavedPosition: Bool
                if case let .studioPosition(value)? = definitions[index].additionalParameters[.studioPosition] {
                    x = value
                    hasSavedPosition = true
                } else {
                    hasSavedPosition = false
                }
                let frameX: CGFloat
                if hasSavedPosition {
                    // Keep a user's explicit X even when a wider live label reaches
                    // the edge; clipping is preferable to silently moving controls.
                    frameX = max(0, x.rounded())
                } else {
                    let maxX = isAutoResizingDock(index) ? width : width-itemWidth
                    frameX = min(maxX, max(0, x.rounded()))
                }
                frames[index] = CGRect(x:frameX,y:0,width:itemWidth,height:30)
                cursor += itemWidth+4
            }
        }
        for index in definitions.indices where isAutoResizingDock(index) {
            let x = frames[index].minX
            let nextItemX = frames.indices.filter { $0 != index && frames[$0].minX >= x }
                .map { frames[$0].minX }.min()
            let limit = nextItemX ?? width
            let gap: CGFloat = nextItemX == nil ? 0 : 4
            let available = max(0, limit - x - gap)
            frames[index].size.width = min(frames[index].width, available)
        }
        return frames
    }
}

final class StudioPositionedView: NSView {
    private let controlFrames: [CGRect]
    private let frameProvider: ([Int: CGFloat]) -> [CGRect]
    private var autoResizingDocks: [Int: AppScrubberTouchBarItem] = [:]
    private var contentWidthItems: [Int: CustomButtonTouchBarItem] = [:]
    private var fixedContentMinimumWidths: [Int: CGFloat] = [:]
    init(views: [NSView], frames: [CGRect], frameProvider: @escaping ([Int: CGFloat]) -> [CGRect]) {
        controlFrames = frames
        self.frameProvider = frameProvider
        super.init(frame:NSRect(x:0,y:0,width:StudioLayout.width,height:30))
        for view in views {
            NSLayoutConstraint.deactivate(view.constraints.filter { $0.firstAttribute == .width })
            addSubview(view)
        }
        setContentHuggingPriority(NSLayoutConstraint.Priority(1),for:.horizontal)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1),for:.horizontal)
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) is not supported") }
    override var intrinsicContentSize: NSSize { NSSize(width:StudioLayout.width,height:30) }
    func attachAutoResizingDock(_ dock: AppScrubberTouchBarItem, at index: Int) {
        autoResizingDocks[index] = dock
        dock.usePositionedWidth { [weak self] in self?.needsLayout = true }
        needsLayout = true
    }
    func attachContentWidthItem(_ item: CustomButtonTouchBarItem, at index: Int) {
        contentWidthItems[index] = item
        item.studioContentWidthDidChange = { [weak self] in self?.needsLayout = true }
        needsLayout = true
    }
    func attachFixedMinimumContentWidth(_ width: CGFloat, at index: Int) {
        fixedContentMinimumWidths[index] = max(24,width)
        needsLayout = true
    }
    /// Set by the notch in pieces: one frame per subview, in the same order.
    /// `nil` goes back to the saved positions.
    var tileFrames: [NSRect]? { didSet { if tileFrames != oldValue { needsLayout = true } } }

    /// The order the user sees, left to right.
    /// Without positions set by hand, the saved order is the order: a crowded row's
    /// left, center and right groups can overlap, so their x alone would mix them up.
    var isPlacedByHand = true
    var visualOrder: [Int] {
        guard isPlacedByHand else { return Array(subviews.indices) }
        return subviews.indices.sorted { a, b in
            let x = controlFrames.indices.contains(a) ? controlFrames[a].minX : 0
            let y = controlFrames.indices.contains(b) ? controlFrames[b].minX : 0
            return x == y ? a < b : x < y
        }
    }

    /// Where each control sits in the saved 1085-unit layout.
    func savedFrame(at index: Int) -> CGRect? { controlFrames.indices.contains(index) ? controlFrames[index] : nil }

    /// The width a Dock, slider or dial wants in the notch.
    func naturalWidth(at index: Int) -> CGFloat? {
        if let dock = autoResizingDocks[index] { return dock.naturalContentWidth }
        guard controlFrames.indices.contains(index) else { return nil }
        return max(controlFrames[index].width, fixedContentMinimumWidths[index] ?? 0)
    }

    struct MinimumWidthEntry {
        let frame: NSRect
        let minimumWidth: CGFloat
        let isProtectedIcon: Bool
    }

    static func minimumIconControlWidth(
        for view: NSView,
        minimumIconWidth: CGFloat = NotchPopoverStyle.minIconControlWidth
    ) -> CGFloat? {
        if let button = view as? CustomHeightButton {
            return (button.attributedTitle.length == 0 && button.image != nil) ? minimumIconWidth : nil
        }
        if let button = view as? NSButton {
            return (button.title.isEmpty && button.image != nil) ? minimumIconWidth : nil
        }
        if let stack = view as? NSStackView {
            let arranged = stack.arrangedSubviews.filter { !$0.isHidden }
            let hasIconButton = arranged.contains {
                ($0 as? NSButton).map { $0.title.isEmpty && $0.image != nil } ?? false
            }
            guard hasIconButton else { return nil }
            var total: CGFloat = 0
            for child in arranged {
                if let btn = child as? NSButton, btn.title.isEmpty, btn.image != nil {
                    total += minimumIconWidth
                } else {
                    var w = child.fittingSize.width
                    if !w.isFinite || w <= 1 { w = child.frame.width }
                    total += max(1, ceil(w))
                }
            }
            total += stack.spacing * CGFloat(max(0, arranged.count - 1))
            return total
        }
        return nil
    }

    static func enforceNestedIconMinimums(
        in view: NSView,
        minimumIconWidth: CGFloat = NotchPopoverStyle.minIconControlWidth
    ) {
        guard let stack = view as? NSStackView else { return }
        for child in stack.arrangedSubviews where !child.isHidden {
            guard let btn = child as? NSButton, btn.title.isEmpty, btn.image != nil else { continue }
            btn.constraints
                .filter { $0.firstAttribute == .width && $0.constant < minimumIconWidth }
                .forEach { $0.constant = minimumIconWidth }
            if btn.frame.width > 0 && btn.frame.width < minimumIconWidth {
                btn.frame.size.width = minimumIconWidth
            }
        }
    }

    /// Lane- and cluster-preserving minimum-width resolution.
    /// Entries separated by more than `clusterGapThreshold` are treated as distinct alignment lanes
    /// (e.g. a center transport cluster vs a right-aligned clock) so widening an icon never repacks
    /// the whole bar or collapses intentional gaps between lanes.
    static func resolveClusterFrames(
        _ entries: [MinimumWidthEntry],
        availableWidth: CGFloat,
        clusterGapThreshold: CGFloat = 16,
        collisionGap: CGFloat = 4
    ) -> [NSRect]? {
        guard !entries.isEmpty, availableWidth > 0 else { return nil }
        let hasNarrowIcon = entries.contains {
            $0.isProtectedIcon && $0.frame.width + 0.5 < $0.minimumWidth
        }
        let hasIconOverlap = entries.indices.dropFirst().contains { i in
            (entries[i].isProtectedIcon || entries[i - 1].isProtectedIcon)
                && entries[i].frame.minX < entries[i - 1].frame.maxX - 0.5
        }
        let hasOutOfBoundsIcon = entries.contains {
            $0.isProtectedIcon && ($0.frame.maxX > availableWidth + 0.5 || $0.frame.minX < -0.5)
        }
        guard hasNarrowIcon || hasIconOverlap || hasOutOfBoundsIcon else { return nil }

        // Partition ordered entries into clusters separated by gaps > clusterGapThreshold.
        var clusters: [Range<Int>] = []
        var clusterStart = 0
        var clusterMaxX = entries[0].frame.maxX
        for i in 1..<entries.count {
            let gapToNext = entries[i].frame.minX - clusterMaxX
            if gapToNext > clusterGapThreshold {
                clusters.append(clusterStart..<i)
                clusterStart = i
                clusterMaxX = entries[i].frame.maxX
            } else {
                clusterMaxX = max(clusterMaxX, entries[i].frame.maxX)
            }
        }
        clusters.append(clusterStart..<entries.count)

        var resolved = entries.map(\.frame)
        var previousClusterMaxX: CGFloat? = nil

        for (clusterIndex, range) in clusters.enumerated() {
            let sliceHasNarrowIcon = range.contains {
                entries[$0].isProtectedIcon && entries[$0].frame.width + 0.5 < entries[$0].minimumWidth
            }
            let sliceHasIconOverlap = (range.lowerBound + 1..<range.upperBound).contains { i in
                (entries[i].isProtectedIcon || entries[i - 1].isProtectedIcon)
                    && entries[i].frame.minX < entries[i - 1].frame.maxX - 0.5
            }
            let sliceHasOutOfBoundsIcon = range.contains { idx in
                let entry = entries[idx]
                return entry.isProtectedIcon
                    && (entry.frame.maxX > availableWidth + 0.5 || entry.frame.minX < -0.5)
            }
            guard sliceHasNarrowIcon || sliceHasIconOverlap || sliceHasOutOfBoundsIcon else {
                previousClusterMaxX = range.map { resolved[$0].maxX }.max()
                continue
            }

            let leftLimit: CGFloat = previousClusterMaxX.map { max(0, $0 + collisionGap) } ?? 0
            let nextClusterOriginalMinX: CGFloat? = clusterIndex + 1 < clusters.count
                ? entries[clusters[clusterIndex + 1].lowerBound].frame.minX
                : nil
            let rightLimit: CGFloat = nextClusterOriginalMinX.map { min(availableWidth, $0 - collisionGap) } ?? availableWidth

            var widths = range.map { index -> CGFloat in
                let entry = entries[index]
                let baseWidth = max(1, entry.frame.width)
                return entry.isProtectedIcon ? max(baseWidth, entry.minimumWidth) : baseWidth
            }
            let minWidths = range.map { entries[$0].minimumWidth }
            let origMinXs = range.map { entries[$0].frame.minX }

            // Compute projected positions preserving any existing gap >= collisionGap.
            func sweepForward(from startXs: [CGFloat], widths: [CGFloat], floorX: CGFloat) -> [CGFloat] {
                var xs = Array(repeating: CGFloat(0), count: startXs.count)
                var prevMax: CGFloat? = nil
                for k in startXs.indices {
                    let minAllowed = prevMax.map { $0 + collisionGap } ?? floorX
                    let x = max(minAllowed, max(floorX, startXs[k]))
                    xs[k] = x
                    prevMax = x + widths[k]
                }
                return xs
            }

            var xs = sweepForward(from: origMinXs, widths: widths, floorX: leftLimit)
            let projectedEnd = (xs.last ?? 0) + (widths.last ?? 0)
            var overflow = projectedEnd - rightLimit

            // Reclaim overflow only from flexible text-bearing neighbors inside this same cluster.
            if overflow > 0 {
                let flex = widths.indices.map { k -> CGFloat in
                    let entry = entries[range.lowerBound + k]
                    return entry.isProtectedIcon ? 0 : max(0, widths[k] - minWidths[k])
                }
                let totalFlex = flex.reduce(0, +)
                if totalFlex > 0 {
                    for k in widths.indices where flex[k] > 0 && overflow > 0 {
                        let take = min(flex[k], ceil(overflow * (flex[k] / totalFlex)))
                        widths[k] -= take
                        overflow -= take
                    }
                    if overflow > 0 {
                        for k in widths.indices where overflow > 0 {
                            let entry = entries[range.lowerBound + k]
                            guard !entry.isProtectedIcon else { continue }
                            let room = max(0, widths[k] - minWidths[k])
                            if room > 0 {
                                let take = min(room, overflow)
                                widths[k] -= take
                                overflow -= take
                            }
                        }
                    }
                }
                xs = sweepForward(from: origMinXs, widths: widths, floorX: leftLimit)
            }

            // If still protruding past the cluster's right boundary, nudge backward within [leftLimit, rightLimit].
            if let lastK = xs.indices.last, xs[lastK] + widths[lastK] > rightLimit {
                xs[lastK] = rightLimit - widths[lastK]
                if xs.count > 1 {
                    for k in stride(from: xs.count - 2, through: 0, by: -1) {
                        let maxAllowed = xs[k + 1] - collisionGap - widths[k]
                        xs[k] = min(xs[k], maxAllowed)
                    }
                }
                if let firstX = xs.first, firstX < leftLimit {
                    xs = sweepForward(from: xs, widths: widths, floorX: leftLimit)
                }
            }

            for (offset, index) in range.enumerated() {
                let original = entries[index].frame
                resolved[index] = NSRect(
                    x: floor(xs[offset]),
                    y: original.minY,
                    width: round(widths[offset]),
                    height: original.height
                )
            }
            previousClusterMaxX = range.map { resolved[$0].maxX }.max()
        }

        return resolved
    }

    override func layout() {
        super.layout()
        if let tileFrames, tileFrames.count == subviews.count {
            for (index, (view, frame)) in zip(subviews, tileFrames).enumerated() {
                view.translatesAutoresizingMaskIntoConstraints = true
                view.frame = frame
                autoResizingDocks[index]?.fitContent(to: frame.width)
            }
            return
        }
        let scale = max(0.01, bounds.width/StudioLayout.width)
        var preferredWidths = contentWidthItems.mapValues { $0.studioNaturalContentWidth / scale }
        for (index, dock) in autoResizingDocks {
            preferredWidths[index] = dock.naturalContentWidth / scale
        }
        for (index, minimumWidth) in fixedContentMinimumWidths {
            preferredWidths[index] = max(preferredWidths[index] ?? 0,minimumWidth / scale)
        }
        let inSimulator = window is StudioSimulator
        if inSimulator {
            let minIconWidth = NotchPopoverStyle.minIconControlWidth
            for (index, view) in subviews.enumerated() {
                Self.enforceNestedIconMinimums(in: view, minimumIconWidth: minIconWidth)
                if let required = Self.minimumIconControlWidth(for: view, minimumIconWidth: minIconWidth) {
                    preferredWidths[index] = max(preferredWidths[index] ?? 0, required / scale)
                }
            }
        }
        let providedFrames = frameProvider(preferredWidths)
        let frames = providedFrames.count == subviews.count ? providedFrames : controlFrames
        for (index, (view,frame)) in zip(subviews,frames).enumerated() {
            view.translatesAutoresizingMaskIntoConstraints = true
            view.frame = NSRect(x:frame.minX*scale,y:0,width:frame.width*scale,height:bounds.height)
            autoResizingDocks[index]?.fitContent(to: frame.width*scale)
        }
        if inSimulator {
            let visibleIndices = subviews.indices.filter { !subviews[$0].isHidden }
                .sorted { subviews[$0].frame.minX < subviews[$1].frame.minX }
            let entries = visibleIndices.map { index -> MinimumWidthEntry in
                let view = subviews[index]
                if let required = Self.minimumIconControlWidth(for: view) {
                    return MinimumWidthEntry(frame: view.frame, minimumWidth: required, isProtectedIcon: true)
                }
                var minWidth: CGFloat = 40
                if let button = view as? CustomHeightButton {
                    let hasTitle = button.attributedTitle.length > 0
                    let hasImage = button.image != nil
                    if hasTitle { minWidth = hasImage ? 48 : 40 }
                    if (button.cell as? CustomButtonCell)?.parentItem is MusicBarItem {
                        minWidth = min(max(1, view.frame.width), 64)
                    }
                } else if let button = view as? NSButton {
                    minWidth = button.title.isEmpty ? NotchPopoverStyle.minIconControlWidth : 40
                } else if view is NotchFileShelfView {
                    minWidth = min(max(1, view.frame.width), 34)
                } else {
                    minWidth = max(1, view.frame.width)
                }
                return MinimumWidthEntry(frame: view.frame, minimumWidth: minWidth, isProtectedIcon: false)
            }
            if let resolved = Self.resolveClusterFrames(entries, availableWidth: bounds.width) {
                for (index, frame) in zip(visibleIndices, resolved) {
                    subviews[index].frame = frame
                }
            }
        }
    }
}
