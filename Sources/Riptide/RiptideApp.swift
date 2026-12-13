import AppKit
import SwiftUI

@main
struct RiptideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var preferences: Preferences
    @StateObject private var model: AppModel
    @StateObject private var navigator: Navigator
    @StateObject private var updater = Updater()

    init() {
        let preferences = Preferences()
        let model = AppModel(preferences: preferences)
        let navigator = Navigator()
        _preferences = StateObject(wrappedValue: preferences)
        _model = StateObject(wrappedValue: model)
        _navigator = StateObject(wrappedValue: navigator)
        AppDelegate.environment = (model, preferences, navigator)
    }

    var body: some Scene {
        Window("Riptide", id: "main") {
            MainWindow()
                .environmentObject(model)
                .environmentObject(preferences)
                .environmentObject(navigator)
                .environmentObject(updater)
        }
        .defaultSize(width: 900, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheck)
            }
        }

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(model)
                .environmentObject(preferences)
                .environmentObject(navigator)
                .environmentObject(updater)
        } label: {
            MenuBarLabel(model: model, preferences: preferences)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the App before launch finishes, so the mouse connection and
    /// smooth scrolling start even when no window is ever shown.
    static var environment: (model: AppModel, preferences: Preferences, navigator: Navigator)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
        guard let environment = Self.environment else { return }
        environment.model.start()
        Snapshotter.runIfRequested(environment.model, environment.preferences, environment.navigator)

        // Started by macOS at login: stay out of the way in the menu bar.
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.eventID == kAEOpenApplication,
           event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            DispatchQueue.main.async {
                NSApp.windows.filter { $0.identifier?.rawValue.contains("main") == true }.forEach { $0.close() }
            }
        }
    }

    /// The app lives on in the menu bar; only the Quit command ends it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        return true
    }

    /// Leave the Dock once the main window is gone, like other menu bar utilities.
    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window.identifier?.rawValue.contains("main") == true else { return }
        DispatchQueue.main.async {
            let remaining = NSApp.windows.contains { $0.isVisible && $0.identifier?.rawValue.contains("main") == true }
            if !remaining { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
