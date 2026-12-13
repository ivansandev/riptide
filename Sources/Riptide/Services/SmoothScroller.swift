import AppKit
import CoreGraphics

/// Turns the stepped output of a wheel mouse into fluid, pixel-precise
/// scrolling. Events from trackpads and Magic Mice pass through untouched.
final class SmoothScroller: @unchecked Sendable {
    struct Settings: Codable, Equatable {
        var enabled = false
        /// Flip wheel direction without touching the trackpad's "natural scrolling".
        var reverse = false
        /// Pixels travelled per wheel notch.
        var distance = 70.0
        /// 0 = snappy, 1 = long glide.
        var smoothness = 0.45
        /// How much faster the page moves when the wheel is spun quickly.
        var acceleration = 0.6
        var shiftScrollsHorizontally = true

        var needsTap: Bool { enabled || reverse }
    }

    private let lock = NSLock()
    private var settings = Settings()
    private lazy var tap = EventTap(name: "riptide.scroll.tap", events: [.scrollWheel]) { [weak self] type, event in
        self?.handle(type: type, event: event) ?? Unmanaged.passUnretained(event)
    }

    private var animator = ScrollAnimator()
    private var flags = CGEventFlags()
    /// Whether a display link is running or has been asked to start. Guarded by `lock`.
    private var animating = false

    // Owned by the animation thread.
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private lazy var linkTarget = DisplayLinkTarget { [weak self] in self?.frame($0) }
    private lazy var animationRunLoop: CFRunLoop = {
        var runLoop: CFRunLoop?
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            runLoop = CFRunLoopGetCurrent()
            // A run loop with no sources exits at once; this port keeps it alive.
            RunLoop.current.add(NSMachPort(), forMode: .common)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "riptide.scroll.animation"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return runLoop!
    }()

    /// Applies new settings, installing or removing the event tap as needed.
    /// Returns false when the tap is wanted but macOS has not granted access.
    @discardableResult
    func apply(_ new: Settings) -> Bool {
        lock.lock(); settings = new; lock.unlock()
        if new.needsTap { return tap.start() }
        tap.stop()
        lock.lock(); animator = ScrollAnimator(); lock.unlock()
        return true
    }

    // MARK: Event tap

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard type == .scrollWheel,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return pass }

        lock.lock(); let s = settings; lock.unlock()
        var lines = CGVector(dx: Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2)),
                             dy: Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1)))
        guard lines.dx != 0 || lines.dy != 0 else { return pass }

        guard s.enabled else {
            guard s.reverse else { return pass }
            for field in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                          .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
                event.setIntegerValueField(field, value: -event.getIntegerValueField(field))
            }
            for field in [CGEventField.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2] {
                event.setDoubleValueField(field, value: -event.getDoubleValueField(field))
            }
            return pass
        }

        var eventFlags = event.flags
        if s.shiftScrollsHorizontally, eventFlags.contains(.maskShift) {
            if lines.dx == 0 { lines = CGVector(dx: lines.dy, dy: 0) }
            eventFlags.remove(.maskShift)
        }
        enqueue(CGVector(dx: ScrollAnimator.pixels(notches: lines.dx, settings: s),
                         dy: ScrollAnimator.pixels(notches: lines.dy, settings: s)),
                flags: eventFlags, at: event.location)
        return nil
    }

    // MARK: Animation

    private func enqueue(_ delta: CGVector, flags newFlags: CGEventFlags, at point: CGPoint) {
        lock.lock()
        animator.push(delta)
        flags = newFlags
        let start = !animating
        animating = true
        lock.unlock()
        guard start else { return }

        let runLoop = animationRunLoop
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            self?.startLink(at: point)
        }
        CFRunLoopWakeUp(runLoop)
    }

    /// Frames are driven by the display the pointer is on, so every scroll step
    /// lands on a refresh. A free-running timer drifts against the display and
    /// delivers two steps to some frames and none to others, which reads as judder.
    private func startLink(at point: CGPoint) {
        link?.invalidate()
        var display = CGDirectDisplayID()
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(point, 1, &display, &count)
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let link = screen.displayLink(target: linkTarget, selector: #selector(DisplayLinkTarget.fire(_:)))
        link.add(to: .current, forMode: .common)
        self.link = link
        lastFrame = 0
    }

    private func frame(_ link: CADisplayLink) {
        // Advance by the time between the frames these pixels will appear in,
        // not by when the callback happened to run.
        let dt = lastFrame == 0 ? link.targetTimestamp - link.timestamp : link.targetTimestamp - lastFrame
        lastFrame = link.targetTimestamp

        lock.lock()
        let (whole, finished) = animator.step(dt: min(max(dt, 0.001), 0.05), smoothness: settings.smoothness)
        let eventFlags = flags
        if finished { animating = false }
        lock.unlock()

        if finished {
            link.invalidate()
            if self.link === link { self.link = nil }
        }
        guard whole.dx != 0 || whole.dy != 0,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(whole.dy), wheel2: Int32(whole.dx), wheel3: 0) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: EventTap.signature)
        event.flags = eventFlags
        event.post(tap: .cgSessionEventTap)
    }
}

