//
//  WindowSnapBarItem.swift
//  MTMR
//

import ApplicationServices
import Cocoa

final class WindowSnapBarItem: NSCustomTouchBarItem {
    enum SnapAction: String, CaseIterable {
        case leftHalf
        case rightHalf
        case maximize
        case center
        case leftThird
        case centerThird
        case rightThird
        case leftTwoThirds
        case rightTwoThirds
        case nextDisplay

        static let primaryStripActions: [SnapAction] = [.leftHalf, .rightHalf, .maximize, .center]
        static let extraMenuActions: [SnapAction] = [
            .leftThird, .centerThird, .rightThird,
            .leftTwoThirds, .rightTwoThirds,
            .nextDisplay,
        ]

        var label: String {
            switch self {
            case .leftHalf: return "Snap Left Half"
            case .rightHalf: return "Snap Right Half"
            case .maximize: return "Maximize Window"
            case .center: return "Center Window"
            case .leftThird: return "Left Third (⅓)"
            case .centerThird: return "Center Third (⅓)"
            case .rightThird: return "Right Third (⅓)"
            case .leftTwoThirds: return "Left Two-Thirds (⅔)"
            case .rightTwoThirds: return "Right Two-Thirds (⅔)"
            case .nextDisplay: return "Move to Next Display"
            }
        }

        var symbolName: String {
            switch self {
            case .leftHalf: return "rectangle.lefthalf.filled"
            case .rightHalf: return "rectangle.righthalf.filled"
            case .maximize: return "arrow.up.left.and.arrow.down.right"
            case .center: return "rectangle.center.inset.filled"
            case .leftThird: return "rectangle.leadingthird.inset.filled"
            case .centerThird: return "rectangle.center.inset.filled"
            case .rightThird: return "rectangle.trailingthird.inset.filled"
            case .leftTwoThirds: return "sidebar.left"
            case .rightTwoThirds: return "sidebar.right"
            case .nextDisplay: return "display.2"
            }
        }

        var styleKey: String {
            "windowSnap.\(rawValue)"
        }
    }

    private struct ScreenMetrics {
        let cgFrame: CGRect
        let cgVisibleFrame: CGRect
    }

    private static let axQueue = DispatchQueue(label: "mtmr.windowSnap.ax", qos: .userInitiated)
    private static let stripSpacing: CGFloat = 2

    private let mode: String
    // Retained so each CustomButtonCell.parentItem weak reference remains alive.
    private var buttonItems: [CustomButtonTouchBarItem] = []

