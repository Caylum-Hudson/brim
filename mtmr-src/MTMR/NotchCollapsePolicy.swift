import Cocoa

/// Activity tiers governing how long the expanded notch stays open once the pointer leaves.
/// Ordered from shortest to longest so `Comparable` comparisons match `collapseDelay`.
enum NotchActivityKind: Comparable {
    case idleBar
    case quickPopover
    case clipboardAndFiles
    case textInput
    /// The File Shelf and AirDrop, open while a file is fetched for them.
    case fileTray
    case cameraPreview

    var collapseDelay: TimeInterval {
        switch self {
        case .idleBar:
            return 0.85
        case .quickPopover:
            return 1.6
        case .clipboardAndFiles:
            return 3.2
        case .textInput:
            return 5.0
        case .fileTray:
            return 6.0
        case .cameraPreview:
            return 8.0
        }
    }
}

/// Immutable snapshot of notch interaction state evaluated by `NotchCollapsePolicy`.
struct NotchCollapseContext {
    let isPinned: Bool
    let heldOpenForStudio: Bool
    let isHoldingForApproval: Bool
    let isPointerInsideInteractiveSurface: Bool
    let isTrackingControl: Bool
    let isExpandedSlider: Bool
    let isActivelyTyping: Bool
    let isFileDragActive: Bool
    let isFileTrayOpen: Bool
    let activePopoverActivity: NotchActivityKind?
    let hasRecentFileActivity: Bool
    let wasSummonedByHotkeyRecently: Bool
    let hasPendingPopover: Bool
    let explicitRevealRemaining: TimeInterval

    init(
        isPinned: Bool = false,
        heldOpenForStudio: Bool = false,
        isHoldingForApproval: Bool = false,
        isPointerInsideInteractiveSurface: Bool = false,
        isTrackingControl: Bool = false,
        isExpandedSlider: Bool = false,
        isActivelyTyping: Bool = false,
        isFileDragActive: Bool = false,
        isFileTrayOpen: Bool = false,
        activePopoverActivity: NotchActivityKind? = nil,
        hasRecentFileActivity: Bool = false,
        wasSummonedByHotkeyRecently: Bool = false,
        hasPendingPopover: Bool = false,
        explicitRevealRemaining: TimeInterval = 0
    ) {
        self.isPinned = isPinned
        self.heldOpenForStudio = heldOpenForStudio
        self.isHoldingForApproval = isHoldingForApproval
        self.isPointerInsideInteractiveSurface = isPointerInsideInteractiveSurface
        self.isTrackingControl = isTrackingControl
        self.isExpandedSlider = isExpandedSlider
        self.isActivelyTyping = isActivelyTyping
        self.isFileDragActive = isFileDragActive
        self.isFileTrayOpen = isFileTrayOpen
        self.activePopoverActivity = activePopoverActivity
        self.hasRecentFileActivity = hasRecentFileActivity
        self.wasSummonedByHotkeyRecently = wasSummonedByHotkeyRecently
        self.hasPendingPopover = hasPendingPopover
        self.explicitRevealRemaining = explicitRevealRemaining
    }
}

enum NotchCollapseDecision: Equatable {
    case hold
    case collapseAfter(TimeInterval)
}

enum NotchCollapseTimerPlan: Equatable {
    case keepExisting(baseDelay: TimeInterval)
    case arm(deadline: CFAbsoluteTime, baseDelay: TimeInterval)
}

/// Pure, deterministic auto-collapse policy for Brim Notch.
enum NotchCollapsePolicy {
    static let hotkeySummonMinDelay: TimeInterval = 2.5

    /// Categorical collapse delay ignoring `explicitRevealRemaining` so callers can
    /// manage `minimumCollapseDeadline` separately from policy tier transitions.
    static func resolveBaseDelay(_ ctx: NotchCollapseContext) -> NotchCollapseDecision {
        if ctx.isPinned
            || ctx.heldOpenForStudio
            || ctx.isHoldingForApproval
            || ctx.isPointerInsideInteractiveSurface
            || ctx.isTrackingControl
            || ctx.isExpandedSlider
            || ctx.isActivelyTyping
            || ctx.isFileDragActive
            || ctx.hasPendingPopover {
            return .hold
        }

        var delay = NotchActivityKind.idleBar.collapseDelay
        if let popActivity = ctx.activePopoverActivity {
            delay = max(delay, popActivity.collapseDelay)
        }
        if ctx.isFileTrayOpen {
            delay = max(delay, NotchActivityKind.fileTray.collapseDelay)
        }
        if ctx.hasRecentFileActivity {
            delay = max(delay, NotchActivityKind.clipboardAndFiles.collapseDelay)
        }
        if ctx.wasSummonedByHotkeyRecently {
            delay = max(delay, hotkeySummonMinDelay)
        }
        return .collapseAfter(delay)
    }

