import Foundation

// Wire format of the R1's configuration feature reports.
//
// Every report starts with [report id, total length, profile = 1]. Reports that
// carry a checksum store the 16-bit big-endian sum of their payload bytes. The
// layouts below were confirmed by reading the reports back from a real R1 over
// the 2.4G receiver (1d57:fa60).

public enum ReportID: UInt8, CaseIterable {
    case dpi = 0x04
    case power = 0x05
    case pollingRate = 0x06
    case buttons = 0x08
    case deviceInfo = 0x0B
    case readAccess = 0xA0

    /// Total length in bytes, including the report id.
    public var length: Int {
        switch self {
        case .dpi: 56
        case .power: 15
        case .pollingRate: 9
        case .buttons: 59
        case .deviceInfo: 8
        case .readAccess: 8
        }
    }
}

public enum ReportError: Error, Equatable {
    case malformed(ReportID)
    case badChecksum(ReportID)
    case unsupportedValue(String)
}

func checksum(_ bytes: [UInt8], _ range: ClosedRange<Int>) -> UInt16 {
    bytes[range].reduce(UInt16(0)) { $0 &+ UInt16($1) }
}

func verify(_ bytes: [UInt8], id: ReportID, sum range: ClosedRange<Int>?) throws {
    guard bytes.count >= id.length, bytes[0] == id.rawValue, Int(bytes[1]) == id.length else {
        throw ReportError.malformed(id)
    }
    if let range {
        let stored = UInt16(bytes[range.upperBound + 1]) << 8 | UInt16(bytes[range.upperBound + 2])
        guard stored == checksum(bytes, range) else { throw ReportError.badChecksum(id) }
    }
}

public struct RGB: Hashable, Codable, Sendable {
    public var r, g, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
}

// MARK: - DPI (report 0x04)

public struct DPIConfig: Equatable, Sendable {
    public static let maxStages = 6

    /// Enabled stages in order, 1…6 entries.
    public var stages: [Int]
    /// Index into `stages`.
    public var activeStage: Int
    public var angleSnap: Bool
    public var rippleControl: Bool
    /// Indicator colour for each of the firmware's eight stage slots.
    public var colors: [RGB]
    /// Bits the app does not interpret; written back exactly as read.
    var reserved3High: UInt8 = 0
    var reserved4High: UInt8 = 0
    var indicatorMode: UInt8 = 0x02

    public static let defaultColors: [RGB] = [
        RGB(0xFF, 0, 0), RGB(0, 0xFF, 0), RGB(0, 0, 0xFF), RGB(0xFF, 0xFF, 0),
        RGB(0, 0xFF, 0xFF), RGB(0xFF, 0, 0xFF), RGB(0xFF, 0x40, 0), RGB(0xFF, 0xFF, 0xFF),
    ]

    public static let factory = DPIConfig(stages: [800, 1000, 1200, 1400, 1600, 2000], activeStage: 2)

    public init(stages: [Int], activeStage: Int, angleSnap: Bool = false, rippleControl: Bool = false,
                colors: [RGB] = DPIConfig.defaultColors) {
        self.stages = stages
        self.activeStage = activeStage
        self.angleSnap = angleSnap
        self.rippleControl = rippleControl
        self.colors = colors
    }

    public var activeDPI: Int? { stages.indices.contains(activeStage) ? stages[activeStage] : nil }

    public func encode() throws -> [UInt8] {
        guard (1...Self.maxStages).contains(stages.count), stages.indices.contains(activeStage), colors.count == 8 else {
            throw ReportError.unsupportedValue("stage count or active stage out of range")
        }
        var b = [UInt8](repeating: 0, count: ReportID.dpi.length)
        b[0] = ReportID.dpi.rawValue
        b[1] = UInt8(ReportID.dpi.length)
        b[2] = 0x01
        b[3] = reserved3High << 4 | (angleSnap ? 1 : 0)
        b[4] = reserved4High << 4 | (rippleControl ? 1 : 0)
        for (i, dpi) in stages.enumerated() {
            guard let e = DPICodec.encode(dpi) else { throw ReportError.unsupportedValue("\(dpi) DPI") }
            b[5] |= 1 << i
            if e.high { b[6] |= 1 << i }
            b[8 + i] = e.code
            b[16 + i] = e.flag ? 1 : 0
        }
        b[7] = b[6]
        b[24] = UInt8(activeStage + 1)
        for (i, c) in colors.enumerated() {
            b[25 + i * 3] = c.r; b[26 + i * 3] = c.g; b[27 + i * 3] = c.b
        }
        b[49] = indicatorMode
        let sum = checksum(b, 3...49)
        b[50] = UInt8(sum >> 8); b[51] = UInt8(sum & 0xFF)
        return b
    }