    init(identifier: NSTouchBarItem.Identifier, mode: String = "strip") {
        let normalized = mode.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mode = normalized.isEmpty ? "strip" : normalized
        super.init(identifier: identifier)
        configureView()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureView() {
        if mode == "strip" {
            var items = SnapAction.primaryStripActions.map { makeButtonItem(for: $0) }
            items.append(makeMoreMenuButton())
            buttonItems = items

            let stack = NSStackView(views: items.map { $0.view })
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.distribution = .fillEqually
            stack.spacing = Self.stripSpacing
            stack.translatesAutoresizingMaskIntoConstraints = false
            stack.setContentHuggingPriority(.defaultLow, for: .horizontal)
            stack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view = stack
        } else {
            let action = SnapAction(rawValue: mode) ?? .maximize
            let item = makeButtonItem(for: action)
            buttonItems = [item]
            view = item.view
        }
    }

    private func makeButtonItem(for action: SnapAction) -> CustomButtonTouchBarItem {
        let item = CustomButtonTouchBarItem(
            identifier: NSTouchBarItem.Identifier("\(identifier.rawValue).\(action.rawValue)"),
            title: ""
        )
        let fallback = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: action.label)
        fallback?.size = NSSize(width: 18, height: 18)
        fallback?.isTemplate = true
        item.image = StudioControlStyle.image(action.styleKey, fallback: fallback)
        item.view.setAccessibilityLabel(action.label)
        item.view.toolTip = "\(action.label) (long-press for thirds & displays)"
        item.actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.performSnap(action)
        })
        item.actions.append(ItemAction(trigger: .longTap) { [weak self, weak item] in
            guard let self, let anchor = item?.view else { return }
            self.presentMoreMenu(from: anchor)
        })
        return item
    }

    private func makeMoreMenuButton() -> CustomButtonTouchBarItem {
        let item = CustomButtonTouchBarItem(
            identifier: NSTouchBarItem.Identifier("\(identifier.rawValue).more"),
            title: ""
        )
        let fallback = NSImage(systemSymbolName: "rectangle.split.3x1", accessibilityDescription: "Thirds & Next Display")
        fallback?.size = NSSize(width: 17, height: 17)
        fallback?.isTemplate = true
        item.image = fallback
        item.view.setAccessibilityLabel("Thirds and Next Display")
        item.view.toolTip = "Thirds, Two-Thirds & Move to Next Display"
        item.actions.append(ItemAction(trigger: .singleTap) { [weak self, weak item] in
            guard let self, let anchor = item?.view else { return }
            self.presentMoreMenu(from: anchor)
        })
        return item
    }

    private func presentMoreMenu(from anchor: NSView) {
        let menu = NSMenu(title: "Window Snap")
        for action in SnapAction.extraMenuActions {
            if action == .nextDisplay {
                menu.addItem(.separator())
            }
            let menuItem = NSMenuItem(title: action.label, action: #selector(handleMenuSnap(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = action.rawValue
            if let img = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: action.label) {
                img.size = NSSize(width: 14, height: 14)
                menuItem.image = img
            }
            if action == .nextDisplay && NSScreen.screens.count < 2 {
                menuItem.isEnabled = false
                menuItem.toolTip = "Connect a second display to move windows across screens"
            }
            menu.addItem(menuItem)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.minY - 4), in: anchor)
    }

    @objc private func handleMenuSnap(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = SnapAction(rawValue: raw) else { return }
        performSnap(action)
    }

    private func performSnap(_ action: SnapAction) {
        // Without access nothing can move, so say why instead of doing nothing.
        guard AXIsProcessTrusted() else { return StudioPermissions.askForAccessibility() }
        guard let app = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return NSSound.beep() }

        let screens = Self.captureScreenMetrics()
        let fallbackVisible = screens.first?.cgVisibleFrame ?? .zero

        Self.axQueue.async {
            guard !Self.snapWindow(of: app, action: action, screens: screens, fallbackVisible: fallbackVisible) else { return }
            DispatchQueue.main.async { NSSound.beep() }
        }
    }

    #if STUDIO_SELF_TEST
    static func checkSnap(of app: pid_t, action: SnapAction, then finish: @escaping (Bool) -> Void) {
        let screens = captureScreenMetrics()
        axQueue.async {
            let moved = snapWindow(of: app, action: action, screens: screens, fallbackVisible: .zero)
            DispatchQueue.main.async { finish(moved) }
        }
    }
    #endif

    private static func captureScreenMetrics() -> [ScreenMetrics] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else {
            return []
        }
        return NSScreen.screens.map { screen in
            ScreenMetrics(
                cgFrame: convertAppKitToCG(screen.frame, primaryHeight: primaryHeight),
                cgVisibleFrame: convertAppKitToCG(screen.visibleFrame, primaryHeight: primaryHeight)
            )
        }
    }

    private static func convertAppKitToCG(_ rect: NSRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Returns false when there is no window to move, or it will not move.
    private static func snapWindow(of app: pid_t, action: SnapAction, screens: [ScreenMetrics], fallbackVisible: CGRect) -> Bool {
        let appElement = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(appElement, 1.0)

        // Some apps only name their main window.
        let window = [kAXFocusedWindowAttribute, kAXMainWindowAttribute].lazy.compactMap { name -> CFTypeRef? in
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, name as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return value
        }.first
        guard let windowRef = window else { return false }
        let windowElement = windowRef as! AXUIElement
        AXUIElementSetMessagingTimeout(windowElement, 1.0)

        let currentOrigin = copyPoint(from: windowElement, attribute: kAXPositionAttribute) ?? .zero
        let currentSize = copySize(from: windowElement, attribute: kAXSizeAttribute) ?? .zero
        let currentFrame = CGRect(origin: currentOrigin, size: currentSize)

        let currentIndex = screenIndex(for: currentFrame, screens: screens) ?? 0
        let targetFrame: CGRect
        if action == .nextDisplay {
            guard screens.count >= 2 else { return false }
            let srcVisible = screens[currentIndex].cgVisibleFrame
            let dstVisible = screens[(currentIndex + 1) % screens.count].cgVisibleFrame
            targetFrame = computeNextDisplayFrame(currentFrame: currentFrame, sourceVisible: srcVisible, destinationVisible: dstVisible)
        } else {
            let visible = screens.indices.contains(currentIndex) ? screens[currentIndex].cgVisibleFrame : fallbackVisible
            guard visible.width > 0, visible.height > 0 else { return false }
            targetFrame = computeTargetFrame(action: action, currentSize: currentSize, visibleFrame: visible)
        }

        let moved = setPoint(targetFrame.origin, on: windowElement, attribute: kAXPositionAttribute)
        setSize(targetFrame.size, on: windowElement, attribute: kAXSizeAttribute)
        // Re-apply origin after resize for apps that clamp position against the previous window size.
        setPoint(targetFrame.origin, on: windowElement, attribute: kAXPositionAttribute)
        return moved
    }

    private static func screenIndex(for windowFrame: CGRect, screens: [ScreenMetrics]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let center = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
        if let idx = screens.firstIndex(where: { $0.cgFrame.contains(center) }) {
            return idx
        }
        var best: (index: Int, area: CGFloat)?
        for (idx, screen) in screens.enumerated() {
            let intersection = screen.cgFrame.intersection(windowFrame)
            guard !intersection.isNull else { continue }
            let area = intersection.width * intersection.height
            if best == nil || area > best!.area {
                best = (idx, area)
            }
        }
        return best?.index ?? 0
    }

    static func computeNextDisplayFrame(currentFrame: CGRect, sourceVisible: CGRect, destinationVisible: CGRect) -> CGRect {
        let widthRatio = sourceVisible.width > 0 ? min(1.0, max(0.2, currentFrame.width / sourceVisible.width)) : 0.75
        let heightRatio = sourceVisible.height > 0 ? min(1.0, max(0.2, currentFrame.height / sourceVisible.height)) : 0.8
        let newWidth = floor(destinationVisible.width * widthRatio)
        let newHeight = floor(destinationVisible.height * heightRatio)
        let relX = sourceVisible.width > 0 ? max(0, min(1, (currentFrame.minX - sourceVisible.minX) / sourceVisible.width)) : 0.1
        let relY = sourceVisible.height > 0 ? max(0, min(1, (currentFrame.minY - sourceVisible.minY) / sourceVisible.height)) : 0.1
        let maxX = max(destinationVisible.minX, destinationVisible.maxX - newWidth)
        let maxY = max(destinationVisible.minY, destinationVisible.maxY - newHeight)
        let newX = min(maxX, destinationVisible.minX + floor(relX * destinationVisible.width))
        let newY = min(maxY, destinationVisible.minY + floor(relY * destinationVisible.height))
        return CGRect(x: newX, y: newY, width: newWidth, height: newHeight)
    }

    static func computeTargetFrame(action: SnapAction, currentSize: CGSize, visibleFrame: CGRect) -> CGRect {
        switch action {
        case .leftHalf:
            let width = floor(visibleFrame.width / 2)
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: width, height: visibleFrame.height)
        case .rightHalf:
            let leftWidth = floor(visibleFrame.width / 2)
            let width = visibleFrame.width - leftWidth
            return CGRect(x: visibleFrame.minX + leftWidth, y: visibleFrame.minY, width: width, height: visibleFrame.height)
        case .leftThird:
            let width = floor(visibleFrame.width / 3)
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: width, height: visibleFrame.height)
        case .centerThird:
            let oneThird = floor(visibleFrame.width / 3)
            let twoThirds = floor(visibleFrame.width * 2 / 3)
            return CGRect(x: visibleFrame.minX + oneThird, y: visibleFrame.minY, width: twoThirds - oneThird, height: visibleFrame.height)
        case .rightThird:
            let twoThirds = floor(visibleFrame.width * 2 / 3)
            return CGRect(x: visibleFrame.minX + twoThirds, y: visibleFrame.minY, width: visibleFrame.width - twoThirds, height: visibleFrame.height)
        case .leftTwoThirds:
            let width = floor(visibleFrame.width * 2 / 3)
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: width, height: visibleFrame.height)
        case .rightTwoThirds:
            let oneThird = floor(visibleFrame.width / 3)
            return CGRect(x: visibleFrame.minX + oneThird, y: visibleFrame.minY, width: visibleFrame.width - oneThird, height: visibleFrame.height)
        case .maximize, .nextDisplay:
            return visibleFrame
        case .center:
            let baseWidth = currentSize.width > 0 ? currentSize.width : floor(visibleFrame.width * 0.72)
            let baseHeight = currentSize.height > 0 ? currentSize.height : floor(visibleFrame.height * 0.78)
            let width = min(baseWidth, visibleFrame.width)
            let height = min(baseHeight, visibleFrame.height)
            let x = visibleFrame.minX + floor((visibleFrame.width - width) / 2)
            let y = visibleFrame.minY + floor((visibleFrame.height - height) / 2)
            return CGRect(x: x, y: y, width: width, height: height)
        }
    }

    private static func copyPoint(from element: AXUIElement, attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let axValue = value,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        return AXValueGetValue(axValue as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func copySize(from element: AXUIElement, attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let axValue = value,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        return AXValueGetValue(axValue as! AXValue, .cgSize, &size) ? size : nil
    }

    @discardableResult
    private static func setPoint(_ point: CGPoint, on element: AXUIElement, attribute: String) -> Bool {
        var mutablePoint = point
        guard let axValue = AXValueCreate(.cgPoint, &mutablePoint) else { return false }
        return AXUIElementSetAttributeValue(element, attribute as CFString, axValue) == .success
    }

    private static func setSize(_ size: CGSize, on element: AXUIElement, attribute: String) {
        var mutableSize = size
        guard let axValue = AXValueCreate(.cgSize, &mutableSize) else { return }
        AXUIElementSetAttributeValue(element, attribute as CFString, axValue)
    }
}
