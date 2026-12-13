import SharkKit
import SwiftUI

struct GeneralPane: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var updater: Updater
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Toggle("Open at Login", isOn: Binding { preferences.launchAtLogin } set: { preferences.setLaunchAtLogin($0) })
                Toggle("Show Battery Level in Menu Bar", isOn: $preferences.general.showBatteryInMenuBar)
                Toggle(isOn: $preferences.general.showDPIOverlay) {
                    Text("Show DPI When It Changes")
                    Text("Displays the new sensitivity on screen when you press the DPI button.")
                }
            } footer: {
                Footnote("Riptide stays in the menu bar after you close this window, keeping smooth scrolling and battery alerts active.")
            }

            Section("Mouse") {
                LabeledContent("Model", value: model.info?.modelName ?? "—")
                LabeledContent("Connection", value: model.connectionDescription)
                LabeledContent("Hardware Revision", value: model.info?.revision ?? "—")
                Button("Restore Default Settings…") { confirmReset = true }
                    .disabled(!model.isReady)
            }

            Section {
                Toggle("Check for Updates Automatically", isOn: $updater.checksAutomatically)
                Toggle("Download and Install Updates Automatically", isOn: $updater.installsAutomatically)
                    .disabled(!updater.checksAutomatically)
                LabeledContent("Version") {
                    HStack(spacing: 12) {
                        Text(Self.version)
                        Button("Check Now") { updater.checkForUpdates() }
                            .disabled(!updater.canCheck)
                    }
                }
            } header: {
                Text("Updates")
            } footer: {
                Footnote(updater.isAvailable
                         ? "Updates are signed by the developer and verified before they install. Checking sends no information about you or your Mac."
                         : "This is a development build, so it does not update itself.")
            }

            Section {
                Link("Source Code and Releases", destination: URL(string: "https://github.com/ivansandev/riptide")!)
                Link("Report a Problem", destination: URL(string: "https://github.com/ivansandev/riptide/issues")!)
            } header: {
                Text("About Riptide")
            } footer: {
                Footnote("Open source under the MIT License. An independent utility, not affiliated with Attack Shark.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Restore default settings?", isPresented: $confirmReset) {
            Button("Restore", role: .destructive) { model.restoreDefaultSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("DPI stages, polling rate, power timers and button assignments on the mouse return to their defaults.")
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let short = info["CFBundleShortVersionString"] as? String else { return "Development" }
        return "\(short) (\(info["CFBundleVersion"] as? String ?? "?"))"
    }
}
