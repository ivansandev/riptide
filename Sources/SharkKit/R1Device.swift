import Foundation

/// Everything the mouse stores, as read back from the device.
public struct DeviceState: Equatable, Sendable {
    public var info: DeviceInfo
    public var dpi: DPIConfig
    public var pollingRate: PollingRate
    public var power: PowerConfig
    public var buttons: ButtonMap
}

/// Typed access to an R1. All calls block; run them off the main thread.
public final class R1Device: @unchecked Sendable {
    public let transport: HIDTransport
    /// Reports share one request/response channel, so they are strictly serialized.
    private let serial = NSLock()

    public init(transport: HIDTransport = HIDTransport()) {
        self.transport = transport
    }

    public func readState() throws -> DeviceState {
        serial.lock(); defer { serial.unlock() }
        return DeviceState(
            info: try DeviceInfo(report: transport.read(.deviceInfo)),
            dpi: try DPIConfig(report: transport.read(.dpi)),
            pollingRate: try PollingRate(report: transport.read(.pollingRate)),
            power: try PowerConfig(report: transport.read(.power)),
            buttons: try ButtonMap(report: transport.read(.buttons))
        )
    }

    public func apply(_ dpi: DPIConfig) throws {
        serial.lock(); defer { serial.unlock() }
        try transport.write(dpi.encode(), as: .dpi)
    }

    public func apply(_ rate: PollingRate) throws {
        serial.lock(); defer { serial.unlock() }
        try transport.write(rate.encode(), as: .pollingRate)
    }

    public func apply(_ power: PowerConfig) throws {
        serial.lock(); defer { serial.unlock() }
        try transport.write(power.encode(), as: .power)
    }

    public func apply(_ buttons: ButtonMap) throws {
        serial.lock(); defer { serial.unlock() }
        try transport.write(buttons.encode(), as: .buttons)
    }
}
