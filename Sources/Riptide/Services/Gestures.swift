import AppKit
import CoreGraphics
import SharkKit

// MARK: - Model

enum GestureDirection: String, Codable, CaseIterable, Identifiable {
    case up, down, left, right

    var id: String { rawValue }

    /// The dominant direction of a movement, in screen coordinates (y grows downward).
    init(_ travel: CGVector) {
        if abs(travel.dx) > abs(travel.dy) {
            self = travel.dx < 0 ? .left : .right
        } else {
            self = travel.dy < 0 ? .up : .down
        }
    }

    var name: String {
        switch self {
        case .up: "Move Up"
        case .down: "Move Down"
        case .left: "Move Left"
        case .right: "Move Right"
        }
    }

    var symbol: String { "arrow.\(rawValue)" }

    var opposite: GestureDirection {
        switch self {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }
}

/// Which mouse button starts a gesture. The app sees the button the mouse
/// reports, so the physical button has to keep sending its standard click.
enum GestureTrigger: String, Codable, CaseIterable, Identifiable {
    case back, forward, middle

    var id: String { rawValue }

    /// CoreGraphics button number: 2 middle, 3 back, 4 forward.
    var buttonNumber: Int64 {
        switch self {
        case .middle: 2
        case .back: 3
        case .forward: 4
        }
    }

    var physicalButton: PhysicalButton {
        switch self {
        case .back: .back
        case .forward: .forward
        case .middle: .wheel
        }
    }

    /// What the physical button must be assigned to on the mouse.
    var requiredAction: ButtonAction {
        switch self {
        case .back: .back
        case .forward: .forward
        case .middle: .middleClick
        }
    }

    var name: String { physicalButton.name }
}

enum GestureAction: Codable, Hashable {
    case none
    /// For a press without movement: the button's ordinary click.
    case click
    case missionControl, appExpose, showDesktop, apps, previousSpace, nextSpace
    case media(MediaKey)
    case shortcut(modifiers: UInt8, usage: UInt8)

    static var system: [GestureAction] {
        var list: [GestureAction] = [.missionControl, .appExpose, .showDesktop]
        if SystemActions.appsURL != nil { list.append(.apps) }
        return list + [.previousSpace, .nextSpace]
    }

    static let navigation: [GestureAction] = Shortcut.navigation.map(GestureAction.init)
    static let editing: [GestureAction] = Shortcut.editing.map(GestureAction.init)
    static let mediaKeys: [GestureAction] = MediaKey.allCases.map(GestureAction.media)

    init(_ shortcut: Shortcut) {
        self = .shortcut(modifiers: shortcut.modifiers.rawValue, usage: shortcut.usage)
    }

    var name: String {
        switch self {
        case .none: "Do Nothing"
        case .click: "Normal Click"
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .showDesktop: "Show Desktop"
        case .apps: "Apps"
        case .previousSpace: "Previous Space"
        case .nextSpace: "Next Space"
        case .media(let key): key.name
        case .shortcut(let mods, let usage):
            Shortcut.preset(KeyModifiers(rawValue: mods), usage)?.name
                ?? KeyModifiers(rawValue: mods).symbols + KeyUsage.label(usage)
        }
    }

    var symbol: String {
        switch self {
        case .none: "nosign"
        case .click: "cursorarrow.click"
        case .missionControl: "rectangle.3.group"
        case .appExpose: "rectangle.stack"
        case .showDesktop: "macwindow.on.rectangle"
        case .apps: "square.grid.3x3"
        case .previousSpace: "arrow.left.square"
        case .nextSpace: "arrow.right.square"
        case .media(let key):
            switch key {
            case .playPause: "playpause.fill"
            case .nextTrack: "forward.fill"
            case .previousTrack: "backward.fill"
            case .mute: "speaker.slash.fill"
            case .volumeUp: "speaker.wave.3.fill"
            case .volumeDown: "speaker.wave.1.fill"
            }
        case .shortcut: "command"
        }
    }

    /// Whether Riptide confirms the action on screen. System features such as
    /// Mission Control and the volume bezel already give their own feedback.
    var showsHUD: Bool {
        switch self {
        case .shortcut: true
        case .media(let key): [.playPause, .nextTrack, .previousTrack].contains(key)
        default: false
        }
    }
}

struct GestureSettings: Codable, Equatable {
    var enabled = false
    var trigger = GestureTrigger.back
    var up = GestureAction.missionControl
    var down = GestureAction.appExpose
    var left = GestureAction.previousSpace
    var right = GestureAction.nextSpace
    var click = GestureAction.click
    /// Pixels of mouse travel before a gesture counts.
    var distance = 50.0
    /// Hold the pointer in place while a gesture is drawn.
    var freezePointer = true
    /// Allow several swipes in one hold.
    var repeatGestures = true

    init() {}