/// CADisplayLink needs an Objective-C target; this forwards to a closure.
private final class DisplayLinkTarget: NSObject {
    private let handler: (CADisplayLink) -> Void
    init(_ handler: @escaping (CADisplayLink) -> Void) { self.handler = handler }
    @objc func fire(_ link: CADisplayLink) { handler(link) }
}

/// The motion model behind smooth scrolling, free of any system calls.
///
/// The view is pulled toward where the wheel says it should be by a critically
/// damped spring. Each notch moves the target, and speed changes smoothly
/// rather than jumping, so notches in quick succession blend into one steady
/// glide instead of a pulse per notch.
struct ScrollAnimator {
    /// Distance still to travel toward the target.
    private(set) var remaining = CGVector.zero
    /// Current speed in pixels per second.
    private(set) var velocity = CGVector.zero
    /// Sub-pixel remainder carried between frames so no distance is lost to rounding.
    private var carry = CGVector.zero

    /// Pixels to travel for a wheel event of `notches` lines.
    static func pixels(notches: Double, settings: SmoothScroller.Settings) -> Double {
        guard notches != 0 else { return 0 }
        let boost = 1 + (abs(notches) - 1) * settings.acceleration
        let direction: Double = settings.reverse ? -1 : 1
        return direction * (notches < 0 ? -1 : 1) * settings.distance * boost
    }

    /// Spring stiffness for a smoothness setting. A single notch settles in
    /// roughly 0.15 s when snappy and 0.9 s when gliding.
    static func omega(smoothness: Double) -> Double {
        1.4 / (0.030 + smoothness * 0.150)
    }

    mutating func push(_ delta: CGVector) {
        // Reversing direction mid-glide stops the old motion at once.
        if delta.dy * remaining.dy < 0 || delta.dy * velocity.dy < 0 { remaining.dy = 0; velocity.dy = 0; carry.dy = 0 }
        if delta.dx * remaining.dx < 0 || delta.dx * velocity.dx < 0 { remaining.dx = 0; velocity.dx = 0; carry.dx = 0 }
        remaining.dx += delta.dx; remaining.dy += delta.dy
    }

    /// Advances one frame and returns the whole pixels to emit.
    mutating func step(dt: Double, smoothness: Double) -> (pixels: CGVector, finished: Bool) {
        let omega = Self.omega(smoothness: smoothness)
        let (mx, vx) = Self.spring(remaining.dx, velocity.dx, omega, dt)
        let (my, vy) = Self.spring(remaining.dy, velocity.dy, omega, dt)
        var step = CGVector(dx: mx, dy: my)
        remaining.dx -= mx; remaining.dy -= my
        velocity = CGVector(dx: vx, dy: vy)

        let finished = abs(remaining.dx) < 0.5 && abs(remaining.dy) < 0.5
            && abs(velocity.dx) < 30 && abs(velocity.dy) < 30
        if finished {
            step.dx += remaining.dx; step.dy += remaining.dy
            remaining = .zero; velocity = .zero
        }
        carry.dx += step.dx; carry.dy += step.dy
        // On the last frame round to nearest so the total lands exactly on target.
        let rule: FloatingPointRoundingRule = finished ? .toNearestOrAwayFromZero : .towardZero
        let whole = CGVector(dx: carry.dx.rounded(rule), dy: carry.dy.rounded(rule))
        carry = finished ? .zero : CGVector(dx: carry.dx - whole.dx, dy: carry.dy - whole.dy)
        return (whole, finished)
    }

    /// Exact solution of a critically damped spring over `dt`, so the motion is
    /// the same at 60 Hz, 120 Hz or after a dropped frame. Returns the distance
    /// moved and the new speed.
    private static func spring(_ remaining: Double, _ velocity: Double, _ omega: Double, _ dt: Double) -> (Double, Double) {
        guard remaining != 0 || velocity != 0 else { return (0, 0) }
        let offset = -remaining // position relative to the target
        let c = velocity + omega * offset
        let decay = exp(-omega * dt)
        let newOffset = (offset + c * dt) * decay
        let newVelocity = (velocity - omega * c * dt) * decay
        return (newOffset - offset, newVelocity)
    }
}
