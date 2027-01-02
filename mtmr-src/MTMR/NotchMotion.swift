import Cocoa
import QuartzCore

/// How everything on the notch moves. Every open, close, hover and click takes its spring from
/// here, so the whole notch feels like one object.
enum NotchMotion {
    /// A spring as Apple describes one: about how long it takes, and how much it settles.
    /// A damping of 1 never overshoots.
    struct Spring {
        let response: Double
        let damping: Double

        /// Where it is after `time`, and how fast it is going, starting from any place and speed.
        /// A movement that is turned round halfway starts from both, so nothing ever jumps.
        func at(_ time: CFTimeInterval, from: CGFloat, to: CGFloat, speed: CGFloat = 0) -> (value: CGFloat, speed: CGFloat) {
            guard time > 0 else { return (from, speed) }
            let pull = 2 * Double.pi / response, start = Double(from - to), push = Double(speed)
            let fall = exp(-damping * pull * time)
            if damping >= 1 {
                let slope = push + pull * start
                return (to + CGFloat(fall * (start + slope * time)), CGFloat(fall * (slope - pull * (start + slope * time))))
            }
            let swing = pull * (1 - damping * damping).squareRoot()
            let side = (push + damping * pull * start) / swing
            let wave = start * cos(swing * time) + side * sin(swing * time)
            let turn = swing * (side * cos(swing * time) - start * sin(swing * time))
            return (to + CGFloat(fall * wave), CGFloat(fall * (turn - damping * pull * wave)))
        }

        /// When nobody could see it move any more.
        var settled: CFTimeInterval { (damping >= 1 ? 1.5 : 1.1 / damping) * response }

        /// The same spring for Core Animation.
        func animation(_ keyPath: String) -> CASpringAnimation {
            let spring = CASpringAnimation(keyPath: keyPath)
            let pull = 2 * Double.pi / response
            spring.mass = 1
            spring.stiffness = pull * pull
            spring.damping = 2 * min(1, damping) * pull
            spring.duration = spring.settlingDuration
            return spring
        }
    }

    /// The widgets grow out of the camera together, and come to rest without a bounce.
    static let open = Spring(response: 0.46, damping: 0.92)
    /// The way back is the same road, quicker, and never goes past the camera.
    static let close = Spring(response: 0.42, damping: 1)
    /// A pop-up grows out of the widget it belongs to, and goes back into it.
    static let popUp = Spring(response: 0.34, damping: 0.82)
    static let popDown = Spring(response: 0.22, damping: 1)
    /// A pop-up that changes its height while it is open.
    static let resize = Spring(response: 0.3, damping: 1)
    /// The light under the pointer.
    static let hover = Spring(response: 0.26, damping: 1)
    /// Down at once under the finger, and up with a small bounce.
    static let press = Spring(response: 0.16, damping: 1)
    static let release = Spring(response: 0.34, damping: 0.62)
    /// A symbol, a number or a state that changes in place.
    static let change = Spring(response: 0.3, damping: 0.86)

    /// Reduce Motion: fade in place of every movement, scale, blur and bounce.
    static var reduces: Bool {
#if STUDIO_SELF_TEST
        if let forcesReduced { return forcesReduced }
#endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    static let fade: CFTimeInterval = 0.15

#if STUDIO_SELF_TEST
    static var forcesReduced: Bool?
    /// Filming runs everything this many times slower, so that no frame is missed. Layers are
    /// slowed by their window's root layer.
    static var slowness: Double = 1
#else
    static let slowness: Double = 1
#endif

    /// Now, as this layer counts time. An animation's `beginTime` starts from here, never from
    /// `CACurrentMediaTime()`, which is wrong in a layer that is slowed down for filming.
    static func now(in layer: CALayer) -> CFTimeInterval { layer.convertTime(CACurrentMediaTime(), from: nil) }
}
