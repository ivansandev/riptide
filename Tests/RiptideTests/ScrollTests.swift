import XCTest
@testable import Riptide

final class ScrollTests: XCTestCase {
    private func run(_ animator: inout ScrollAnimator, smoothness: Double = 0.45, fps: Double = 120) -> (total: CGVector, frames: Int, steps: [CGFloat]) {
        var total = CGVector.zero, frames = 0, steps: [CGFloat] = []
        while frames < 2000 {
            let (pixels, finished) = animator.step(dt: 1 / fps, smoothness: smoothness)
            total.dx += pixels.dx; total.dy += pixels.dy
            steps.append(pixels.dy)
            frames += 1
            if finished { break }
        }
        return (total, frames, steps)
    }

    func testGlideCoversExactlyTheRequestedDistance() {
        for distance in [70.0, -70, 35.5, 413, -1] {
            var animator = ScrollAnimator()
            animator.push(CGVector(dx: 0, dy: distance))
            let result = run(&animator)
            XCTAssertEqual(result.total.dy, distance.rounded(.toNearestOrAwayFromZero), "distance \(distance)")
            XCTAssertEqual(result.total.dx, 0)
            XCTAssertLessThan(result.frames, 200, "a notch should settle well within two seconds")
            XCTAssertTrue(result.steps.allSatisfy { $0 == 0 || ($0 < 0) == (distance < 0) }, "never moves backwards")
        }
    }

    func testMotionEasesInAndOut() {
        var animator = ScrollAnimator()
        animator.push(CGVector(dx: 0, dy: 300))
        let steps = run(&animator).steps
        let peak = steps.max()!
        XCTAssertLessThan(steps[0], peak, "starts gently instead of lurching")
        XCTAssertGreaterThan(peak, steps[steps.count * 3 / 4], "slows down toward the end")
        XCTAssertGreaterThan(steps.count, 20, "spread across many frames rather than jumping")
    }

    /// The stutter fix: a notch arriving mid-glide must not make the speed jump.
    func testNewNotchDoesNotJoltTheSpeed() {
        var animator = ScrollAnimator()
        animator.push(CGVector(dx: 0, dy: 70))
        for _ in 0..<12 { _ = animator.step(dt: 1 / 120, smoothness: 0.45) }
        let before = animator.velocity.dy
        animator.push(CGVector(dx: 0, dy: 70))
        XCTAssertEqual(animator.velocity.dy, before, "speed carries over unchanged at the moment of the notch")
        let next = animator.step(dt: 1 / 120, smoothness: 0.45)
        XCTAssertLessThan(abs(next.pixels.dy - before / 120), 3, "and changes only gradually on the next frame")
    }

    /// Spinning the wheel steadily should feel like one even glide, not a pulse per notch.
    func testSteadyScrollingIsEven() {
        var animator = ScrollAnimator()
        var speeds: [Double] = []
        let fps = 120.0
        for frame in 0..<Int(fps) {
            if frame % 12 == 0 { animator.push(CGVector(dx: 0, dy: 70)) } // 10 notches a second
            let (pixels, _) = animator.step(dt: 1 / fps, smoothness: 0.45)
            if frame >= 36 { speeds.append(Double(pixels.dy) * fps) }
        }
        let slowest = speeds.min()!, fastest = speeds.max()!
        XCTAssertGreaterThan(slowest, 0, "never stalls between notches")
        XCTAssertLessThan(fastest / slowest, 1.6, "speed swing stays small (was about 2.8x)")
    }

    func testSameMotionAtAnyRefreshRate() {
        var at60 = ScrollAnimator(), at120 = ScrollAnimator()
        at60.push(CGVector(dx: 0, dy: 210)); at120.push(CGVector(dx: 0, dy: 210))
        let slow = run(&at60, fps: 60), fast = run(&at120, fps: 120)
        XCTAssertEqual(slow.total.dy, 210); XCTAssertEqual(fast.total.dy, 210)
        XCTAssertEqual(Double(slow.frames) / 60, Double(fast.frames) / 120, accuracy: 0.03, "same duration")
    }

    func testSmootherSettingTakesLonger() {
        var snappy = ScrollAnimator(), gliding = ScrollAnimator()
        snappy.push(CGVector(dx: 0, dy: 200)); gliding.push(CGVector(dx: 0, dy: 200))
        XCTAssertLessThan(run(&snappy, smoothness: 0).frames, run(&gliding, smoothness: 1).frames)
    }

    func testReversingDirectionCancelsTheGlide() {
        var animator = ScrollAnimator()
        animator.push(CGVector(dx: 0, dy: 500))
        _ = animator.step(dt: 1 / 120, smoothness: 0.45)
        animator.push(CGVector(dx: 0, dy: -70))
        XCTAssertEqual(animator.remaining.dy, -70)
    }

    func testNotchDistanceAndAcceleration() {
        var settings = SmoothScroller.Settings()
        settings.distance = 60; settings.acceleration = 0
        XCTAssertEqual(ScrollAnimator.pixels(notches: 1, settings: settings), 60)
        XCTAssertEqual(ScrollAnimator.pixels(notches: -4, settings: settings), -60)
        settings.acceleration = 1
        XCTAssertEqual(ScrollAnimator.pixels(notches: 4, settings: settings), 240)
        settings.reverse = true
        XCTAssertEqual(ScrollAnimator.pixels(notches: 1, settings: settings), -60)
        XCTAssertEqual(ScrollAnimator.pixels(notches: 0, settings: settings), 0)
    }

    func testBatteryAlertsOncePerStepAndRearmsAfterCharging() {
        var last: Int?
        XCTAssertFalse(BatteryNotifier.shouldAlert(percent: 50, threshold: 20, lastAlert: &last))
        XCTAssertTrue(BatteryNotifier.shouldAlert(percent: 20, threshold: 20, lastAlert: &last))
        XCTAssertFalse(BatteryNotifier.shouldAlert(percent: 20, threshold: 20, lastAlert: &last))
        XCTAssertTrue(BatteryNotifier.shouldAlert(percent: 10, threshold: 20, lastAlert: &last))
        XCTAssertFalse(BatteryNotifier.shouldAlert(percent: 90, threshold: 20, lastAlert: &last))
        XCTAssertTrue(BatteryNotifier.shouldAlert(percent: 20, threshold: 20, lastAlert: &last))
    }
}