    public init(report b: [UInt8]) throws {
        try verify(b, id: .dpi, sum: 3...49)
        var stages: [Int] = []
        var active = 0
        for i in 0..<8 where b[5] & (1 << i) != 0 {
            let e = DPICodec.Encoded(code: b[8 + i], high: b[6] & (1 << i) != 0, flag: b[16 + i] != 0)
            guard let dpi = DPICodec.decode(e) else { throw ReportError.malformed(.dpi) }
            if Int(b[24]) == i + 1 { active = stages.count }
            stages.append(dpi)
        }
        guard !stages.isEmpty else { throw ReportError.malformed(.dpi) }
        self.stages = Array(stages.prefix(Self.maxStages))
        self.activeStage = min(active, self.stages.count - 1)
        self.angleSnap = b[3] & 0x0F != 0
        self.rippleControl = b[4] & 0x0F != 0
        self.reserved3High = b[3] >> 4
        self.reserved4High = b[4] >> 4
        self.colors = (0..<8).map { RGB(b[25 + $0 * 3], b[26 + $0 * 3], b[27 + $0 * 3]) }
        self.indicatorMode = b[49]
    }
}

// MARK: - Polling rate (report 0x06)

public enum PollingRate: Int, CaseIterable, Sendable, Identifiable {
    case hz125 = 125, hz250 = 250, hz500 = 500, hz1000 = 1000

    public var id: Int { rawValue }

    var code: UInt8 {
        switch self {
        case .hz125: 0x08
        case .hz250: 0x04
        case .hz500: 0x02
        case .hz1000: 0x01
        }
    }

    public func encode() -> [UInt8] {
        [ReportID.pollingRate.rawValue, UInt8(ReportID.pollingRate.length), 0x01, code, ~code, 0, 0, 0, 0]
    }

    public init(report b: [UInt8]) throws {
        try verify(b, id: .pollingRate, sum: nil)
        guard b[4] == ~b[3], let rate = Self.allCases.first(where: { $0.code == b[3] }) else {
            throw ReportError.malformed(.pollingRate)
        }
        self = rate
    }
}

// MARK: - Power & switch timing (report 0x05)

public struct PowerConfig: Equatable, Sendable {
    public static let sleepRange = 0.5...30.0          // minutes, 0.5 steps
    public static let deepSleepRange = 1...60          // minutes
    public static let keyResponseRange = 4...50        // milliseconds, even values

    /// Idle time before the mouse naps (wakes instantly on movement).
    public var sleepMinutes: Double
    /// Idle time before the radio powers down (wakes on click).
    public var deepSleepMinutes: Int
    /// Switch debounce time.
    public var keyResponseMs: Int
    /// Lighting fields. The R1 has no user lighting; they are written back as read.
    var lightingMode: UInt8 = 0
    var lightingSpeed: UInt8 = 3
    var brightness: UInt8 = 8
    var color = RGB(0, 0, 0xFF)

    public static let factory = PowerConfig(sleepMinutes: 0.5, deepSleepMinutes: 10, keyResponseMs: 8)

    public init(sleepMinutes: Double, deepSleepMinutes: Int, keyResponseMs: Int) {
        self.sleepMinutes = sleepMinutes
        self.deepSleepMinutes = deepSleepMinutes
        self.keyResponseMs = keyResponseMs
    }

