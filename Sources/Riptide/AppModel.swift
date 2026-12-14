import AppKit
import Combine
import SharkKit
import SwiftUI

/// Mirrors the mouse's stored configuration and keeps the two in sync:
/// edits are written to the device after a short pause, and anything the
/// device rejects is rolled back by reading its state again.
@MainActor
final class AppModel: ObservableObject {
    enum Link: Equatable {
        case noReceiver
        /// Receiver or cable present, mouse not answering (off, asleep, out of range).
        case waiting(Connection)
        case ready(Connection)
    }

    enum Sync: Equatable {
        case idle, saving, saved
        case failed(String)
    }

    private enum Section: Hashable { case dpi, polling, power, buttons }

    @Published private(set) var link: Link = .noReceiver
    @Published private(set) var info: DeviceInfo?
    /// Battery as reported through the receiver.
    @Published private(set) var receiverBattery: Int?
    @Published private(set) var sync: Sync = .idle
    /// Smooth scrolling or gestures are on but macOS has not granted Accessibility access.
    @Published private(set) var needsAccessibility = false
    /// The latest gesture, so the Gestures pane can light up what just ran.
    @Published private(set) var lastGesture: GestureEvent?

    struct GestureEvent: Equatable {
        let id = UUID()
        let direction: GestureDirection?
        let action: GestureAction
    }

    @Published var dpi = DPIConfig.factory { didSet { if dpi != oldValue { edited(.dpi) } } }
    @Published var pollingRate = PollingRate.hz1000 { didSet { if pollingRate != oldValue { edited(.polling) } } }
    @Published var power = PowerConfig.factory { didSet { if power != oldValue { edited(.power) } } }
    @Published var buttons = ButtonMap.factory { didSet { if buttons != oldValue { edited(.buttons) } } }

    let preferences: Preferences

    /// The one connection to the mouse. Its reads and writes are serialized;
    /// a second connection would race for the receiver's single read grant.
    let device: R1Device
    private let deviceQueue = DispatchQueue(label: "riptide.device", qos: .userInitiated)
    private let scroller = SmoothScroller()
    private let gestures = GestureEngine()
    private let notifier = BatteryNotifier()
    private let overlay = DPIOverlay()
    /// The same mouse when it is switched to Bluetooth instead of 2.4G.
    let bluetooth = BluetoothMouse()

    private var connection: Connection?
    private var loaded = false
    private var loading = false
    private var applyingRemote = false
    private var lastStatus = Date.distantPast
    private var batteryFilter = BatteryFilter()
    private var promptedForAccessibility = false
    private var probing = false
    private var contact = ContactSchedule()
    private var pending: [Section: Task<Void, Never>] = [:]
    private var savedResetTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    var isReady: Bool { if case .ready = link { true } else { false } }

    /// Connected over Bluetooth, where only the battery can be read; settings
    /// need the receiver or the cable.
    var onBluetooth: Bool { bluetooth.isConnected && !isReady }

    /// Battery from whichever link the mouse is using.
    var battery: Int? { receiverBattery ?? (bluetooth.isConnected ? bluetooth.battery : nil) }

    /// One-line summary of internal state for logs and test failures.
    var debugState: String {
        "link=\(link) sync=\(sync) loaded=\(loaded) loading=\(loading) pending=\(pending.count) statusAge=\(Int(Date().timeIntervalSince(lastStatus)))s"
    }

    init(preferences: Preferences, device: R1Device = R1Device()) {
        self.preferences = preferences
        self.device = device
    }

    func start() {
        device.transport.onConnectionChange = { [weak self] kind in
            Task { @MainActor in self?.connectionChanged(kind) }
        }
        device.transport.onEvent = { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        device.transport.start()
        notifier.requestAuthorization()

        bluetooth.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)
        bluetooth.$battery
            .compactMap { $0 }
            .sink { [weak self] level in
                guard let self, self.receiverBattery == nil else { return }
                self.notifier.update(percent: level, threshold: self.preferences.general.lowBatteryThreshold,
                                     enabled: self.preferences.general.lowBatteryAlerts)
            }
            .store(in: &cancellables)
        bluetooth.start()

        gestures.onGesture = { [weak self] direction, action in
            MainActor.assumeIsolated { self?.gestureRan(direction, action) }
        }
        preferences.$scroll
            .sink { [weak self] in self?.applyEventTaps(scroll: $0) }
            .store(in: &cancellables)
        preferences.$gestures
            .sink { [weak self] in self?.applyEventTaps(gestures: $0) }
            .store(in: &cancellables)

        // Presence watchdog: the receiver stays plugged in when the mouse is
        // switched off, so "connected" is judged by how recently it spoke.
        Timer.publish(every: 2, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.heartbeat() }
            .store(in: &cancellables)
    }

    // MARK: Connection

    private func connectionChanged(_ kind: Connection?) {
        connection = kind
        loaded = false
        contact.reset()
        if let kind {
            link = .waiting(kind)
            load()
        } else {
            link = .noReceiver
            receiverBattery = nil
            batteryFilter.reset()
            info = nil
        }
    }

    private func heartbeat() {
        guard let connection else { return }
        if needsAccessibility { applyEventTaps() }
        // A sleeping mouse cannot answer, and a receiver flooded with requests
        // for one can wedge until it is replugged. So while the mouse is quiet,
        // ask less and less often; it announces itself with a status report
        // when it wakes, which brings everything back at once.
        let now = Date()
        guard contact.isDue(now) else { return }
        guard loaded else {
            contact.attempted(now)
            return load()
        }
        // Status reports arrive every couple of seconds but thin out while
        // settings are being exchanged, so silence alone proves nothing:
        // ask the mouse directly before declaring it gone.
        guard connection == .wireless, !probing, now.timeIntervalSince(lastStatus) > 8 else { return }
        contact.attempted(now)
        probing = true
        Task {
            let result = await run { try $0.transport.read(.pollingRate) }
            probing = false
            guard self.connection == connection else { return }
            switch result {
            case .success:
                lastStatus = Date()
                contact.reset()
            case .failure:
                loaded = false
                link = .waiting(connection)
                receiverBattery = nil
                batteryFilter.reset()
            }
        }
    }

