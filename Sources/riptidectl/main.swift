import Foundation
import SharkKit

// Small command-line companion: inspect and change mouse settings.
//   riptidectl status | watch | dpi <v1,v2,...> [active] | stage <n> | hz <125|250|500|1000>
//            | button <left|right|wheel|dpi|forward|back> <action>

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
let device = R1Device()
let connected = DispatchSemaphore(value: 0)
device.transport.onConnectionChange = { if $0 != nil { connected.signal() } }
device.transport.onEvent = { event in
    if args.first == "watch" { print(event) }
}
device.transport.start()
guard connected.wait(timeout: .now() + 2) == .success else {
    print("No Attack Shark receiver or cable found.")
    exit(1)
}

func fail(_ message: String) -> Never { print(message); exit(1) }

do {
    switch args.first ?? "status" {
    case "status":
        let s = try device.readState()
        print("\(s.info.modelName) via \(device.transport.connection == .wired ? "USB cable" : "2.4G receiver"), revision \(s.info.revision)")
        let stages = s.dpi.stages.enumerated().map { $0 == s.dpi.activeStage ? "[\($1)]" : "\($1)" }.joined(separator: " ")
        print("DPI stages:    \(stages)")
        print("Polling rate:  \(s.pollingRate.rawValue) Hz")
        print("Angle snap:    \(s.dpi.angleSnap)   Ripple control: \(s.dpi.rippleControl)")
        print("Sleep:         \(s.power.sleepMinutes) min   Deep sleep: \(s.power.deepSleepMinutes) min   Key response: \(s.power.keyResponseMs) ms")
        for button in PhysicalButton.allCases { print("  \(button.name): \(s.buttons[button].name)") }
    case "watch":
        print("Listening for status events (Ctrl-C to stop)…")
        Thread.sleep(forTimeInterval: Double(args.dropFirst().first ?? "") ?? 3600)
    case "dpi":
        guard args.count >= 2 else { fail("usage: riptidectl dpi 800,1600,3200 [active stage]") }
        var config = try device.readState().dpi
        config.stages = args[1].split(separator: ",").compactMap { Int($0) }.map(DPICodec.snap)
        config.activeStage = min(max((Int(args.dropFirst(2).first ?? "") ?? config.activeStage + 1) - 1, 0), config.stages.count - 1)
        try device.apply(config)
        print("DPI stages set to \(config.stages), active stage \(config.activeStage + 1)")
    case "stage":
        var config = try device.readState().dpi
        guard let n = Int(args.dropFirst().first ?? ""), config.stages.indices.contains(n - 1) else { fail("usage: riptidectl stage <1…\(config.stages.count)>") }
        config.activeStage = n - 1
        try device.apply(config)
        print("Active stage \(n) (\(config.stages[n - 1]) DPI)")
    case "hz":
        guard let rate = PollingRate(rawValue: Int(args.dropFirst().first ?? "") ?? 0) else { fail("usage: riptidectl hz <125|250|500|1000>") }
        try device.apply(rate)
        print("Polling rate set to \(rate.rawValue) Hz")
    case "button":
        let buttons: [String: PhysicalButton] = ["left": .left, "right": .right, "wheel": .wheel, "dpi": .dpi,
                                                 "forward": .forward, "back": .back]
        let actions: [String: ButtonAction] = [
            "left-click": .leftClick, "right-click": .rightClick, "middle-click": .middleClick,
            "back": .back, "forward": .forward, "double-click": .doubleClick,
            "dpi-cycle": .dpiCycle, "dpi-up": .dpiUp, "dpi-down": .dpiDown,
            "disabled": .disabled,
        ]
        guard args.count == 3, let button = buttons[args[1]], let action = actions[args[2]] else {
            fail("usage: riptidectl button <\(buttons.keys.sorted().joined(separator: "|"))> <\(actions.keys.sorted().joined(separator: "|"))>")
        }
        var map = try device.readState().buttons
        map[button] = action
        try device.apply(map)
        let stored = try device.readState().buttons[button]
        print("\(button.name): \(stored.name)\(stored == action ? "" : " (the mouse kept its old setting)")")
    default:
        fail("usage: riptidectl [status | watch [seconds] | dpi <list> [active] | stage <n> | hz <rate> | button <name> <action>]")
    }
} catch {
    fail("Error: \((error as? LocalizedError)?.errorDescription ?? "\(error)")")
}
