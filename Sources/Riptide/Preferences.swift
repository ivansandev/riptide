import Foundation
import ServiceManagement

/// Settings that live on the Mac rather than on the mouse.
@MainActor
final class Preferences: ObservableObject {
    struct General: Codable, Equatable {
        var showBatteryInMenuBar = true
        var showDPIOverlay = true
        var lowBatteryAlerts = true
        var lowBatteryThreshold = 20
    }

    @Published var scroll: SmoothScroller.Settings { didSet { save(scroll, "scroll") } }
    @Published var gestures: GestureSettings { didSet { save(gestures, "gestures") } }
    @Published var general: General { didSet { save(general, "general") } }
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults == .standard { Self.migrateFromEarlierBundleID(into: defaults) }
        scroll = Self.load("scroll", from: defaults) ?? .init()
        gestures = Self.load("gestures", from: defaults) ?? .init()
        general = Self.load("general", from: defaults) ?? .init()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Riptide: login item change failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    /// Builds before the first public release used a different bundle identifier;
    /// bring their settings across once.
    private static func migrateFromEarlierBundleID(into defaults: UserDefaults) {
        let keys = ["scroll", "gestures", "general"]
        guard keys.allSatisfy({ defaults.object(forKey: $0) == nil }),
              let old = UserDefaults(suiteName: "app.riptide.Riptide") else { return }
        for key in keys {
            if let value = old.object(forKey: key) { defaults.set(value, forKey: key) }
        }
    }
}