    private func handle(_ event: DeviceEvent) {
        switch event {
        case .battery(let percent, _):
            lastStatus = Date()
            contact.reset()
            let level = batteryFilter.add(percent)
            receiverBattery = level
            notifier.update(percent: level, threshold: preferences.general.lowBatteryThreshold,
                            enabled: preferences.general.lowBatteryAlerts)
            if !loaded { load() }
        case .dpiStage(let stage):
            lastStatus = Date()
            contact.reset()
            guard loaded, dpi.stages.indices.contains(stage) else { return }
            remote { dpi.activeStage = stage }
            if preferences.general.showDPIOverlay {
                overlay.show(dpi: dpi.stages[stage], stage: stage, count: dpi.stages.count, color: stageColor(stage))
            }
        case .ack:
            break
        }
    }

    /// Runs a mutation that reflects the device's own state, so it must not be written back.
    private func remote(_ change: () -> Void) {
        applyingRemote = true
        change()
        applyingRemote = false
    }

    private func load() {
        guard !loading, let connection else { return }
        loading = true
        Task {
            let result = await run { try $0.readState() }
            loading = false
            guard self.connection == connection else { return }
            switch result {
            case .success(let state):
                // Never clobber edits the user made while the read was in flight.
                guard pending.isEmpty else { return }
                remote {
                    info = state.info
                    dpi = state.dpi
                    pollingRate = state.pollingRate
                    power = state.power
                    buttons = state.buttons
                }
                loaded = true
                lastStatus = Date()
                contact.reset()
                link = .ready(connection)
            case .failure:
                break // heartbeat retries
            }
        }
    }

    // MARK: Writing

    private func edited(_ section: Section) {
        guard !applyingRemote, loaded else { return }
        pending[section]?.cancel()
        pending[section] = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await write(section)
        }
    }

    private func write(_ section: Section) async {
        sync = .saving
        savedResetTask?.cancel()
        let dpi = dpi, rate = pollingRate, power = power, buttons = buttons
        let result = await run { device in
            switch section {
            case .dpi: try device.apply(dpi)
            case .polling: try device.apply(rate)
            case .power: try device.apply(power)
            case .buttons: try device.apply(buttons)
            }
        }
        guard !Task.isCancelled else { return }
        pending[section] = nil
        switch result {
        case .success:
            lastStatus = Date()
            guard pending.isEmpty else { return }
            sync = .saved
            savedResetTask = Task {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled, sync == .saved { sync = .idle }
            }
        case .failure(let error):
            sync = .failed((error as? LocalizedError)?.errorDescription ?? "The change could not be saved.")
            // Show what the mouse really holds rather than an edit that never landed.
            if pending.isEmpty { load() }
        }
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable (R1Device) throws -> T) async -> Result<T, Error> {
        let device = device
        return await withCheckedContinuation { continuation in
            deviceQueue.async { continuation.resume(returning: Result { try work(device) }) }
        }
    }

    func dismissError() {
        if case .failed = sync { sync = .idle }
    }

    func restoreDefaultSettings() {
        dpi = .factory
        pollingRate = .hz1000
        power = .factory
        buttons = .factory
    }

    // MARK: Scrolling and gestures

    /// Publishers deliver the new value before the property changes, so it is passed in.
    private func applyEventTaps(scroll: SmoothScroller.Settings? = nil, gestures gestureSettings: GestureSettings? = nil) {
        let scrollOK = scroller.apply(scroll ?? preferences.scroll)
        let gesturesOK = gestures.apply(gestureSettings ?? preferences.gestures)
        needsAccessibility = !(scrollOK && gesturesOK)
        // Let macOS show its own prompt once, the moment a feature first wants it.
        if needsAccessibility, !promptedForAccessibility {
            promptedForAccessibility = true
            EventTap.requestTrust()
        }
    }

    func requestAccessibility() {
        EventTap.requestTrust()
    }

    private func gestureRan(_ direction: GestureDirection?, _ action: GestureAction) {
        lastGesture = GestureEvent(direction: direction, action: action)
        if action.showsHUD {
            overlay.showAction(symbol: action.symbol, title: action.name)
        }
    }

    // MARK: Presentation helpers

    func stageColor(_ stage: Int) -> Color {
        guard dpi.colors.indices.contains(stage) else { return .accentColor }
        let c = dpi.colors[stage]
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    var connectionDescription: String {
        if onBluetooth { return "Bluetooth" }
        return switch link {
        case .noReceiver: "Not Connected"
        case .waiting(.wireless): "Looking for Mouse…"
        case .waiting(.wired): "Connecting…"
        case .ready(.wireless): "2.4G Wireless"
        case .ready(.wired): "USB Cable"
        }
    }
}

/// When to next ask an unresponsive mouse whether it is there: soon at first,
/// then backing off to once a minute. Any sign of life resets it.
struct ContactSchedule {
    static let delays: [TimeInterval] = [2, 5, 15, 30, 60]
    private(set) var failures = 0
    private var next = Date.distantPast

    func isDue(_ now: Date) -> Bool { now >= next }

    /// Records an attempt that has not yet heard back.
    mutating func attempted(_ now: Date) {
        next = now.addingTimeInterval(Self.delays[min(failures, Self.delays.count - 1)])
        failures += 1
    }

    mutating func reset() {
        failures = 0
        next = .distantPast
    }
}