    static func resolve(_ ctx: NotchCollapseContext) -> NotchCollapseDecision {
        guard case .collapseAfter(var delay) = resolveBaseDelay(ctx) else {
            return .hold
        }
        if ctx.explicitRevealRemaining > 0 {
            delay = max(delay, ctx.explicitRevealRemaining)
        }
        return .collapseAfter(delay)
    }

    static func nextTimerPlan(
        now: CFAbsoluteTime,
        baseDelay: TimeInterval,
        minimumDeadline: CFAbsoluteTime,
        existingDeadline: CFAbsoluteTime?,
        existingBaseDelay: TimeInterval?
    ) -> NotchCollapseTimerPlan {
        let freshDeadline = max(now + baseDelay, minimumDeadline)
        guard let existing = existingDeadline, let prevBase = existingBaseDelay else {
            return .arm(deadline: freshDeadline, baseDelay: baseDelay)
        }
        // Policy tier increased
        if baseDelay > prevBase + 0.05 {
            return .arm(deadline: max(existing, freshDeadline), baseDelay: baseDelay)
        }
        // Explicit reveal extended
        if minimumDeadline > existing + 0.05 {
            return .arm(deadline: minimumDeadline, baseDelay: baseDelay)
        }
        // Policy tier decreased
        if baseDelay < prevBase - 0.05 {
            if freshDeadline < existing - 0.15 {
                return .arm(deadline: max(now + 0.15, freshDeadline), baseDelay: baseDelay)
            }
            return .keepExisting(baseDelay: baseDelay)
        }
        // Unchanged tier — never postpone the running timer when moving outside the notch
        return .keepExisting(baseDelay: prevBase)
    }
}

/// Main-thread registry tracking open notch popovers and recent typing/file interactions.
/// Zero timers, 0% idle CPU.
final class NotchPopoverRegistry {
    static let shared = NotchPopoverRegistry()
    static let didChangeNotification = Notification.Name("NotchPopoverRegistryDidChange")

    static let typingGraceInterval: TimeInterval = 2.5
    static let recentFileActivityInterval: TimeInterval = 6.0

    private final class Entry {
        weak var popover: NSPopover?
        var activity: NotchActivityKind

        init(popover: NSPopover, activity: NotchActivityKind) {
            self.popover = popover
            self.activity = activity
        }
    }

    private var entries: [Entry] = []
    private var pendingPopoverCount = 0
    private var lastTypingAt: CFAbsoluteTime?
    private var lastFileActivityAt: CFAbsoluteTime?

    init() {}

