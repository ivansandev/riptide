import Foundation

/// The remappable switches on the R1 and the firmware slot each one uses.
/// Slot 4 holds the Connection Mode key, which the underside button uses; the
/// firmware ignores reassignments there, so it is not offered.
public enum PhysicalButton: Int, CaseIterable, Identifiable, Sendable {
    case left = 0, right = 1, wheel = 2, dpi = 3, forward = 6, back = 7

    public var id: Int { rawValue }
    public var slot: Int { rawValue }

    public var name: String {
        switch self {
        case .left: "Left Button"
        case .right: "Right Button"
        case .wheel: "Wheel Click"
        case .dpi: "DPI Button"
        case .forward: "Forward Side Button"
        case .back: "Back Side Button"
        }
    }

    public var factoryAction: ButtonAction {
        switch self {
        case .left: .leftClick
        case .right: .rightClick
        case .wheel: .middleClick
        case .dpi: .dpiCycle
        case .forward: .forward
        case .back: .back
        }
    }
}

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let control = KeyModifiers(rawValue: 0x01)
    public static let shift = KeyModifiers(rawValue: 0x02)
    public static let option = KeyModifiers(rawValue: 0x04)
    public static let command = KeyModifiers(rawValue: 0x08)

    public var symbols: String {
        (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "")
            + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "")
    }
}

public enum MediaKey: UInt8, CaseIterable, Codable, Sendable {
    case previousTrack = 0x16, nextTrack = 0x17, playPause = 0x18
    case mute = 0x1A, volumeUp = 0x1B, volumeDown = 0x1C

    public var name: String {
        switch self {
        case .previousTrack: "Previous Track"
        case .nextTrack: "Next Track"
        case .playPause: "Play / Pause"
        case .mute: "Mute"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        }
    }
}

/// What a button does. Everything here is stored on the mouse and keeps
/// working when the app is not running.
public enum ButtonAction: Hashable, Sendable {
    case disabled
    case leftClick, rightClick, middleClick, back, forward, doubleClick
    case scrollUp, scrollDown
    case dpiCycle, dpiUp, dpiDown
    /// Cycles the connection mode (2.4G / Bluetooth). Read from slot 4, never offered.
    case modeKey
    case media(MediaKey)
    /// A keyboard shortcut: modifiers plus a USB HID keyboard usage.
    case key(KeyModifiers, usage: UInt8)
    /// A firmware code the app does not model; preserved verbatim.
    case raw(UInt8, UInt8, UInt8)

    private static let simple: [(UInt8, ButtonAction)] = [
        (0x01, .disabled), (0x02, .leftClick), (0x03, .rightClick), (0x04, .middleClick),
        (0x05, .back), (0x06, .forward), (0x07, .doubleClick), (0x09, .scrollUp), (0x0A, .scrollDown),
        (0x0D, .dpiCycle), (0x0E, .dpiUp), (0x0F, .dpiDown), (0x3C, .modeKey),
    ]

    public var bytes: [UInt8] {
        switch self {
        case .media(let key): return [key.rawValue, 0, 0]
        case .key(let mods, let usage): return [0x11, mods.rawValue, usage]
        case .raw(let a, let b, let c): return [a, b, c]
        default: return [Self.simple.first { $0.1 == self }!.0, 0, 0]
        }
    }

    public init(bytes b: [UInt8]) {
        if b[0] == 0x11 {
            self = .key(KeyModifiers(rawValue: b[1] & 0x0F), usage: b[2])
        } else if b[1] == 0, b[2] == 0, let media = MediaKey(rawValue: b[0]) {
            self = .media(media)
        } else if b[1] == 0, b[2] == 0, let match = Self.simple.first(where: { $0.0 == b[0] }) {
            self = match.1
        } else {
            self = .raw(b[0], b[1], b[2])
        }
    }

