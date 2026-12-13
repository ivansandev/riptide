import XCTest
@testable import SharkKit

/// Vectors captured from a real R1 over the 2.4G receiver.
final class ProtocolTests: XCTestCase {
    func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }

    let dpiReport = "04 38 01 00 00 3f 00 00 12 17 1c 20 25 2f 00 00 00 00 00 00 00 00 00 00 03 ff 00 00 00 ff 00 00 00 ff ff ff 00 00 ff ff ff 00 ff ff 40 00 ff ff ff 02 0e 30 00 00 00 00"
    let powerReport = "05 0f 01 00 03 a8 00 00 ff 01 04 01 af 00 00"
    let buttonReport = "08 3b 01 02 00 00 03 00 00 04 00 00 0d 00 00 3c 00 00 0f 00 00 06 00 00 05 00 00 01 00 00 01 00 00 01 00 00 01 00 00 01 00 00 01 00 00 01 00 00 01 00 00 09 00 00 0a 00 00 00 87"

    func testDPIRoundTripsHardwareCapture() throws {
        let config = try DPIConfig(report: hex(dpiReport))
        XCTAssertEqual(config.stages, [800, 1000, 1200, 1400, 1600, 2000])
        XCTAssertEqual(config.activeStage, 2)
        XCTAssertFalse(config.angleSnap)
        XCTAssertFalse(config.rippleControl)
        XCTAssertEqual(try config.encode(), hex(dpiReport))
        XCTAssertEqual(config, .factory)
    }

    func testDPIHighRangesMatchReferenceVector() throws {
        // Reference packet published by an independent R1 driver.
        let config = DPIConfig(stages: [2600, 3800, 4700, 4900, 6200, 18000], activeStage: 3)
        let expected = "04 38 01 00 00 3f 20 20 3d 59 6e 73 91 d3 00 00 00 00 00 00 00 00 00 00 04 ff 00 00 00 ff 00 00 00 ff ff ff 00 00 ff ff ff 00 ff ff 40 00 ff ff ff 02 10 93 00 00 00 00"
        XCTAssertEqual(try config.encode(), hex(expected))
        XCTAssertEqual(try DPIConfig(report: hex(expected)).stages, config.stages)
    }

    func testDPICodecCoversEveryValue() {
        XCTAssertEqual(DPICodec.encode(100), .init(code: 0x02, high: false, flag: false))
        XCTAssertEqual(DPICodec.encode(10000), .init(code: 0xEB, high: false, flag: false))
        XCTAssertEqual(DPICodec.encode(10100), .init(code: 0x76, high: false, flag: true))
        XCTAssertEqual(DPICodec.encode(12000), .init(code: 0x8D, high: false, flag: true))
        XCTAssertEqual(DPICodec.encode(12100), .init(code: 0x8E, high: true, flag: false))
        XCTAssertEqual(DPICodec.encode(18000), .init(code: 0xD3, high: true, flag: false))
        XCTAssertNil(DPICodec.encode(18100))
        XCTAssertNil(DPICodec.encode(10050))
        var dpi = DPICodec.minimum
        while dpi <= DPICodec.maximum {
            XCTAssertEqual(DPICodec.encode(dpi).flatMap(DPICodec.decode), dpi)
            XCTAssertEqual(DPICodec.snap(dpi + 7), dpi)
            dpi += DPICodec.step(at: dpi)
        }
    }

    func testFewerStagesClearMaskBits() throws {
        let report = try DPIConfig(stages: [400, 1600], activeStage: 1).encode()
        XCTAssertEqual(report[5], 0b11)
        XCTAssertEqual(report[24], 2)
        XCTAssertEqual(try DPIConfig(report: report).stages, [400, 1600])
    }

    func testPollingRate() throws {
        XCTAssertEqual(PollingRate.hz1000.encode(), hex("06 09 01 01 fe 00 00 00 00"))
        XCTAssertEqual(try PollingRate(report: hex("06 09 01 04 fb 00 00 00 00")), .hz250)
        XCTAssertThrowsError(try PollingRate(report: hex("06 09 01 04 00 00 00 00 00")))
    }

    func testPowerRoundTripsHardwareCapture() throws {
        let config = try PowerConfig(report: hex(powerReport))
        XCTAssertEqual(config.sleepMinutes, 0.5)
        XCTAssertEqual(config.deepSleepMinutes, 10)
        XCTAssertEqual(config.keyResponseMs, 8)
        XCTAssertEqual(try config.encode(), hex(powerReport))

        var long = config
        long.sleepMinutes = 30; long.deepSleepMinutes = 60; long.keyResponseMs = 50
        let report = try long.encode()
        XCTAssertEqual(Array(report[4...5]), [0x33, 0xC8])
        XCTAssertEqual(try PowerConfig(report: report), long)
    }

    func testButtonsRoundTripHardwareCapture() throws {
        var map = try ButtonMap(report: hex(buttonReport))
        XCTAssertEqual(map, .factory)
        XCTAssertEqual(map[.dpi], .dpiCycle)
        XCTAssertEqual(map[.back], .back)
        XCTAssertEqual(try map.encode(), hex(buttonReport))

        map[.back] = .key(.control, usage: 0x52)
        let report = try map.encode()
        XCTAssertEqual(Array(report[24...26]), [0x11, 0x01, 0x52])
        XCTAssertEqual(try ButtonMap(report: report)[.back].name, "Mission Control")
        XCTAssertEqual(Array(report[15...17]), [0x3C, 0, 0], "mode-switch slot must be preserved")
    }

    func testButtonMapRefusesToDropLeftClick() {
        var map = ButtonMap.factory
        map[.left] = .disabled
        XCTAssertThrowsError(try map.encode())
        map[.forward] = .leftClick
        XCTAssertNoThrow(try map.encode())
    }

    func testActionsRoundTripThroughBytes() {
        let actions: [ButtonAction] = [.disabled, .leftClick, .doubleClick, .scrollDown, .dpiUp, .media(.playPause),
                                       .key([.command, .shift], usage: 0x1D), .modeKey, .raw(0x3B, 0, 0), .raw(0x10, 0, 3)]
        for action in actions { XCTAssertEqual(ButtonAction(bytes: action.bytes), action) }
    }

    func testStatusEvents() {
        XCTAssertEqual(DeviceEvent(report: hex("03 10 40 01 09")), .battery(percent: 90, awake: true))
        XCTAssertEqual(DeviceEvent(report: hex("03 10 40 00 02")), .battery(percent: 20, awake: false))
        XCTAssertEqual(DeviceEvent(report: hex("03 10 10 03 00")), .dpiStage(2))
        XCTAssertEqual(DeviceEvent(report: hex("03 10 50 00 04")), .ack(report: 0x04, accepted: true))
        XCTAssertEqual(DeviceEvent(report: hex("03 10 50 01 04")), .ack(report: 0x04, accepted: false))
        XCTAssertNil(DeviceEvent(report: hex("01 00 00")))
    }

    func testChecksumsAreVerified() {
        var bad = hex(dpiReport); bad[51] ^= 0xFF
        XCTAssertThrowsError(try DPIConfig(report: bad)) { XCTAssertEqual($0 as? ReportError, .badChecksum(.dpi)) }
    }

    func testBootloaderAndResetReportsAreBlocked() {
        XCTAssertTrue(HIDTransport.forbidden.contains(0x10))
        XCTAssertTrue(HIDTransport.forbidden.contains(0x0C))
    }

    func testBatteryFilterIgnoresFlickerButFollowsRealChange() {
        var filter = BatteryFilter()
        XCTAssertEqual(filter.add(90), 90)
        for sample in [80, 90, 80, 90, 90, 80, 90, 80, 80, 90] { XCTAssertEqual(filter.add(sample), 90) }
        var last = 0
        for _ in 0..<15 { last = filter.add(80) }
        XCTAssertEqual(last, 80)
        filter.reset()
        XCTAssertEqual(filter.add(40), 40)
    }

    /// Slot 4 ships as the Connection Mode key and must survive every write untouched.
    func testConnectionModeSlotIsPreserved() throws {
        var map = ButtonMap.factory
        map[.back] = .forward
        let report = try map.encode()
        XCTAssertEqual(Array(report[15...17]), [0x3C, 0, 0], "slot 4 lives at bytes 15-17")
        XCTAssertEqual(ButtonAction(bytes: [0x3C, 0, 0]), .modeKey)
        XCTAssertFalse(PhysicalButton.allCases.contains { $0.slot == 4 }, "not offered for reassignment")
    }
}
