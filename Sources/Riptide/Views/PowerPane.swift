import SharkKit
import SwiftUI

struct PowerPane: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    BatteryRing(percent: model.battery)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.battery.map { "\($0)%" } ?? "—")
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text(batteryDetail).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                Toggle("Notify When Battery Is Low", isOn: $preferences.general.lowBatteryAlerts)
                Picker("Alert Level", selection: $preferences.general.lowBatteryThreshold) {
                    ForEach([10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                }
                .disabled(!preferences.general.lowBatteryAlerts)
            } header: {
                Text("Battery")
            } footer: {
                Footnote("The R1 reports its charge in 10% steps while connected through the 2.4G receiver.")
            }

            Section {
                LabeledSlider(title: "Sleep After", value: $model.power.sleepMinutes,
                              range: PowerConfig.sleepRange, step: 0.5,
                              label: model.power.sleepMinutes.minutesDescription)
                LabeledSlider(title: "Deep Sleep After", value: deepSleep, range: 1...60, step: 1,
                              label: Double(model.power.deepSleepMinutes).minutesDescription)
            } header: {
                Text("Energy Saving")
            } footer: {
                Footnote("Sleep wakes instantly when you move the mouse. Deep sleep saves the most power and wakes on a click.")
            }

            Section {
                LabeledSlider(title: "Key Response Time", value: keyResponse, range: 4...50, step: 2,
                              label: "\(model.power.keyResponseMs) ms")
            } header: {
                Text("Switches")
            } footer: {
                Footnote("How long a click must settle before it registers. Lower is faster; raise it if single clicks register twice.")
            }
        }
        .formStyle(.grouped)
    }

    private var batteryDetail: String {
        if model.battery != nil { return "Attack Shark R1 · 2.4G wireless" }
        if case .ready(.wired) = model.link { return "Not reported while connected by cable" }
        return "Waiting for the mouse to report"
    }

    private var deepSleep: Binding<Double> {
        Binding { Double(model.power.deepSleepMinutes) } set: { model.power.deepSleepMinutes = Int($0.rounded()) }
    }

    private var keyResponse: Binding<Double> {
        Binding { Double(model.power.keyResponseMs) } set: { model.power.keyResponseMs = Int(($0 / 2).rounded()) * 2 }
    }
}

/// A slider row with its current value shown at the trailing edge.
struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: String

    /// Snaps to `step` without drawing a tick mark for every stop.
    private var stepped: Binding<Double> {
        Binding { value } set: { value = min(max(($0 / step).rounded() * step, range.lowerBound), range.upperBound) }
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 12) {
                Slider(value: stepped, in: range)
                    .frame(minWidth: 180)
                    .accessibilityLabel(title)
                    .accessibilityValue(label)
                Text(label)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 92, alignment: .trailing)
            }
        }
    }
}
