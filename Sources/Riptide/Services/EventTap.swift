import AppKit
import CoreGraphics

/// A session event tap running on its own thread, so a busy main thread can
/// never make the pointer or the wheel stutter. Needs Accessibility access.
final class EventTap: @unchecked Sendable {
    /// Marks events Riptide posts so its own taps let them through untouched.
    static let signature: Int64 = 0x52_49_50_54 // "RIPT"

    typealias Handler = (CGEventType, CGEvent) -> Unmanaged<CGEvent>?

    private let name: String
    private let mask: CGEventMask
    private let handler: Handler
    private let lock = NSLock()
    private var port: CFMachPort?
    private var runLoop: CFRunLoop?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    init(name: String, events: [CGEventType], handler: @escaping Handler) {
        self.name = name
        self.mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        self.handler = handler
    }

    var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return port != nil
    }

    /// Returns false when macOS has not granted Accessibility access.
    func start() -> Bool {
        guard !isRunning else { return true }
        let callback: CGEventTapCallBack = { _, type, event, context in
            let tap = Unmanaged<EventTap>.fromOpaque(context!).takeUnretainedValue()
            return tap.dispatch(type, event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        lock.lock(); self.port = port; lock.unlock()
        let thread = Thread { [weak self] in
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            self?.lock.lock(); self?.runLoop = CFRunLoopGetCurrent(); self?.lock.unlock()
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = name
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        lock.lock()
        let port = port, runLoop = runLoop
        self.port = nil; self.runLoop = nil
        lock.unlock()
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    private func dispatch(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock(); let port = port; lock.unlock()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            // Still reported, so handlers can drop state an interruption may have stranded.
            return handler(type, event)
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.signature else {
            return Unmanaged.passUnretained(event)
        }
        return handler(type, event)
    }
}
