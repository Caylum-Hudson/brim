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

        var label: String {
            switch self {
            case .leftHalf: return "Snap Left Half"
            case .rightHalf: return "Snap Right Half"
            case .maximize: return "Maximize Window"
            case .center: return "Center Window"
            }
        }

        var symbolName: String {
            switch self {
            case .leftHalf: return "rectangle.lefthalf.filled"
            case .rightHalf: return "rectangle.righthalf.filled"
            case .maximize: return "arrow.up.left.and.arrow.down.right"
            case .center: return "rectangle.center.inset.filled"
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
            let items = SnapAction.allCases.map { makeButtonItem(for: $0) }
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
        item.view.toolTip = action.label
        item.actions.append(ItemAction(trigger: .singleTap) { [weak self] in
            self?.performSnap(action)
        })
        return item
    }

    private func performSnap(_ action: SnapAction) {
        guard AXIsProcessTrusted() else {
            NSSound.beep()
            return
        }

        let screens = Self.captureScreenMetrics()
        let fallbackVisible = screens.first?.cgVisibleFrame ?? .zero

        Self.axQueue.async {
            Self.snapFocusedWindow(action: action, screens: screens, fallbackVisible: fallbackVisible)
        }
    }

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

    private static func snapFocusedWindow(action: SnapAction, screens: [ScreenMetrics], fallbackVisible: CGRect) {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 1.0)
        var appValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedApplicationAttribute as CFString, &appValue) == .success,
              let appRef = appValue,
              CFGetTypeID(appRef) == AXUIElementGetTypeID() else {
            return
        }
        let appElement = appRef as! AXUIElement
        AXUIElementSetMessagingTimeout(appElement, 1.0)

        var windowValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue) == .success,
              let windowRef = windowValue,
              CFGetTypeID(windowRef) == AXUIElementGetTypeID() else {
            return
        }
        let windowElement = windowRef as! AXUIElement
        AXUIElementSetMessagingTimeout(windowElement, 1.0)

        let currentOrigin = copyPoint(from: windowElement, attribute: kAXPositionAttribute) ?? .zero
        let currentSize = copySize(from: windowElement, attribute: kAXSizeAttribute) ?? .zero
        let currentFrame = CGRect(origin: currentOrigin, size: currentSize)

        let visible = targetVisibleFrame(for: currentFrame, screens: screens) ?? fallbackVisible
        guard visible.width > 0, visible.height > 0 else { return }

        let targetFrame = computeTargetFrame(action: action, currentSize: currentSize, visibleFrame: visible)
        setPoint(targetFrame.origin, on: windowElement, attribute: kAXPositionAttribute)
        setSize(targetFrame.size, on: windowElement, attribute: kAXSizeAttribute)
        // Re-apply origin after resize for apps that clamp position against the previous window size.
        setPoint(targetFrame.origin, on: windowElement, attribute: kAXPositionAttribute)
    }

    private static func targetVisibleFrame(for windowFrame: CGRect, screens: [ScreenMetrics]) -> CGRect? {
        guard !screens.isEmpty else { return nil }
        let center = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
        if let containing = screens.first(where: { $0.cgFrame.contains(center) }) {
            return containing.cgVisibleFrame
        }
        var best: (screen: ScreenMetrics, area: CGFloat)?
        for screen in screens {
            let intersection = screen.cgFrame.intersection(windowFrame)
            guard !intersection.isNull else { continue }
            let area = intersection.width * intersection.height
            if best == nil || area > best!.area {
                best = (screen, area)
            }
        }
        return best?.screen.cgVisibleFrame ?? screens.first?.cgVisibleFrame
    }

    private static func computeTargetFrame(action: SnapAction, currentSize: CGSize, visibleFrame: CGRect) -> CGRect {
        switch action {
        case .leftHalf:
            let width = floor(visibleFrame.width / 2)
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: width, height: visibleFrame.height)
        case .rightHalf:
            let leftWidth = floor(visibleFrame.width / 2)
            let width = visibleFrame.width - leftWidth
            return CGRect(x: visibleFrame.minX + leftWidth, y: visibleFrame.minY, width: width, height: visibleFrame.height)
        case .maximize:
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

    private static func setPoint(_ point: CGPoint, on element: AXUIElement, attribute: String) {
        var mutablePoint = point
        guard let axValue = AXValueCreate(.cgPoint, &mutablePoint) else { return }
        AXUIElementSetAttributeValue(element, attribute as CFString, axValue)
    }

    private static func setSize(_ size: CGSize, on element: AXUIElement, attribute: String) {
        var mutableSize = size
        guard let axValue = AXValueCreate(.cgSize, &mutableSize) else { return }
        AXUIElementSetAttributeValue(element, attribute as CFString, axValue)
    }
}
