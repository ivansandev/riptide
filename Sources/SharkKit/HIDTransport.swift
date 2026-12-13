import Foundation
import IOKit.hid

public enum TransportError: Error, Equatable, LocalizedError {
    case notConnected
    case io(IOReturn)
    /// The mouse answered and refused the report (bad checksum or value).
    case rejected(UInt8)
    /// Nothing came back: the mouse is off, out of range or in deep sleep.
    case noResponse
    case forbiddenReport(UInt8)

    public var errorDescription: String? {
        switch self {
        case .notConnected: "The receiver is not connected."
        case .io(let code): String(format: "USB error 0x%08X.", UInt32(bitPattern: code))
        case .rejected(let id): String(format: "The mouse rejected report 0x%02X.", id)
        case .noResponse: "The mouse did not respond. Wake it with a click and try again."
        case .forbiddenReport(let id): String(format: "Report 0x%02X is never sent.", id)
        }
    }
}

public enum Connection: Equatable, Sendable {
    case wireless   // 2.4G receiver, 1d57:fa60
    case wired      // USB cable, 1d57:fa61

    init?(productID: Int) {
        switch productID {
        case 0xFA60: self = .wireless
        case 0xFA61: self = .wired
        default: return nil
        }
    }
}

/// Talks to the R1's vendor HID collection: feature reports for configuration,
/// input report 0x03 for status. Blocking calls; use from a background queue.
public final class HIDTransport: @unchecked Sendable {
    public static let vendorID = 0x1D57

    /// Report ids that must never be touched. 0x10 reboots the mouse into its
    /// USB bootloader and 0x0C is the factory-reset / profile command.
    static let forbidden: Set<UInt8> = [0x10, 0x0C]

