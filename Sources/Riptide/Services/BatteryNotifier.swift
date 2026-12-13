import Foundation
import UserNotifications

/// Posts a notification when the mouse battery runs low. One alert per
/// 10% step downwards; re-arms once the mouse has been charged.
final class BatteryNotifier {
    private var lastAlertLevel: Int?
    private var authorized = false

    /// Notifications need a real app bundle; `swift run` and the test runner have none.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
    }

    func requestAuthorization() {
        center?.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            DispatchQueue.main.async { self?.authorized = granted }
        }
    }

    /// Returns true when an alert was posted.
    @discardableResult
    func update(percent: Int, threshold: Int, enabled: Bool) -> Bool {
        guard Self.shouldAlert(percent: percent, threshold: threshold, lastAlert: &lastAlertLevel), enabled else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Mouse Battery Low"
        content.body = "Attack Shark R1 is at \(percent)%. Plug it in soon."
        content.sound = .default
        center?.add(UNNotificationRequest(identifier: "riptide.battery", content: content, trigger: nil))
        return true
    }

    static func shouldAlert(percent: Int, threshold: Int, lastAlert: inout Int?) -> Bool {
        if percent > threshold {
            lastAlert = nil
            return false
        }
        if let last = lastAlert, percent >= last { return false }
        lastAlert = percent
        return true
    }
}
