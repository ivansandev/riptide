// Watches the Attack Shark receiver for keyboard and system-control reports.
// Usage: swift Scripts/keystroke-watch.swift [seconds]   (default 180)
// Reading the keyboard channels needs Input Monitoring for the app running it
// (e.g. Terminal) in System Settings > Privacy & Security. Mouse movement is
// only counted; key reports are printed with a timestamp.
import Foundation
import IOKit.hid
setvbuf(stdout, nil, _IOLBF, 0)
let duration = Double(CommandLine.arguments.dropFirst().first ?? "180") ?? 180
let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(m, [kIOHIDVendorIDKey: 0x1D57] as CFDictionary)
let devices = IOHIDManagerCopyDevices(m) as! Set<IOHIDDevice>
var mouseReports = 0
final class Ctx { let name: String; var buf = [UInt8](repeating: 0, count: 256); init(_ n: String) { name = n } }
var ctxs: [Ctx] = []
for d in devices {
  let u = IOHIDDeviceGetProperty(d, "PrimaryUsage" as CFString) as! Int
  let size = IOHIDDeviceGetProperty(d, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0
  let name = u == 2 ? "mouse" : u == 6 ? "keyboard(\(size)B)" : "system/consumer/vendor"
  let r = IOHIDDeviceOpen(d, 0)
  print("open \(name): \(r == kIOReturnSuccess ? "ok" : String(format: "0x%08X", r))")
  guard r == kIOReturnSuccess else { continue }
  let c = Ctx(name); ctxs.append(c)
  c.buf.withUnsafeMutableBufferPointer { p in
    IOHIDDeviceRegisterInputReportCallback(d, p.baseAddress!, p.count, { ctx, _, _, _, id, report, len in
      let c = Unmanaged<Ctx>.fromOpaque(ctx!).takeUnretainedValue()
      let bytes = (0..<len).map { report[$0] }
      if c.name == "mouse" { mouseReports += 1; return }
      // Status reports (ID 3) from the config channel are the battery heartbeat.
      if c.name.hasPrefix("system"), bytes.first == 3 { return }
      let nonzero = bytes.contains { $0 != 0 }
      print("\(Date()) \(c.name) id=\(id) \(nonzero ? "KEY DATA" : "release") " + bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
    }, Unmanaged.passUnretained(c).toOpaque())
  }
  IOHIDDeviceScheduleWithRunLoop(d, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
}
print("watching for \(Int(duration))s")
CFRunLoopRunInMode(.defaultMode, duration, false)
print("done; mouse reports seen: \(mouseReports)")
