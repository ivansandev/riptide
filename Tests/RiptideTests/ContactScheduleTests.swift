import XCTest
@testable import Riptide

final class ContactScheduleTests: XCTestCase {
    func testBacksOffToOnceAMinute() {
        var schedule = ContactSchedule()
        var now = Date(timeIntervalSince1970: 0)
        var gaps: [TimeInterval] = []
        var last = now
        for _ in 0..<600 { // ten minutes of two-second heartbeats
            if schedule.isDue(now) {
                gaps.append(now.timeIntervalSince(last))
                last = now
                schedule.attempted(now)
            }
            now += 2
        }
        XCTAssertEqual(Array(gaps.dropFirst().prefix(5)), [2, 6, 16, 30, 60], "spacing grows (rounded up to the 2 s heartbeat)")
        XCTAssertLessThanOrEqual(gaps.count, 25, "a sleeping mouse is asked about two dozen times in ten minutes, not 300")
    }

    func testSignOfLifeResets() {
        var schedule = ContactSchedule()
        let now = Date()
        for _ in 0..<6 { schedule.attempted(now) }
        XCTAssertFalse(schedule.isDue(now + 30))
        schedule.reset()
        XCTAssertTrue(schedule.isDue(now))
        XCTAssertEqual(schedule.failures, 0)
    }
}