    subscript(direction: GestureDirection) -> GestureAction {
        get {
            switch direction {
            case .up: up
            case .down: down
            case .left: left
            case .right: right
            }
        }
        set {
            switch direction {
            case .up: up = newValue
            case .down: down = newValue
            case .left: left = newValue
            case .right: right = newValue
            }
        }
    }

    var hasDefaultActions: Bool {
        let d = GestureSettings()
        return up == d.up && down == d.down && left == d.left && right == d.right && click == d.click
    }

    // Tolerates keys added in later versions, so saved settings survive updates.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GestureSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        trigger = (try? c.decodeIfPresent(GestureTrigger.self, forKey: .trigger)) ?? d.trigger
        up = (try? c.decodeIfPresent(GestureAction.self, forKey: .up)) ?? d.up
        down = (try? c.decodeIfPresent(GestureAction.self, forKey: .down)) ?? d.down
        left = (try? c.decodeIfPresent(GestureAction.self, forKey: .left)) ?? d.left
        right = (try? c.decodeIfPresent(GestureAction.self, forKey: .right)) ?? d.right
        click = (try? c.decodeIfPresent(GestureAction.self, forKey: .click)) ?? d.click
        distance = try c.decodeIfPresent(Double.self, forKey: .distance) ?? d.distance
        freezePointer = try c.decodeIfPresent(Bool.self, forKey: .freezePointer) ?? d.freezePointer
        repeatGestures = try c.decodeIfPresent(Bool.self, forKey: .repeatGestures) ?? d.repeatGestures
    }
}

// MARK: - Recognition

/// Turns the movement made while the gesture button is held into directions,
/// or a plain click when the mouse barely moved. Free of system calls.
///
/// One hold can carry several swipes, such as two to the right to move two
/// Spaces. Three rules keep that from misfiring:
/// - after a swipe, movement is ignored for a short cooldown, so one fast
///   fling counts once however far it travels;
/// - drifting back the opposite way needs twice the distance, so bringing the
///   hand back to centre does not undo the swipe just made;
/// - with `repeats` off, each hold fires at most once.
struct GestureRecognizer {
    var threshold = 50.0
    var repeats = true
    /// Seconds after a swipe during which movement is discarded.
    var cooldown = 0.18
    private(set) var isActive = false
    private(set) var travel = CGVector.zero
    private var last: GestureDirection?
    private var lastTime = 0.0

    init(threshold: Double = 50, repeats: Bool = true, cooldown: Double = 0.18) {
        self.threshold = threshold
        self.repeats = repeats
        self.cooldown = cooldown
    }

    mutating func begin() {
        isActive = true
        travel = .zero
        last = nil
    }

    /// Adds movement; returns a direction the moment the travel crosses the threshold.
    /// `time` is in seconds on any steady clock.
    mutating func move(dx: Double, dy: Double, at time: Double = 0) -> GestureDirection? {
        guard isActive, repeats || last == nil else { return nil }
        if last != nil, time - lastTime < cooldown {
            travel = .zero
            return nil
        }
        travel.dx += dx
        travel.dy += dy
        let direction = GestureDirection(travel)
        let needed = direction == last?.opposite ? threshold * 2 : threshold
        guard hypot(travel.dx, travel.dy) >= needed else { return nil }
        last = direction
        lastTime = time
        travel = .zero
        return direction
    }

    /// Ends the hold. Returns true when it was a click rather than a gesture.
    mutating func end() -> Bool {
        defer { isActive = false }
        return isActive && last == nil
    }

    mutating func cancel() { isActive = false }
}

// MARK: - Engine

/// Watches the gesture button through an event tap. Its press is held back
/// until release, so a plain click still reaches apps while a hold-and-move
/// becomes a system action instead.
final class GestureEngine: @unchecked Sendable {
    /// Called on the main thread after an action ran; direction is nil for a click.
    var onGesture: ((GestureDirection?, GestureAction) -> Void)?

    private let lock = NSLock()
    private var settings = GestureSettings()
    private var recognizer = GestureRecognizer()
    /// Where the pointer is held while the gesture button is down, if it is held.
    private var anchor: CGPoint?
    private lazy var tap = EventTap(name: "riptide.gesture.tap",
                                    events: [.otherMouseDown, .otherMouseUp, .otherMouseDragged]) { [weak self] type, event in
        self?.handle(type, event) ?? Unmanaged.passUnretained(event)
    }

    /// Returns false when gestures are wanted but Accessibility access is missing.
    @discardableResult
    func apply(_ new: GestureSettings) -> Bool {
        lock.lock()
        settings = new
        recognizer.threshold = new.distance
        recognizer.repeats = new.repeatGestures
        lock.unlock()
        if new.enabled { return tap.start() }
        tap.stop()
        lock.lock(); abandon(); lock.unlock()
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        lock.lock(); defer { lock.unlock() }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The release may have been missed: never leave the pointer stuck.
            abandon()
            return pass
        }
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        guard button == settings.trigger.buttonNumber else { return pass }

