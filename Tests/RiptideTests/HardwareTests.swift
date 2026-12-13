import SharkKit
import XCTest
@testable import Riptide

/// Drives the real app model against a connected R1 and reads each change
/// back from the mouse. Every change is restored, even when a step fails.
/// Runs only with RIPTIDE_HARDWARE=1.
@MainActor
final class HardwareTests: XCTestCase {
    private var model: AppModel!

    private func wait(_ what: String, seconds: Double = 12, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > deadline {
                XCTFail("timed out waiting for \(what): \(model.debugState)")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    func testEditsReachTheMouseAndAreRestored() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RIPTIDE_HARDWARE"] == "1", "needs a connected mouse")
        let defaults = UserDefaults(suiteName: "riptide.tests.\(UUID().uuidString)")!
        let model = AppModel(preferences: Preferences(defaults: defaults))
        self.model = model
        model.start()
        try await wait("mouse to connect") { model.isReady }

        // Verification shares the model's connection: the receiver hands out
        // one read grant at a time, so a second client would collide with it.
        let device = model.device
        func onMouse() async throws -> DeviceState {
            try await Task.detached { try device.readState() }.value
        }
        func saved() async throws {
            try await wait("save to start") { model.sync != .idle }
            try await wait("save to finish") { model.sync == .saved }
            // Let the "Saved" badge clear so the next edit starts from idle.
            try await wait("badge to clear") { model.sync == .idle }
        }

        let original = try await onMouse()
        XCTAssertEqual(model.dpi, original.dpi)
        XCTAssertEqual(model.pollingRate, original.pollingRate)
        XCTAssertEqual(model.buttons, original.buttons)

        // Whatever happens below, put the mouse back, retrying each report.
        var failure: Error?
        do { try await exercise(model, original, onMouse: onMouse, saved: saved) } catch { failure = error }
        try await Task.detached {
            func retry(_ write: () throws -> Void) throws {
                for attempt in 1...4 {
                    do { return try write() } catch { if attempt == 4 { throw error }; Thread.sleep(forTimeInterval: 0.5) }
                }
            }
            try retry { try device.apply(original.pollingRate) }
            try retry { try device.apply(original.dpi) }
            try retry { try device.apply(original.power) }
            try retry { try device.apply(original.buttons) }
        }.value
        let restored = try await onMouse()
        XCTAssertEqual(restored, original, "mouse was not restored to its original settings")
        if let failure { throw failure }
    }

    private func exercise(_ model: AppModel, _ original: DeviceState, onMouse: () async throws -> DeviceState,
                          saved: () async throws -> Void) async throws {
        var state: DeviceState
        // Polling rate
        let otherRate: PollingRate = original.pollingRate == .hz500 ? .hz1000 : .hz500
        model.pollingRate = otherRate
        try await saved()
        state = try await onMouse()
        XCTAssertEqual(state.pollingRate, otherRate)

        // DPI: fewer stages, a 50-step value, a flagged and a high-range value, sensor toggles
        var dpi = original.dpi
        dpi.stages = [450, 1600, 11000, 16000]
        dpi.activeStage = 1
        dpi.angleSnap.toggle()
        dpi.rippleControl.toggle()
        model.dpi = dpi
        try await saved()
        state = try await onMouse()
        XCTAssertEqual(state.dpi, dpi)

        // Power timers
        var power = original.power
        power.sleepMinutes = 2.5; power.deepSleepMinutes = 37; power.keyResponseMs = 12
        model.power = power
        try await saved()
        state = try await onMouse()
        XCTAssertEqual(state.power, power)

        // Buttons: a keyboard shortcut and a media key on the side buttons
        var buttons = original.buttons
        buttons[.back] = Shortcut.system[0].action
        buttons[.forward] = .media(.playPause)
        model.buttons = buttons
        try await saved()
        state = try await onMouse()
        XCTAssertEqual(state.buttons, buttons)

        // The app can undo its own changes too.
        model.pollingRate = original.pollingRate
        model.dpi = original.dpi
        model.power = original.power
        model.buttons = original.buttons
        try await wait("restore to finish", seconds: 20) { model.sync == .saved }
        try await Task.sleep(for: .milliseconds(300))
        state = try await onMouse()
        XCTAssertEqual(state, original)
    }
}
