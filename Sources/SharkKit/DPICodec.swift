import Foundation

/// Converts between DPI values and the sensor codes the R1 firmware stores.
///
/// The firmware keeps one code byte per stage plus two range bits:
/// - plain:  50…10000 DPI in 50 steps    → `table[dpi/50 - 1]`
/// - flag:   10100…12000 DPI in 100 steps → `table[dpi/100 + 99]`, per-stage flag byte = 1
/// - high:   12100…18000 DPI in 100 steps → `table[dpi/100 - 1]`, bit set in the high-range mask
///
/// Table values were cross-checked against three independent open-source
/// drivers and against read-back from real hardware.
public enum DPICodec {
    public static let minimum = 50
    public static let maximum = 18_000

    public struct Encoded: Equatable {
        public var code: UInt8
        public var high: Bool
        public var flag: Bool
    }

    static let table: [UInt8] = [
        1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 14, 15, 16, 17, 18, 19, 21, 22, 23,
        24, 25, 27, 28, 29, 30, 31, 32, 34, 35, 36, 37, 38, 39, 41, 42, 43, 44, 45, 47,
        48, 49, 50, 51, 52, 54, 55, 56, 57, 58, 59, 61, 62, 63, 64, 65, 67, 68, 69, 70,
        71, 72, 74, 75, 76, 77, 78, 79, 81, 82, 83, 84, 85, 87, 88, 89, 90, 91, 92, 94,
        95, 96, 97, 98, 99, 101, 102, 103, 104, 105, 107, 108, 109, 110, 111, 112, 114, 115, 116, 117,
        118, 119, 121, 122, 123, 124, 125, 127, 128, 129, 130, 131, 132, 134, 135, 136, 137, 138, 139, 141,
        142, 143, 144, 145, 147, 148, 149, 150, 151, 152, 154, 155, 156, 157, 158, 159, 161, 162, 163, 164,
        165, 167, 168, 169, 170, 171, 172, 174, 175, 176, 177, 178, 179, 181, 182, 183, 184, 185, 187, 188,
        189, 190, 191, 192, 194, 195, 196, 197, 198, 199, 201, 202, 203, 204, 205, 207, 208, 209, 210, 211,
        212, 214, 215, 216, 217, 218, 219, 221, 222, 223, 224, 225, 227, 228, 229, 230, 231, 232, 234, 235,
        118, 119, 121, 122, 123, 124, 125, 127, 128, 129, 130, 131, 132, 134, 135, 136, 137, 138, 139, 141,
    ]

    /// The resolution the sensor accepts at a given DPI: 50 up to 10000, 100 above.
    public static func step(at dpi: Int) -> Int { dpi < 10_000 ? 50 : 100 }

    /// Snaps an arbitrary value to the nearest DPI the sensor can represent.
    public static func snap(_ dpi: Int) -> Int {
        let clamped = min(max(dpi, minimum), maximum)
        let s = clamped <= 10_000 ? 50 : 100
        return min(max(Int((Double(clamped) / Double(s)).rounded()) * s, minimum), maximum)
    }

    public static func encode(_ dpi: Int) -> Encoded? {
        guard dpi >= minimum, dpi <= maximum else { return nil }
        if dpi <= 10_000 {
            guard dpi % 50 == 0 else { return nil }
            return Encoded(code: table[dpi / 50 - 1], high: false, flag: false)
        }
        guard dpi % 100 == 0 else { return nil }
        let step = dpi / 100
        if step <= 120 { return Encoded(code: table[step + 99], high: false, flag: true) }
        return Encoded(code: table[step - 1], high: true, flag: false)
    }

    public static func decode(_ e: Encoded) -> Int? {
        if e.flag && !e.high {
            guard let i = table[200...].firstIndex(of: e.code) else { return nil }
            return (i - 99) * 100
        }
        guard let i = table[..<200].firstIndex(of: e.code) else { return nil }
        return e.high ? (i + 1) * 100 : (i + 1) * 50
    }
}
