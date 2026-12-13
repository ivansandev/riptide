import SharkKit
import XCTest
@testable import Riptide

final class GestureTests: XCTestCase {
    private func recognize(_ moves: [(Double, Double)], threshold: Double = 50) -> (fired: [GestureDirection], click: Bool) {
        var recognizer = GestureRecognizer(threshold: threshold)
        recognizer.begin()
        let fired = moves.compactMap { recognizer.move(dx: $0.0, dy: $0.1) }
        return (fired, recognizer.end())
    }

    func testEachDirectionIsRecognized() {
        // Screen coordinates: negative y is up.
        XCTAssertEqual(recognize([(0, -30), (2, -30)]).fired, [.up])
        XCTAssertEqual(recognize([(0, 30), (-2, 30)]).fired, [.down])
        XCTAssertEqual(recognize([(-30, 4), (-30, 0)]).fired, [.left])
        XCTAssertEqual(recognize([(30, -4), (30, 0)]).fired, [.right])
    }

    func testDominantAxisWinsOnDiagonals() {
        XCTAssertEqual(recognize([(45, -28)]).fired, [.right])
        XCTAssertEqual(recognize([(-22, 48)]).fired, [.down])
    }

    func testSmallJitterIsAClick() {
        let result = recognize([(3, -2), (-4, 5), (6, 1)])
        XCTAssertEqual(result.fired, [])
        XCTAssertTrue(result.click)
    }

    func testOneFastFlingIsOneSwipe() {
        let result = recognize(Array(repeating: (-20, 0), count: 20))
        XCTAssertEqual(result.fired, [.left], "a single fling must not repeat the action")
        XCTAssertFalse(result.click, "a hold that fired is not also a click")
    }

    /// Feeds timed moves: (seconds, dx, dy).
    private func recognizeTimed(_ moves: [(Double, Double, Double)], repeats: Bool = true) -> [GestureDirection] {
        var recognizer = GestureRecognizer(threshold: 50, repeats: repeats)
        recognizer.begin()
        return moves.compactMap { recognizer.move(dx: $0.1, dy: $0.2, at: $0.0) }
    }

    func testTwoSwipesInOneHold() {
        let fired = recognizeTimed([(0.00, 30, 0), (0.02, 30, 0),   // first swipe right
                                    (0.40, 30, 0), (0.42, 30, 0)])  // second swipe right
        XCTAssertEqual(fired, [.right, .right])
    }

    func testDifferentDirectionsInOneHold() {
        XCTAssertEqual(recognizeTimed([(0.0, 60, 0), (0.5, 0, -60)]), [.right, .up])
    }

    func testMovementDuringCooldownIsDiscarded() {
        // Keeps moving right through the cooldown: only movement after it counts.
        let fired = recognizeTimed([(0.00, 60, 0), (0.05, 60, 0), (0.10, 60, 0), (0.30, 30, 0)])
        XCTAssertEqual(fired, [.right], "30 px after the cooldown is below the 50 px threshold")
    }

    func testDriftingBackDoesNotUndoTheSwipe() {
        XCTAssertEqual(recognizeTimed([(0.0, 60, 0), (0.5, -70, 0)]), [.right],
                       "returning the hand to centre needs twice the distance")
        XCTAssertEqual(recognizeTimed([(0.0, 60, 0), (0.5, -110, 0)]), [.right, .left],
                       "a deliberate swipe back still works")
    }

    func testRepeatCanBeTurnedOff() {
        XCTAssertEqual(recognizeTimed([(0.0, 60, 0), (0.5, 60, 0)], repeats: false), [.right])
    }

    func testThresholdIsHonoured() {
        XCTAssertEqual(recognize([(0, -45)], threshold: 50).fired, [])
        XCTAssertEqual(recognize([(0, -45)], threshold: 40).fired, [.up])
    }

    func testMovementWithoutAPressIsIgnored() {
        var recognizer = GestureRecognizer()
        XCTAssertNil(recognizer.move(dx: 500, dy: 0))
        XCTAssertFalse(recognizer.end())
    }

    func testCancelledHoldIsNotAClick() {
        var recognizer = GestureRecognizer()
        recognizer.begin()
        recognizer.cancel()
        XCTAssertFalse(recognizer.end())
    }

    func testSettingsRoundTripAndTolerateMissingKeys() throws {
        var settings = GestureSettings()
        settings.enabled = true
        settings.trigger = .forward
        settings[.up] = .media(.playPause)
        settings[.left] = .shortcut(modifiers: KeyModifiers.command.rawValue, usage: 0x2F)
        settings.click = .none
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(GestureSettings.self, from: data), settings)

        let partial = try JSONDecoder().decode(GestureSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        XCTAssertTrue(partial.enabled)
        XCTAssertEqual(partial.up, .missionControl)
        XCTAssertEqual(partial.click, .click)
    }

    func testDefaultsMatchTheTrackpadLayout() {
        let settings = GestureSettings()
        XCTAssertFalse(settings.enabled, "needs Accessibility, so it starts off")
        XCTAssertEqual(settings.trigger.buttonNumber, 3, "the back button is CoreGraphics button 3")
        XCTAssertEqual(settings.trigger.requiredAction, .back)
        XCTAssertEqual([settings.up, settings.down, settings.left, settings.right],
                       [.missionControl, .appExpose, .previousSpace, .nextSpace])
        XCTAssertTrue(settings.hasDefaultActions)
    }

    func testActionNames() {
        XCTAssertEqual(GestureAction(Shortcut.navigation[0]).name, "Navigate Back (⌘[)")
        XCTAssertEqual(GestureAction.shortcut(modifiers: KeyModifiers([.command, .option]).rawValue, usage: 0x04).name, "⌥⌘A")
        XCTAssertTrue(GestureAction.shortcut(modifiers: 0, usage: 0x04).showsHUD)
        XCTAssertFalse(GestureAction.missionControl.showsHUD)
    }

    func testEveryShortcutKeyHasAKeyCode() {
        for action in GestureAction.navigation + GestureAction.editing {
            guard case .shortcut(_, let usage) = action else { return XCTFail("\(action)") }
            XCTAssertNotNil(KeyUsage.keyCode(forUsage: usage), action.name)
        }
        XCTAssertEqual(KeyUsage.keyCode(forUsage: 0x50), 123, "left arrow")
        XCTAssertEqual(KeyUsage.keyCode(forUsage: 0x4F), 124, "right arrow")
    }
}