    /// Called on an internal queue.
    public var onConnectionChange: ((Connection?) -> Void)?
    public var onEvent: ((DeviceEvent) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let callbackQueue = DispatchQueue(label: "sharkkit.hid.callbacks")
    private let lock = NSCondition()
    private var device: IOHIDDevice?
    private var connectionKind: Connection?
    private var pendingAck: (report: UInt8, accepted: Bool?)?
    private var started = false

    public init() {}

    deinit {
        // An activated IOHIDManager must be cancelled, and the cancellation
        // must have finished, before its last reference goes away.
        guard started else { return }
        let done = DispatchSemaphore(value: 0)
        IOHIDManagerSetCancelHandler(manager) { done.signal() }
        IOHIDManagerCancel(manager)
        _ = done.wait(timeout: .now() + 2)
    }

    public var connection: Connection? {
        lock.lock(); defer { lock.unlock() }
        return connectionKind
    }

    public func start() {
        guard !started else { return }
        started = true
        // Match only the vendor collection (usage page 0x0B). The receiver's
        // keyboard and pointer interfaces are left alone, so no Input
        // Monitoring permission is needed.
        let matches = [0xFA60, 0xFA61].map {
            [kIOHIDVendorIDKey: Self.vendorID, kIOHIDProductIDKey: $0, kIOHIDDeviceUsagePageKey: 0x0B] as [String: Any]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<HIDTransport>.fromOpaque(context!).takeUnretainedValue().attached(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<HIDTransport>.fromOpaque(context!).takeUnretainedValue().detached(device)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, _, _, _, report, length in
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            Unmanaged<HIDTransport>.fromOpaque(context!).takeUnretainedValue().received(bytes)
        }, context)
        IOHIDManagerSetDispatchQueue(manager, callbackQueue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(manager)
    }

    // MARK: Callbacks

    private func attached(_ dev: IOHIDDevice) {
        let pid = IOHIDDeviceGetProperty(dev, kIOHIDProductIDKey as CFString) as? Int ?? 0
        guard let kind = Connection(productID: pid) else { return }
        lock.lock()
        // Prefer the cable when both the receiver and the cable are plugged in:
        // the receiver goes quiet while the mouse is wired.
        let replace = device == nil || kind == .wired
        if replace { device = dev; connectionKind = kind }
        lock.unlock()
        if replace { onConnectionChange?(kind) }
    }

    private func detached(_ dev: IOHIDDevice) {
        lock.lock()
        let wasCurrent = device === dev
        if wasCurrent { device = nil; connectionKind = nil }
        lock.unlock()
        guard wasCurrent else { return }
        // Fall back to another matching device if one is still present.
        if let others = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
           let other = others.first(where: { $0 !== dev }) {
            attached(other)
        } else {
            onConnectionChange?(nil)
        }
    }

    private func received(_ bytes: [UInt8]) {
        guard let event = DeviceEvent(report: bytes) else { return }
        if case .ack(let report, let accepted) = event {
            lock.lock()
            if pendingAck?.report == report {
                pendingAck?.accepted = accepted
                lock.broadcast()
            }
            lock.unlock()
            return
        }
        onEvent?(event)
    }

    // MARK: Raw reports

    private func currentDevice() throws -> IOHIDDevice {
        lock.lock(); defer { lock.unlock() }
        guard let device else { throw TransportError.notConnected }
        return device
    }

    private func setFeature(_ bytes: [UInt8]) throws {
        guard !Self.forbidden.contains(bytes[0]) else { throw TransportError.forbiddenReport(bytes[0]) }
        let result = IOHIDDeviceSetReport(try currentDevice(), kIOHIDReportTypeFeature, CFIndex(bytes[0]), bytes, bytes.count)
        guard result == kIOReturnSuccess else { throw TransportError.io(result) }
    }

    private func getFeature(_ id: UInt8, length: Int) throws -> [UInt8] {
        guard !Self.forbidden.contains(id) else { throw TransportError.forbiddenReport(id) }
        var buffer = [UInt8](repeating: 0, count: length)
        buffer[0] = id
        var size = length
        let result = IOHIDDeviceGetReport(try currentDevice(), kIOHIDReportTypeFeature, CFIndex(id), &buffer, &size)
        guard result == kIOReturnSuccess else { throw TransportError.io(result) }
        return Array(buffer.prefix(size))
    }

    // MARK: Commands

    /// Reads a report back. Each read needs a one-shot grant: write
    /// `A0 <id> <len> 00 01 00 00 00`, then ask 0xA0 once whether byte 1 is 1.
    ///
    /// The receiver has to fetch the data from the mouse over the air. A mouse
    /// in motion answers within ~60 ms; an idle one duty-cycles its radio and
    /// needs ~250 ms. Asking before the answer has arrived cancels the request,
    /// so each attempt waits longer than the last instead of polling.
    public func read(_ id: ReportID) throws -> [UInt8] {
        let request: [UInt8] = [ReportID.readAccess.rawValue, id.rawValue, UInt8(id.length), 0, 1, 0, 0, 0]
        for wait in [0.06, 0.25, 0.4, 0.6, 0.8, 1.0] {
            try setFeature(request)
            // A little jitter keeps two programs talking to the same receiver
            // from cancelling each other's requests in lockstep.
            Thread.sleep(forTimeInterval: wait + Double.random(in: 0...0.04))
            let grant = try getFeature(ReportID.readAccess.rawValue, length: ReportID.readAccess.length)
            if grant.count > 1, grant[1] == 0x01 {
                return try getFeature(id.rawValue, length: id.length)
            }
        }
        throw TransportError.noResponse
    }

    /// Writes a report and waits for the mouse to acknowledge it. Over 2.4G
    /// the receiver relays an ack event; when none arrives the write is
    /// confirmed by reading the report back.
    public func write(_ bytes: [UInt8], as id: ReportID) throws {
        var lastError: Error = TransportError.noResponse
        for _ in 0..<3 {
            lock.lock(); pendingAck = (id.rawValue, nil); lock.unlock()
            defer { lock.lock(); pendingAck = nil; lock.unlock() }
            try setFeature(bytes)

            let deadline = Date().addingTimeInterval(0.8)
            lock.lock()
            while pendingAck?.accepted == nil, lock.wait(until: deadline) {}
            let accepted = pendingAck?.accepted
            lock.unlock()

            switch accepted {
            case true?: return
            case false?: throw TransportError.rejected(id.rawValue)
            case nil:
                // No ack (normal on the cable). Trust the device's own copy.
                do {
                    let stored = try read(id)
                    if stored.prefix(bytes.count).elementsEqual(bytes) { return }
                } catch { lastError = error }
            }
        }
        throw lastError
    }
}