    var hasPendingPopover: Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        return pendingPopoverCount > 0
    }

    func beginPendingPopover() {
        dispatchPrecondition(condition: .onQueue(.main))
        let wasEmpty = pendingPopoverCount == 0
        pendingPopoverCount += 1
        if wasEmpty {
            postDidChangeAsync()
        }
    }

    func endPendingPopover() {
        onMainAsync {
            guard self.pendingPopoverCount > 0 else { return }
            self.pendingPopoverCount -= 1
            if self.pendingPopoverCount == 0 {
                self.postDidChangeAsync()
            }
        }
    }

    func register(_ popover: NSPopover, activity: NotchActivityKind) {
        dispatchPrecondition(condition: .onQueue(.main))
        pruneClosedAndDead()

        // Snapshot other shown popovers to close, respecting approval-protected popovers.
        let othersToClose = entries.compactMap { entry -> NSPopover? in
            guard let existing = entry.popover, existing !== popover, existing.isShown else { return nil }
            if existing.behavior == .applicationDefined && NotchApprovalHold.isActive {
                return nil
            }
            return existing
        }

        // Upsert the incoming popover FIRST so synchronous popoverDidClose -> unregister(other)
        // never sees an empty registry or prematurely clears state for the new popover.
        if let existing = entries.first(where: { $0.popover === popover }) {
            existing.activity = activity
        } else {
            entries.append(Entry(popover: popover, activity: activity))
        }

        if !othersToClose.isEmpty {
            let closingSet = Set(othersToClose.map(ObjectIdentifier.init))
            entries.removeAll { entry in
                guard let existing = entry.popover else { return true }
                return closingSet.contains(ObjectIdentifier(existing))
            }
            lastTypingAt = nil
            for other in othersToClose where other.isShown {
                other.close()
            }
        }

        // Post asynchronously so AppKit finishes attaching the popover window
        // and setting `isShown = true` before observers re-evaluate collapse.
        postDidChangeAsync()
    }

    func unregister(_ popover: NSPopover) {
        onMainAsync {
            let previousCount = self.entries.count
            self.entries.removeAll { $0.popover == nil || $0.popover === popover || $0.popover?.isShown != true }
            if !self.entries.contains(where: { $0.popover?.isShown == true }) {
                self.lastTypingAt = nil
            }
            if self.entries.count != previousCount {
                self.postDidChangeAsync()
            }
        }
    }

    var longestActiveActivity: NotchActivityKind? {
        dispatchPrecondition(condition: .onQueue(.main))
        pruneDeadReferences()
        return entries.compactMap { entry -> NotchActivityKind? in
            guard entry.popover?.isShown == true else { return nil }
            return entry.activity
        }.max()
    }

    /// The pop-up opened last that is still up.
    var topShownPopover: NSPopover? {
        dispatchPrecondition(condition: .onQueue(.main))
        pruneDeadReferences()
        return entries.reversed().compactMap(\.popover).first(where: \.isShown)
    }

    /// Closes one pop-up, which no longer counts from this moment, even while it fades.
    func close(_ popover: NSPopover) {
        dispatchPrecondition(condition: .onQueue(.main))
        entries.removeAll { $0.popover == nil || $0.popover === popover }
        lastTypingAt = nil
        popover.close()
        postDidChangeAsync()
    }

    var hasShownPopover: Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        pruneDeadReferences()
        return entries.contains { $0.popover?.isShown == true }
    }

    func containsScreenPoint(_ point: NSPoint, margin: CGFloat = 8) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        pruneDeadReferences()
        for entry in entries {
            guard let popover = entry.popover,
                  popover.isShown,
                  let window = popover.contentViewController?.view.window else {
                continue
            }
            if window.frame.insetBy(dx: -margin, dy: -margin).contains(point) {
                return true
            }
        }
        return false
    }

    func closeAllPopovers() {
        dispatchPrecondition(condition: .onQueue(.main))
        let shown = entries.compactMap { entry -> NSPopover? in
            guard let popover = entry.popover, popover.isShown else { return nil }
            return popover
        }
        entries.removeAll()
        lastTypingAt = nil
        for popover in shown {
            popover.close()
        }
        if !shown.isEmpty {
            postDidChangeAsync()
        }
    }

    func recordTypingActivity() {
        onMainAsync {
            self.lastTypingAt = CFAbsoluteTimeGetCurrent()
            self.postDidChangeAsync()
        }
    }

    func recordFileActivity() {
        onMainAsync {
            self.lastFileActivityAt = CFAbsoluteTimeGetCurrent()
            self.postDidChangeAsync()
        }
    }

    func isActivelyTyping(now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let lastTypingAt else { return false }
        let elapsed = now - lastTypingAt
        guard elapsed >= 0, elapsed < Self.typingGraceInterval else { return false }
        return hasShownPopoverLocked()
    }

    /// Remaining seconds for the current typing hold, or nil if not actively typing.
    /// Used by `StudioSimulator` to schedule a single one-shot re-evaluation (no polling).
    func remainingTypingHold(now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> TimeInterval? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let lastTypingAt, hasShownPopoverLocked() else { return nil }
        let elapsed = now - lastTypingAt
        guard elapsed >= 0, elapsed < Self.typingGraceInterval else { return nil }
        return Self.typingGraceInterval - elapsed
    }

    func hasRecentFileActivity(now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let lastFileActivityAt else { return false }
        let elapsed = now - lastFileActivityAt
        return elapsed >= 0 && elapsed < Self.recentFileActivityInterval
    }

    // MARK: - Helpers (main thread only)

    private func pruneDeadReferences() {
        dispatchPrecondition(condition: .onQueue(.main))
        entries.removeAll { $0.popover == nil }
    }

    private func pruneClosedAndDead() {
        dispatchPrecondition(condition: .onQueue(.main))
        entries.removeAll { entry in
            guard let popover = entry.popover else { return true }
            return !popover.isShown
        }
    }

    private func hasShownPopoverLocked() -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        pruneDeadReferences()
        return entries.contains { $0.popover?.isShown == true }
    }

    private func postDidChangeAsync() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    private func onMainAsync(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