        switch type {
        case .otherMouseDown:
            recognizer.begin()
            anchor = settings.freezePointer ? event.location : nil
            return nil

        case .otherMouseDragged:
            guard recognizer.isActive else { return pass }
            hold()
            if let direction = recognizer.move(dx: event.getDoubleValueField(.mouseEventDeltaX),
                                               dy: event.getDoubleValueField(.mouseEventDeltaY),
                                               at: CACurrentMediaTime()) {
                perform(settings[direction], direction)
            }
            return nil

        case .otherMouseUp:
            guard recognizer.isActive else { return pass }
            let clicked = recognizer.end()
            unfreeze()
            guard clicked else { return nil }
            if settings.click == .click {
                replayClick(button: button, at: event.location)
            } else {
                perform(settings.click, nil)
            }
            return nil

        default:
            return pass
        }
    }

    private func abandon() {
        recognizer.cancel()
        unfreeze()
    }

    /// The window server has already moved the pointer by the time a tap sees
    /// the event, and detaching the mouse from the pointer only works for the
    /// frontmost app, so the pointer is put back where the press began instead.
    /// The movement still arrives in the events' delta fields.
    private func hold() {
        guard let anchor else { return }
        CGWarpMouseCursorPosition(anchor)
        // A warp pauses mouse input for a quarter second; re-associating ends
        // that pause so the next movement delta is not lost.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    private func unfreeze() {
        anchor = nil
    }

    private func perform(_ action: GestureAction, _ direction: GestureDirection?) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { SystemActions.perform(action) }
            self?.onGesture?(direction, action)
        }
    }

    /// Sends the press that was held back, marked so this tap lets it through.
    private func replayClick(button: Int64, at point: CGPoint) {
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                                      mouseButton: CGMouseButton(rawValue: UInt32(button)) ?? .center) else { continue }
            event.setIntegerValueField(.mouseEventButtonNumber, value: button)
            event.setIntegerValueField(.eventSourceUserData, value: EventTap.signature)
            event.post(tap: .cgSessionEventTap)
        }
    }
}

// MARK: - System actions

@MainActor
enum SystemActions {
    /// The app launcher that replaced Launchpad, where this macOS has one.
    nonisolated static let appsURL: URL? = {
        let url = URL(fileURLWithPath: "/System/Applications/Apps.app")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }()

    static func perform(_ action: GestureAction) {
        switch action {
        case .none, .click:
            break
        case .missionControl:
            if !dock("com.apple.expose.awake") { key(.control, usage: 0x52) }
        case .appExpose:
            if !dock("com.apple.expose.front.awake") { key(.control, usage: 0x51) }
        case .showDesktop:
            if !dock("com.apple.showdesktop.awake") { key([], usage: 0x44) }
        case .apps:
            if let appsURL { NSWorkspace.shared.openApplication(at: appsURL, configuration: .init()) }
        case .previousSpace:
            key(.control, usage: 0x50)
        case .nextSpace:
            key(.control, usage: 0x4F)
        case .media(let mediaKey):
            media(mediaKey)
        case .shortcut(let mods, let usage):
            key(KeyModifiers(rawValue: mods), usage: usage)
        }
    }

    /// The Dock's own entry points for Mission Control features. They work
    /// whatever the user's keyboard shortcuts are, unlike synthetic keys.
    private typealias DockNotify = @convention(c) (CFString, Int32) -> Void
    private static let dockNotify: DockNotify? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let symbol = dlsym(handle, "CoreDockSendNotification") else { return nil }
        return unsafeBitCast(symbol, to: DockNotify.self)
    }()

    private static func dock(_ notification: String) -> Bool {
        guard let dockNotify else { return false }
        dockNotify(notification as CFString, 0)
        return true
    }

    static func key(_ mods: KeyModifiers, usage: UInt8) {
        guard let code = KeyUsage.keyCode(forUsage: usage) else { return }
        var flags = CGEventFlags()
        if mods.contains(.control) { flags.insert(.maskControl) }
        if mods.contains(.option) { flags.insert(.maskAlternate) }
        if mods.contains(.shift) { flags.insert(.maskShift) }
        if mods.contains(.command) { flags.insert(.maskCommand) }
        // Arrow and function keys carry these flags when typed, and the
        // system's Space-switching shortcuts only match when they are present.
        if (0x4F...0x52).contains(usage) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
        if (0x3A...0x45).contains(usage) || (0x4A...0x4E).contains(usage) || (0x68...0x6F).contains(usage) {
            flags.insert(.maskSecondaryFn)
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    private static func media(_ key: MediaKey) {
        // NX_KEYTYPE values from IOKit's ev_keymap.h.
        let type: Int = switch key {
        case .volumeUp: 0
        case .volumeDown: 1
        case .mute: 7
        case .playPause: 16
        case .nextTrack: 17
        case .previousTrack: 18
        }
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                           data1: (type << 16) | (state << 8), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
