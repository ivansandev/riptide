import SharkKit
import SwiftUI

struct MainWindow: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var navigator: Navigator

    var body: some View {
        NavigationSplitView {
            List(selection: $navigator.pane) {
                Section("Mouse") {
                    ForEach([Pane.overview, .sensitivity, .buttons, .power]) { row($0) }
                }
                Section("This Mac") {
                    ForEach([Pane.scrolling, .gestures, .general]) { row($0) }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
            .safeAreaInset(edge: .bottom) { SidebarStatus() }
        } detail: {
            let pane = navigator.pane ?? .overview
            Group {
                switch pane {
                case .overview: OverviewPane()
                case .sensitivity: DeviceGate { SensitivityPane() }
                case .buttons: DeviceGate { ButtonsPane() }
                case .power: DeviceGate { PowerPane() }
                case .scrolling: ScrollingPane()
                case .gestures: GesturesPane()
                case .general: GeneralPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(pane.title)
            .toolbar { ToolbarItem(placement: .primaryAction) { SyncIndicator() } }
        }
        .frame(minWidth: 820, minHeight: 560)
    }

    private func row(_ pane: Pane) -> some View {
        NavigationLink(value: pane) {
            Label { Text(pane.title) } icon: { TileIcon(symbol: pane.symbol, tint: pane.tint) }
        }
    }
}

/// Connection and battery at a glance, pinned to the bottom of the sidebar.
private struct SidebarStatus: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.isReady || model.onBluetooth ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
            Text(model.connectionDescription)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let battery = model.battery {
                BatteryGlyph(percent: battery)
                Text("\(battery)%").monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
