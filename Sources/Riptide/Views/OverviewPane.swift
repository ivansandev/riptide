import SharkKit
import SwiftUI

struct OverviewPane: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var navigator: Navigator

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                hero
                LazyVGrid(columns: columns, spacing: 14) {
                    tile(.sensitivity, value: model.isReady ? (model.dpi.activeDPI.map { "\($0) DPI" } ?? "—") : "—",
                         detail: model.isReady ? "Stage \(model.dpi.activeStage + 1) of \(model.dpi.stages.count)" : unavailable)
                    tile(.sensitivity, title: "Polling Rate", symbol: "waveform.path", tint: .pink,
                         value: model.isReady ? "\(model.pollingRate.rawValue) Hz" : (model.onBluetooth ? "~125 Hz" : "—"),
                         detail: model.isReady ? "\(1000 / model.pollingRate.rawValue) ms between reports" : (model.onBluetooth ? "Fixed by Bluetooth" : "Unavailable"))
                    tile(.buttons, value: model.isReady ? customizedDescription : "—",
                         detail: model.isReady ? "Stored on the mouse" : unavailable)
                    tile(.scrolling, value: preferences.scroll.enabled ? "Smooth" : "Standard",
                         detail: preferences.scroll.reverse ? "Direction reversed" : "Default direction")
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }

    private var unavailable: String { model.onBluetooth ? "Change over 2.4G or cable" : "Unavailable" }

    private var customizedDescription: String {
        let changed = PhysicalButton.allCases.filter { model.buttons[$0] != $0.factoryAction }.count
        return changed == 0 ? "Default" : "\(changed) Customized"
    }

    private var hero: some View {
        Card(padding: 24) {
            HStack(spacing: 28) {
                MouseDiagram(selection: nil)
                    .frame(height: 210)
                    .opacity(model.isReady ? 1 : 0.45)

                VStack(alignment: .leading, spacing: 6) {
                    Text(model.info?.modelName ?? "Attack Shark R1")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    HStack(spacing: 6) {
                        Image(systemName: connectionSymbol)
                        Text(model.connectionDescription)
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)

                    Spacer(minLength: 18)

                    if model.isReady {
                        stageStrip
                    } else {
                        Text(waitingHint)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                batteryDial
            }
            .frame(height: 210)
        }
    }

    private var connectionSymbol: String {
        if model.onBluetooth { return "antenna.radiowaves.left.and.right" }
        return switch model.link {
        case .ready(.wired), .waiting(.wired): "cable.connector"
        case .ready(.wireless): "dot.radiowaves.left.and.right"
        default: "antenna.radiowaves.left.and.right.slash"
        }
    }

    private var waitingHint: String {
        if model.onBluetooth {
            return "Connected over Bluetooth, which reports about 125 times a second. Settings can be changed only over 2.4G or the USB cable."
        }
        return switch model.link {
        case .noReceiver: "Plug in the 2.4G receiver or USB cable to get started."
        default: "Switch the mouse to 2.4G and click a button to wake it."
        }
    }

    /// Quick DPI switcher mirroring the mouse's own stages.
    private var stageStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DPI Stage").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Array(model.dpi.stages.enumerated()), id: \.offset) { index, dpi in
                    let active = index == model.dpi.activeStage
                    Button { model.dpi.activeStage = index } label: {
                        Text(dpi.formatted(.number.grouping(.never)))
                            .font(.callout.weight(active ? .semibold : .regular))
                            .monospacedDigit()
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                                        in: Capsule())
                            .foregroundStyle(active ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stage \(index + 1), \(dpi) DPI")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    private var batteryDial: some View {
        VStack(spacing: 8) {
            ZStack {
                BatteryRing(percent: model.battery, lineWidth: 9)
                VStack(spacing: 0) {
                    Text(model.battery.map { "\($0)" } ?? "—")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(model.battery == nil ? "" : "percent").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 104, height: 104)
            Text(batteryCaption).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var batteryCaption: String {
        if model.battery != nil { return "Battery" }
        if model.onBluetooth {
            return model.bluetooth.accessDenied ? "Allow Bluetooth access in Privacy & Security" : "Reading battery…"
        }
        if case .ready(.wired) = model.link { return "Charging over USB" }
        return "Battery unavailable"
    }

    private func tile(_ pane: Pane, title: String? = nil, symbol: String? = nil, tint: Color? = nil,
                      value: String, detail: String) -> some View {
        Button { navigator.pane = pane } label: {
            Card {
                HStack(spacing: 12) {
                    TileIcon(symbol: symbol ?? pane.symbol, tint: tint ?? pane.tint, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title ?? pane.title).font(.caption).foregroundStyle(.secondary)
                        Text(value).font(.title3.weight(.semibold)).monospacedDigit()
                        Text(detail).font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
