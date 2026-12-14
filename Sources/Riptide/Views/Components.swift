import SharkKit
import SwiftUI

/// App-wide navigation state, so tiles and the menu bar can jump to a pane.
@MainActor
final class Navigator: ObservableObject {
    @Published var pane: Pane? = .overview
}

enum Pane: String, CaseIterable, Identifiable {
    case overview, sensitivity, buttons, power, scrolling, gestures, general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .sensitivity: "Sensitivity"
        case .buttons: "Buttons"
        case .power: "Battery & Power"
        case .scrolling: "Scrolling"
        case .gestures: "Gestures"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "computermouse.fill"
        case .sensitivity: "scope"
        case .buttons: "hand.tap.fill"
        case .power: "battery.75percent"
        case .scrolling: "arrow.up.and.down"
        case .gestures: "hand.draw.fill"
        case .general: "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .overview: .blue
        case .sensitivity: .orange
        case .buttons: .purple
        case .power: .green
        case .scrolling: .teal
        case .gestures: .indigo
        case .general: .gray
        }
    }

    /// Panes that edit settings stored on the mouse.
    var needsDevice: Bool { self == .sensitivity || self == .buttons || self == .power }
}

/// A System Settings–style sidebar glyph: white symbol on a tinted tile.
struct TileIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

struct BatteryRing: View {
    let percent: Int?
    var lineWidth: CGFloat = 7

    static func color(for percent: Int?) -> Color {
        guard let percent else { return .secondary }
        return percent <= 20 ? .red : percent <= 30 ? .orange : .green
    }

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(percent ?? 0) / 100)
                .stroke(Self.color(for: percent).gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: percent)
        }
        .accessibilityElement()
        .accessibilityLabel("Battery")
        .accessibilityValue(percent.map { "\($0) percent" } ?? "Unknown")
    }
}

struct BatteryGlyph: View {
    let percent: Int?

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(percent.map { $0 <= 20 ? Color.red : .primary } ?? .secondary)
    }

    private var symbol: String {
        guard let percent else { return "battery.0percent" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

/// A rounded card surface used for hero areas outside of forms.
struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator.opacity(0.6)))
    }
}

/// Explanatory text under a form section, set like System Settings does.
struct Footnote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Small caption shown in the toolbar while changes travel to the mouse.
struct SyncIndicator: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            switch model.sync {
            case .idle:
                EmptyView()
            case .saving:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Saving…")
                }
            case .saved:
                Label("Saved to Mouse", systemImage: "checkmark.circle.fill")
                    .symbolRenderingMode(.multicolor)
            case .failed(let message):
                Button { model.dismissError() } label: {
                    Label("Not Saved", systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                }
                .buttonStyle(.plain)
                .help(message)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .animation(.default, value: model.sync)
    }
}

/// Shown on panes whose features need an event tap until macOS allows it.
struct AccessibilityBanner: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.needsAccessibility {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "hand.raised.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Accessibility Access Needed").font(.headline)
                        Text("Smooth scrolling and gestures reshape mouse events as they arrive, which macOS only allows for apps you approve in Privacy & Security › Accessibility.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Open Accessibility Settings…") {
                            model.requestAccessibility()
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// Shown in place of the settings panes while the mouse is on Bluetooth.
struct BluetoothNotice: View {
    var body: some View {
        ContentUnavailableView {
            Label("Connected over Bluetooth", systemImage: "antenna.radiowaves.left.and.right")
        } description: {
            Text("Over Bluetooth the R1 only reports its battery. To change DPI, polling rate, buttons or power settings, switch the mouse to 2.4G with the receiver plugged in, or connect the USB cable. The mouse keeps those settings when you switch back.")
        }
    }
}

/// Wraps a pane that only makes sense with a mouse attached.
struct DeviceGate<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @ViewBuilder var content: Content

    var body: some View {
        if model.onBluetooth {
            BluetoothNotice()
        } else {
            gated
        }
    }

    @ViewBuilder private var gated: some View {
        switch model.link {
        case .ready:
            content
        case .waiting(.wireless):
            ContentUnavailableView {
                Label("Looking for Your Mouse", systemImage: "dot.radiowaves.left.and.right")
            } description: {
                Text("The receiver is plugged in. Switch the mouse to 2.4G and click a button to wake it.")
            }
        case .waiting(.wired):
            ContentUnavailableView("Connecting…", systemImage: "cable.connector")
        case .noReceiver:
            ContentUnavailableView {
                Label("No Mouse Connected", systemImage: "computermouse")
            } description: {
                Text("Plug in the Attack Shark R1's 2.4G receiver or its USB cable.")
            }
        }
    }
}

extension Double {
    /// "30 seconds", "1 minute", "2.5 minutes".
    var minutesDescription: String {
        if self < 1 { return "\(Int(self * 60)) seconds" }
        let value = self == rounded() ? "\(Int(self))" : String(format: "%.1f", self)
        return self == 1 ? "1 minute" : "\(value) minutes"
    }
}