    public var name: String {
        switch self {
        case .disabled: "Disabled"
        case .leftClick: "Left Click"
        case .rightClick: "Right Click"
        case .middleClick: "Middle Click"
        case .back: "Back"
        case .forward: "Forward"
        case .doubleClick: "Double Click"
        case .scrollUp: "Scroll Up"
        case .scrollDown: "Scroll Down"
        case .dpiCycle: "Cycle DPI"
        case .dpiUp: "DPI Up"
        case .dpiDown: "DPI Down"
        case .modeKey: "Connection Mode"
        case .media(let key): key.name
        case .key(let mods, let usage): Shortcut.preset(mods, usage)?.name ?? (mods.symbols + KeyUsage.label(usage))
        case .raw(let a, let b, let c): String(format: "Custom (%02X %02X %02X)", a, b, c)
        }
    }
}

/// Keyboard shortcuts that drive macOS features out of the box.
public struct Shortcut: Hashable, Sendable {
    public var name: String
    public var modifiers: KeyModifiers
    public var usage: UInt8

    public var action: ButtonAction { .key(modifiers, usage: usage) }

    /// These rely on the default bindings in System Settings › Keyboard › Keyboard Shortcuts.
    public static let system: [Shortcut] = [
        Shortcut(name: "Mission Control", modifiers: .control, usage: 0x52),
        Shortcut(name: "App Exposé", modifiers: .control, usage: 0x51),
        Shortcut(name: "Show Desktop", modifiers: [], usage: 0x44),
        Shortcut(name: "Previous Space", modifiers: .control, usage: 0x50),
        Shortcut(name: "Next Space", modifiers: .control, usage: 0x4F),
        Shortcut(name: "Spotlight", modifiers: .command, usage: 0x2C),
        Shortcut(name: "App Switcher", modifiers: .command, usage: 0x2B),
    ]

    public static let navigation: [Shortcut] = [
        Shortcut(name: "Navigate Back (⌘[)", modifiers: .command, usage: 0x2F),
        Shortcut(name: "Navigate Forward (⌘])", modifiers: .command, usage: 0x30),
        Shortcut(name: "Previous Tab", modifiers: [.command, .shift], usage: 0x2F),
        Shortcut(name: "Next Tab", modifiers: [.command, .shift], usage: 0x30),
        Shortcut(name: "Close Tab", modifiers: .command, usage: 0x1A),
    ]

    public static let editing: [Shortcut] = [
        Shortcut(name: "Copy", modifiers: .command, usage: 0x06),
        Shortcut(name: "Paste", modifiers: .command, usage: 0x19),
        Shortcut(name: "Undo", modifiers: .command, usage: 0x1D),
        Shortcut(name: "Redo", modifiers: [.command, .shift], usage: 0x1D),
    ]

    public static func preset(_ mods: KeyModifiers, _ usage: UInt8) -> Shortcut? {
        (system + navigation + editing).first { $0.modifiers == mods && $0.usage == usage }
    }
}

