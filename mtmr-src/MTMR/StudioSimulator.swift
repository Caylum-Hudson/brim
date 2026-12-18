import Cocoa

/// Host the controller's real item views in a panel that cannot steal keyboard focus.
final class StudioSimulator: NSPanel {
    private let surface = NSView()
    private var row: NSView?
    private var host: NSView?
    private var faceWidth: NSLayoutConstraint?
    private var faceHeight: NSLayoutConstraint?
    private var savedTranslatesAutoresizingMask: Bool?
    private var bar: NSTouchBar?
    private var preferredWidth: CGFloat {
        let saved = UserDefaults.standard.integer(forKey:"studio.simulatorWidth")
        return [1085,1004,861].contains(saved) ? CGFloat(saved) : StudioLayout.width
    }
    var renderer: String { host == nil ? "Direct AppKit views" : "AppKit NSTouchBarView" }
    private var strip: NSView?
    private var compact = false
    private var expanded = false
    var openSlider: ((Bool) -> Void)?
    var onHide: (() -> Void)?

    // Touch Bar gesture recognizers accept direct touches only. Route mouse
    // events to the same button actions, leaving slider tracking to AppKit.
    private weak var trackingButton: CustomHeightButton?
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .rightMouseDown:
            if let menu = surface.menu {
                for item in menu.items where item.tag > 0 {
                    item.state = CGFloat(item.tag) == preferredWidth ? .on : .off
                }
                NSMenu.popUpContextMenu(menu,with:event,for:surface)
                return
            }
        case .leftMouseDown:
            var hit = surface.hitTest(event.locationInWindow)
            while let view = hit {
                if let button = view as? CustomHeightButton, button.isEnabled {
                    trackingButton = button
                    button.mouseDown(with:event)
                    return
                }
                hit = view.superview
            }
        case .leftMouseDragged:
            if let button = trackingButton { button.mouseDragged(with:event); return }
        case .leftMouseUp:
            if let button = trackingButton {
                trackingButton = nil
                if button.window === self { button.mouseUp(with:event) }
                return
            }
        default: break
        }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect:NSRect(x:0,y:0,width:1105,height:46),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        title = "Touch Bar Simulator"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        appearance = NSAppearance(named:.darkAqua)
        level = .floating
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        contentView = surface
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor.black.cgColor
        surface.layer?.cornerRadius = 12
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = NSColor(white:0.22,alpha:1).cgColor
        surface.layer?.masksToBounds = true
        let menu = NSMenu()
        for width in [1085,1004,861] {
            let title = width == 861 ? "Narrow layout test · 861 pt" : "Touch Bar · \(width) pt"
            let item = menu.addItem(withTitle:title,action:#selector(resizeBar(_:)),keyEquivalent:"")
            item.tag = width
            item.target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:"Hide Touch Bar Simulator",action:#selector(hideSimulator),keyEquivalent:"").target = self
        surface.menu = menu
        NotificationCenter.default.addObserver(self,selector:#selector(positionPanel),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func resizeBar(_ sender:NSMenuItem) {
        setPreferredWidth(sender.tag)
    }

    func setPreferredWidth(_ width: Int) {
        UserDefaults.standard.set(width, forKey: "studio.simulatorWidth")
        positionPanel()
    }

    @objc private func hideSimulator() { onHide?() }

    static func panelFrame(in visible: NSRect, preferred: CGFloat = StudioLayout.width) -> NSRect {
        let width = min(preferred + 20, max(1,visible.width - 16))
        return NSRect(x:floor(visible.midX-width/2),y:visible.minY+8,width:width,height:46)
    }

    @objc private func positionPanel() {
        guard let screen = NSScreen.screens.first else { return }
        let frame = Self.panelFrame(in:screen.visibleFrame,preferred:preferredWidth)
        setFrame(frame,display:true)
        layoutContents(forPanelWidth: frame.width)
    }

    func layoutContents(forPanelWidth panelWidth: CGFloat) {
        let width = max(1, panelWidth - 20)
        let compactStripAllowance = compact ? min(CGFloat(176), max(0, width - 1)) : 0
        let face = NSRect(x: 10, y: 8, width: max(1, width - compactStripAllowance), height: 30)
        (host ?? row)?.isHidden = expanded
        if let host {
            faceWidth?.constant = face.width
            host.frame = face
            host.layoutSubtreeIfNeeded()
        } else {
            row?.frame = face
            row?.needsLayout = true
        }
        if let strip {
            if expanded {
                strip.frame = NSRect(x: 10, y: 8, width: width, height: 30)
            } else {
                let gapBeforeStrip: CGFloat = compactStripAllowance > 4 ? 4 : 0
                let stripWidth = max(1, compactStripAllowance - gapBeforeStrip)
                let stripX = max(10, 10 + width - stripWidth)
                strip.frame = NSRect(x: stripX, y: 8, width: stripWidth, height: 30)
            }
            let gap: CGFloat = expanded ? 5 : 1
            let count = max(1, strip.subviews.count)
            let step = (strip.bounds.width + gap) / CGFloat(count)
            for (index, button) in strip.subviews.enumerated() {
                let x = (CGFloat(index) * step).rounded()
                let end = (CGFloat(index + 1) * step).rounded()
                button.frame = NSRect(x: x, y: 0, width: max(1, end - x - gap), height: 30)
            }
        }
        surface.layoutSubtreeIfNeeded()
    }

    private static func containsStandardButton(_ view: NSView) -> Bool {
        if let button = view as? NSButton, !(button is CustomHeightButton) {
            return true
        }
        return view.subviews.contains(where: containsStandardButton)
    }

    func show(_ content: NSView, keepStrip: Bool, touchBar: NSTouchBar? = nil) {
        if row !== content || compact != keepStrip || bar !== touchBar {
            detachRow()
            bar = touchBar
            row = content
            savedTranslatesAutoresizingMask = content.translatesAutoresizingMaskIntoConstraints
            let initialWidth = max(1, preferredWidth - (keepStrip ? 176 : 0))
            let size = NSSize(width: initialWidth, height: 30)
            if let touchBar, !Self.containsStandardButton(content) {
                content.translatesAutoresizingMaskIntoConstraints = false
                let widthConstraint = content.widthAnchor.constraint(equalToConstant: size.width)
                widthConstraint.priority = .init(999)
                let heightConstraint = content.heightAnchor.constraint(equalToConstant: 30)
                heightConstraint.priority = .init(999)
                widthConstraint.isActive = true
                heightConstraint.isActive = true
                faceWidth = widthConstraint
                faceHeight = heightConstraint
                if let native = StudioCreateTouchBarHost(touchBar, NSRect(origin: .zero, size: size)) {
                    if content.isDescendant(of: native) {
                        host = native
                        surface.addSubview(native)
                    } else {
                        StudioDetachTouchBarHost(native)
                        widthConstraint.isActive = false
                        heightConstraint.isActive = false
                        faceWidth = nil
                        faceHeight = nil
                        content.translatesAutoresizingMaskIntoConstraints = true
                        content.autoresizingMask = []
                        content.frame = NSRect(origin: .zero, size: size)
                        surface.addSubview(content)
                    }
                } else {
                    widthConstraint.isActive = false
                    heightConstraint.isActive = false
                    faceWidth = nil
                    faceHeight = nil
                    content.translatesAutoresizingMaskIntoConstraints = true
                    content.autoresizingMask = []
                    content.frame = NSRect(origin: .zero, size: size)
                    surface.addSubview(content)
                }
            } else {
                content.translatesAutoresizingMaskIntoConstraints = true
                content.autoresizingMask = []
                content.frame = NSRect(origin: .zero, size: size)
                surface.addSubview(content)
            }
            compact = keepStrip
            expanded = false
            rebuildStrip()
        }
        positionPanel()
        orderFrontRegardless()
    }

    private func detachRow() {
        trackingButton?.cancelSimulatorInteraction()
        trackingButton = nil
        faceWidth?.isActive = false
        faceWidth = nil
        faceHeight?.isActive = false
        faceHeight = nil
        if let host {
            StudioDetachTouchBarHost(host)
            host.removeFromSuperview()
            self.host = nil
        }
        bar = nil
        if let row {
            row.removeFromSuperview()
            if let saved = savedTranslatesAutoresizingMask {
                row.translatesAutoresizingMaskIntoConstraints = saved
            }
            self.row = nil
        }
        savedTranslatesAutoresizingMask = nil
    }

    func clear() {
        orderOut(nil)
        detachRow()
        strip?.removeFromSuperview()
        strip = nil
    }

    private func rebuildStrip() {
        strip?.removeFromSuperview()
        strip = nil
        guard compact else { return }
        let entries: [(String,String,Int32)] = expanded ? [
            ("chevron.right","Collapse",-1),("sun.min","Dim display",NX_KEYTYPE_BRIGHTNESS_DOWN),
            ("sun.max","Brighten display",NX_KEYTYPE_BRIGHTNESS_UP),
            ("light.min","Dim keyboard",NX_KEYTYPE_ILLUMINATION_DOWN),
            ("light.max","Brighten keyboard",NX_KEYTYPE_ILLUMINATION_UP),
            ("backward.fill","Previous",NX_KEYTYPE_PREVIOUS),("playpause.fill","Play or pause",NX_KEYTYPE_PLAY),
            ("forward.fill","Next",NX_KEYTYPE_NEXT),("speaker.slash.fill","Mute",NX_KEYTYPE_MUTE),
            ("speaker.wave.1.fill","Volume down",NX_KEYTYPE_SOUND_DOWN),
            ("speaker.wave.3.fill","Volume up",NX_KEYTYPE_SOUND_UP)
        ] : [
            ("chevron.left","Expand",-1),("sun.max.fill","Brightness",-2),
            ("speaker.wave.2.fill","Volume",-3),("speaker.slash.fill","Mute",NX_KEYTYPE_MUTE),
            ("waveform.circle.fill","Siri",-4)
        ]
        let buttons = entries.map { symbol, label, code -> NSButton in
            let button = NSButton(image:NSImage(systemSymbolName:symbol,accessibilityDescription:label) ?? NSImage(),
                                  target:self,action:#selector(stripClick(_:)))
            if code == -4, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.siri.launcher") {
                let icon = NSWorkspace.shared.icon(forFile:app.path)
                icon.size = NSSize(width:22,height:22)
                button.image = icon
            }
            button.tag = Int(code)
            button.toolTip = label
            button.isBordered = false
            button.contentTintColor = .white
            button.wantsLayer = true
            button.layer?.backgroundColor = NSColor(white:0.24,alpha:1).cgColor
            button.layer?.cornerRadius = 5
            button.imageScaling = .scaleProportionallyDown
            return button
        }
        let stack = NSView()
        stack.identifier = .init("simulator.strip")
        for button in buttons { stack.addSubview(button) }
        surface.addSubview(stack)
        strip = stack
    }

    @objc private func stripClick(_ sender: NSButton) {
        switch sender.tag {
        case -1: expanded.toggle(); rebuildStrip(); positionPanel()
        case -2,-3: openSlider?(sender.tag == -3)
        case -4:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.siri.launcher") {
                NSWorkspace.shared.openApplication(at:url,configuration:.init(),completionHandler:nil)
            } else { NSSound.beep() }
        default: HIDPostAuxKey(Int32(sender.tag))
        }
    }
}
