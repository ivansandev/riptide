import SharkKit
import SwiftUI

struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "computermouse.fill")
            if preferences.general.showBatteryInMenuBar, let battery = model.battery {
                Text("\(battery)%")
            }
        }
        .accessibilityLabel(model.battery.map { "Riptide, mouse battery \($0) percent" } ?? "Riptide")
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var updater: Updater
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TileIcon(symbol: "computermouse.fill", tint: .blue, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.info?.modelName ?? "Attack Shark R1").font(.headline)
                    Text(model.connectionDescription).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let battery = model.battery {
                    HStack(spacing: 4) {
                        BatteryGlyph(percent: battery)
                        Text("\(battery)%").monospacedDigit()
                    }
                    .font(.callout)
                }
            }

            if model.isReady {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DPI").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        ForEach(Array(model.dpi.stages.enumerated()), id: \.offset) { index, dpi in
                            let active = index == model.dpi.activeStage
                            Button { model.dpi.activeStage = index } label: {
                                Text(dpi.formatted(.number.grouping(.never)))
                                    .font(.caption.weight(active ? .semibold : .regular))
                                    .monospacedDigit()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .foregroundStyle(active ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Stage \(index + 1), \(dpi) DPI")
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Polling Rate").font(.caption).foregroundStyle(.secondary)
                    Picker("Polling Rate", selection: $model.pollingRate) {
                        ForEach(PollingRate.allCases) { Text(verbatim: "\($0.rawValue)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }

            if model.onBluetooth {
                Text("DPI and polling rate can be changed only over 2.4G or the USB cable.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                switchRow("Smooth Scrolling", isOn: $preferences.scroll.enabled)
                switchRow("Gestures", isOn: $preferences.gestures.enabled)
            }

            Divider()

            HStack {
                Button("Open Riptide") {
                    NSApp.setActivationPolicy(.regular)
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    dismiss()
                }
                Spacer()
                if updater.isAvailable {
                    Button {
                        dismiss()
                        updater.checkForUpdates()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .help("Check for Updates")
                    .accessibilityLabel("Check for Updates")
                    .disabled(!updater.canCheck)
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 300)
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}