    public func encode() throws -> [UInt8] {
        let half = Int((sleepMinutes * 2).rounded())
        guard (1...60).contains(half), Self.deepSleepRange.contains(deepSleepMinutes),
              Self.keyResponseRange.contains(keyResponseMs), keyResponseMs % 2 == 0 else {
            throw ReportError.unsupportedValue("power settings out of range")
        }
        let deep = UInt8(deepSleepMinutes)
        var b = [UInt8](repeating: 0, count: ReportID.power.length)
        b[0] = ReportID.power.rawValue
        b[1] = UInt8(ReportID.power.length)
        b[2] = 0x01
        b[3] = lightingMode << 4
        b[4] = (deep & 0xF0) | (lightingSpeed & 0x0F)
        b[5] = (deep & 0x0F) << 4 | (brightness & 0x0F)
        b[6] = color.r; b[7] = color.g; b[8] = color.b
        b[9] = UInt8(half)
        b[10] = UInt8(keyResponseMs / 2)
        let sum = checksum(b, 3...10)
        b[11] = UInt8(sum >> 8); b[12] = UInt8(sum & 0xFF)
        return b
    }

    public init(report b: [UInt8]) throws {
        try verify(b, id: .power, sum: 3...10)
        lightingMode = b[3] >> 4
        lightingSpeed = b[4] & 0x0F
        brightness = b[5] & 0x0F
        color = RGB(b[6], b[7], b[8])
        deepSleepMinutes = min(max(Int(b[4] & 0xF0 | b[5] >> 4), 1), 60)
        sleepMinutes = Double(min(max(Int(b[9]), 1), 60)) / 2
        keyResponseMs = min(max(Int(b[10]) * 2, 4), 50)
    }
}

// MARK: - Device info (report 0x0B)

public struct DeviceInfo: Equatable, Sendable {
    public var modelID: UInt8
    public var raw: [UInt8]

    public static let r1ModelID: UInt8 = 0x10

    public init(report b: [UInt8]) throws {
        guard b.count >= ReportID.deviceInfo.length, b[0] == ReportID.deviceInfo.rawValue else {
            throw ReportError.malformed(.deviceInfo)
        }
        modelID = b[3]
        raw = Array(b.prefix(ReportID.deviceInfo.length))
    }

    public var modelName: String {
        modelID == Self.r1ModelID ? "Attack Shark R1" : String(format: "Attack Shark (model 0x%02X)", modelID)
    }

    /// The last two bytes look like a major.minor revision; shown for reference only.
    public var revision: String { "\(raw[6]).\(raw[7])" }
}

// MARK: - Status events (input report 0x03)

public enum DeviceEvent: Equatable, Sendable {
    /// Sent by the receiver roughly every two seconds while the mouse is linked.
    case battery(percent: Int, awake: Bool)
    /// The DPI button changed the active stage (0-based).
    case dpiStage(Int)
    /// Result of a configuration write.
    case ack(report: UInt8, accepted: Bool)

    public init?(report b: [UInt8]) {
        guard b.count >= 5, b[0] == 0x03 else { return nil }
        switch b[2] {
        case 0x40: self = .battery(percent: min(Int(b[4]), 10) * 10, awake: b[3] != 0)
        case 0x10 where b[3] >= 1: self = .dpiStage(Int(b[3]) - 1)
        case 0x50: self = .ack(report: b[4], accepted: b[3] == 0)
        default: return nil
        }
    }
}

/// Steadies the battery reading. The R1 reports in 10% steps and flickers
/// between two neighbouring steps for a long time as the charge crosses a
/// boundary; this holds the displayed level until the new one clearly wins.
public struct BatteryFilter: Sendable {
    private var samples: [Int] = []
    public private(set) var level: Int?
    private let window: Int

    public init(window: Int = 15) { self.window = window }

    public mutating func add(_ percent: Int) -> Int {
        samples.append(percent)
        if samples.count > window { samples.removeFirst() }
        guard let current = level else {
            level = percent
            return percent
        }
        let count = samples.filter { $0 == percent }.count
        let stillSeen = samples.contains(current)
        if percent != current, !stillSeen || count * 3 >= window * 2 { level = percent }
        return level ?? percent
    }

    public mutating func reset() {
        samples = []
        level = nil
    }
}
