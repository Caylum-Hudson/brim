//
//  CustomSlider.swift
//  MTMR
//
//  Created by Anton Palgunov on 15/04/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import Foundation

class CustomSliderCell: NSSliderCell {
    var knobImage: NSImage?
    private var _barRect: NSRect = .zero

    required init(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }

    override init() {
        super.init()
    }

    init(knob: NSImage?) {
        knobImage = knob
        super.init()
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        // The Liquid Glass module behind the slider draws it.
        if (controlView as? CustomSlider)?.showsGlass == true { return }
        super.draw(withFrame: cellFrame, in: controlView)
    }

    override func drawKnob(_ knobRect: NSRect) {
        guard let knobImage, _barRect.width > 0 else {
            super.drawKnob(knobRect)
            return
        }

        drawBar(inside: _barRect, flipped: true)

        let x = (knobRect.origin.x * (_barRect.size.width - (knobImage.size.width - knobRect.size.width)) / _barRect.size.width) + 1
        let y = knobRect.origin.y + 3

        knobImage.draw(
            at: NSPoint(x: x, y: y),
            from: NSZeroRect,
            operation: NSCompositingOperation.sourceOver,
            fraction: 1
        )
    }

    override func drawBar(inside aRect: NSRect, flipped _: Bool) {
        guard aRect.width > 0, maxValue > minValue else { return }
        _barRect = aRect

        let barRadius = CGFloat(2)

        var bgRect = aRect
        bgRect.size.height = CGFloat(4)

        let bg = NSBezierPath(roundedRect: bgRect, xRadius: barRadius, yRadius: barRadius)
        NSColor.lightGray.setFill()
        bg.fill()

        var activeRect = bgRect

        activeRect.size.width = CGFloat((Double(bgRect.size.width) / (maxValue - minValue)) * (doubleValue - minValue))
        let active = NSBezierPath(roundedRect: activeRect, xRadius: barRadius, yRadius: barRadius)
        NSColor.darkGray.setFill()
        active.fill()
    }
}

class CustomSlider: NSSlider {
    var currentValue: CGFloat = 0

    /// What Control Center calls this slider, and the symbols at the ends of its track.
    struct GlassKind {
        let title: String, low: String, high: String
        static let volume = GlassKind(title: "Sound", low: "speaker.fill", high: "speaker.wave.3.fill")
        static let brightness = GlassKind(title: "Display", low: "sun.min.fill", high: "sun.max.fill")
    }
    /// Set for a slider that sits on the notch as a Liquid Glass module of its own.
    private(set) var glassKind: GlassKind?
    var showsGlass: Bool { glassKind != nil && NotchGlass.isOn && (window as? StudioSimulator)?.showsTiles == true }

    /// Call before the slider is given its range and value.
    func makeGlass(_ kind: GlassKind) {
        glassKind = kind
        cell = CustomSliderCell()
    }

    /// The sound module's round button, and Brim's sound output pop-up it opens.
    private var outputButton: NSButton?
    private lazy var output = AudioOutputBarItem(identifier: .init("glass.output"))

    private func placeOutputButton() {
        guard showsGlass, glassKind?.title == GlassKind.volume.title, NotchGlassView.hasOutput(width: bounds.width) else {
            outputButton?.removeFromSuperview()
            outputButton = nil
            setAccessibilityCustomActions(nil)
            return
        }
        let button = outputButton ?? FirstMouseButton(title: "", target: self, action: #selector(chooseOutput))
        var frame = NotchGlassView.outputButton(width: bounds.width)
        if !isFlipped { frame.origin.y = bounds.height - frame.maxY }
        button.frame = frame
        guard outputButton == nil else { return }
        button.isTransparent = true
        button.toolTip = "Choose where sound plays"
        button.setAccessibilityLabel("Sound Output")
        addSubview(button)
        outputButton = button
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Sound Output") { [weak self] in
            self?.chooseOutput()
            return true
        }])
    }

    @objc private func chooseOutput() {
        guard let button = outputButton, (window as? StudioSimulator)?.selectsInsteadOfActing(self) != true else { return }
        output.togglePopover(from: button)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if glassKind != nil { placeOutputButton() }
    }

    override var floatValue: Float { didSet { NotchGlass.refresh(self) } }
    override var doubleValue: Double { didSet { NotchGlass.refresh(self) } }
    override var isEnabled: Bool { didSet { NotchGlass.refresh(self) } }

    override func viewWillDraw() {
        super.viewWillDraw()
        if showsGlass { NotchGlass.attachIfShown(self) }
        if glassKind != nil { placeOutputButton() }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        showsGlass || super.acceptsFirstMouse(for: event)
    }

    // The module's track is not where the control's own would be.
    override func mouseDown(with event: NSEvent) {
        guard showsGlass else { return super.mouseDown(with: event) }
        follow(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard showsGlass else { return super.mouseDragged(with: event) }
        follow(event)
    }

    override func mouseUp(with event: NSEvent) {
        guard showsGlass else { return super.mouseUp(with: event) }
    }

    private func follow(_ event: NSEvent) {
        guard isEnabled, let kind = glassKind else { return }
        let (from, to) = NotchGlassView.track(width: bounds.width, low: kind.low, high: kind.high, output: kind.title == GlassKind.volume.title)
        guard to > from else { return }
        let part = min(1, max(0, (convert(event.locationInWindow, from: nil).x - from) / (to - from)))
        doubleValue = minValue + Double(part) * (maxValue - minValue)
        sendAction(action, to: target)
    }

    override func accessibilityPerformIncrement() -> Bool {
        if let notch = window as? StudioSimulator, notch.selectsInsteadOfActing(self) { return true }
        return super.accessibilityPerformIncrement()
    }

    override func accessibilityPerformDecrement() -> Bool {
        if let notch = window as? StudioSimulator, notch.selectsInsteadOfActing(self) { return true }
        return super.accessibilityPerformDecrement()
    }

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect)
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        if (cell?.isKind(of: CustomSliderCell.self)) == false {
            let cell: CustomSliderCell = CustomSliderCell()
            self.cell = cell
        }
    }

    convenience init(knob: NSImage) {
        self.init()
        cell = CustomSliderCell(knob: knob)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    func knobImage() -> NSImage {
        (cell as? CustomSliderCell)?.knobImage ?? NSImage()
    }

    func setKnobImage(image: NSImage) {
        (cell as? CustomSliderCell)?.knobImage = image
    }
}
