import Foundation
import XCTest
@testable import Riptide

final class BluetoothTests: XCTestCase {
    func testRecognisesTheR1ByName() {
        XCTAssertTrue(BluetoothR1.isR1(name: "R1mouse1"))
        XCTAssertTrue(BluetoothR1.isR1(name: "R1MOUSE2"))
        XCTAssertTrue(BluetoothR1.isR1(name: "Attack Shark R1"))
    }

    func testIgnoresOtherMiceSharingTheVendorID() {
        // The R1 borrows Microsoft's vendor and product ID, so the name must decide.
        XCTAssertFalse(BluetoothR1.isR1(name: "Microsoft Bluetooth Mouse"))
        XCTAssertFalse(BluetoothR1.isR1(name: "MX Master 4"))
        XCTAssertFalse(BluetoothR1.isR1(name: nil))
        XCTAssertFalse(BluetoothR1.isR1(name: ""))
    }

    func testBatteryLevelIsOneByteOutOfAHundred() {
        XCTAssertEqual(BluetoothR1.batteryLevel(Data([50])), 50)
        XCTAssertEqual(BluetoothR1.batteryLevel(Data([0])), 0)
        XCTAssertEqual(BluetoothR1.batteryLevel(Data([100])), 100)
        XCTAssertNil(BluetoothR1.batteryLevel(Data([101])))
        XCTAssertNil(BluetoothR1.batteryLevel(Data()))
        XCTAssertNil(BluetoothR1.batteryLevel(nil))
    }
}