/// USB HID keyboard usages (page 0x07) with display labels and macOS key codes.
public enum KeyUsage {
    /// (usage, label, macOS virtual key code)
    static let keys: [(UInt8, String, UInt16)] = {
        var k: [(UInt8, String, UInt16)] = []
        let letters: [(String, UInt16)] = [
            ("A", 0), ("B", 11), ("C", 8), ("D", 2), ("E", 14), ("F", 3), ("G", 5), ("H", 4), ("I", 34),
            ("J", 38), ("K", 40), ("L", 37), ("M", 46), ("N", 45), ("O", 31), ("P", 35), ("Q", 12),
            ("R", 15), ("S", 1), ("T", 17), ("U", 32), ("V", 9), ("W", 13), ("X", 7), ("Y", 16), ("Z", 6),
        ]
        for (i, l) in letters.enumerated() { k.append((UInt8(0x04 + i), l.0, l.1)) }
        let digits: [(String, UInt16)] = [
            ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23), ("6", 22), ("7", 26), ("8", 28), ("9", 25), ("0", 29),
        ]
        for (i, d) in digits.enumerated() { k.append((UInt8(0x1E + i), d.0, d.1)) }
        k += [
            (0x28, "↩", 36), (0x29, "⎋", 53), (0x2A, "⌫", 51), (0x2B, "⇥", 48), (0x2C, "Space", 49),
            (0x2D, "-", 27), (0x2E, "=", 24), (0x2F, "[", 33), (0x30, "]", 30), (0x31, "\\", 42),
            (0x33, ";", 41), (0x34, "'", 39), (0x35, "`", 50), (0x36, ",", 43), (0x37, ".", 47), (0x38, "/", 44),
            (0x3A, "F1", 122), (0x3B, "F2", 120), (0x3C, "F3", 99), (0x3D, "F4", 118), (0x3E, "F5", 96),
            (0x3F, "F6", 97), (0x40, "F7", 98), (0x41, "F8", 100), (0x42, "F9", 101), (0x43, "F10", 109),
            (0x44, "F11", 103), (0x45, "F12", 111),
            (0x4A, "Home", 115), (0x4B, "Page Up", 116), (0x4C, "⌦", 117), (0x4D, "End", 119), (0x4E, "Page Down", 121),
            (0x4F, "→", 124), (0x50, "←", 123), (0x51, "↓", 125), (0x52, "↑", 126),
            (0x68, "F13", 105), (0x69, "F14", 107), (0x6A, "F15", 113), (0x6B, "F16", 106),
            (0x6C, "F17", 64), (0x6D, "F18", 79), (0x6E, "F19", 80), (0x6F, "F20", 90),
        ]
        return k
    }()

    public static func label(_ usage: UInt8) -> String {
        keys.first { $0.0 == usage }?.1 ?? String(format: "Key 0x%02X", usage)
    }

    public static func usage(forKeyCode code: UInt16) -> UInt8? {
        keys.first { $0.2 == code }?.0
    }

    public static func keyCode(forUsage usage: UInt8) -> UInt16? {
        keys.first { $0.0 == usage }?.2
    }
}

// MARK: - Button table (report 0x08)

public struct ButtonMap: Equatable, Sendable {
    public static let slotCount = 18

    /// All eighteen firmware slots. Only six are wired to switches on the R1;
    /// the rest are carried through untouched.
    public private(set) var slots: [[UInt8]]

    public static let factory = ButtonMap(slots: [
        [0x02, 0, 0], [0x03, 0, 0], [0x04, 0, 0], [0x0D, 0, 0], [0x3C, 0, 0], [0x0F, 0, 0],
        [0x06, 0, 0], [0x05, 0, 0],
    ] + Array(repeating: [0x01, 0, 0], count: 8) + [[0x09, 0, 0], [0x0A, 0, 0]])

    init(slots: [[UInt8]]) { self.slots = slots }

    public subscript(button: PhysicalButton) -> ButtonAction {
        get { ButtonAction(bytes: slots[button.slot]) }
        set { slots[button.slot] = newValue.bytes }
    }

    /// A mouse with no way to left-click is hard to recover, so refuse to write one.
    public var hasLeftClick: Bool {
        PhysicalButton.allCases.contains { self[$0] == .leftClick }
    }

    public func encode() throws -> [UInt8] {
        guard hasLeftClick else { throw ReportError.unsupportedValue("no button is assigned to Left Click") }
        var b = [UInt8](repeating: 0, count: ReportID.buttons.length)
        b[0] = ReportID.buttons.rawValue
        b[1] = UInt8(ReportID.buttons.length)
        b[2] = 0x01
        for (i, slot) in slots.enumerated() { b.replaceSubrange((3 + i * 3)..<(6 + i * 3), with: slot) }
        let sum = checksum(b, 3...56)
        b[57] = UInt8(sum >> 8); b[58] = UInt8(sum & 0xFF)
        return b
    }

    public init(report b: [UInt8]) throws {
        try verify(b, id: .buttons, sum: 3...56)
        slots = (0..<Self.slotCount).map { Array(b[(3 + $0 * 3)..<(6 + $0 * 3)]) }
    }
}
