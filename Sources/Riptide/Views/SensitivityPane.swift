import SharkKit
import SwiftUI

struct SensitivityPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(model.dpi.stages.indices, id: \.self) { index in
                    StageRow(index: index)
                }
                if model.dpi.stages.count < DPIConfig.maxStages {
                    Button { addStage() } label: { Label("Add Stage", systemImage: "plus") }
                        .buttonStyle(.borderless)
                }
            } header: {
                Text("DPI Stages")
            } footer: {
                Footnote("The DPI button cycles through these stages. Select a stage to make it active now.")
            }

            Section {
                Picker("Polling Rate", selection: $model.pollingRate) {
                    ForEach(PollingRate.allCases) { Text(verbatim: "\($0.rawValue) Hz").tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Footnote("How often the mouse reports its position. Higher rates track more smoothly and use more battery.")
            }

            Section("Sensor") {
                Toggle(isOn: $model.dpi.angleSnap) {
                    Text("Angle Snapping")
                    Text("Straightens nearly horizontal and vertical movement.")
                }
                Toggle(isOn: $model.dpi.rippleControl) {
                    Text("Ripple Control")
                    Text("Filters sensor jitter at high DPI, adding a little latency.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addStage() {
        let last = model.dpi.stages.last ?? 800
        model.dpi.stages.append(DPICodec.snap(min(last * 2, DPICodec.maximum)))
    }
}

private struct StageRow: View {
    @EnvironmentObject private var model: AppModel
    let index: Int

    /// Slider position on a logarithmic scale, so low DPI values get the precision they need.
    private static let span = log(Double(DPICodec.maximum) / Double(DPICodec.minimum))

    private var dpi: Int { model.dpi.stages.indices.contains(index) ? model.dpi.stages[index] : DPICodec.minimum }
    private var isActive: Bool { model.dpi.activeStage == index }

    private var position: Binding<Double> {
        Binding {
            log(Double(dpi) / Double(DPICodec.minimum)) / Self.span
        } set: { newValue in
            setDPI(Int(Double(DPICodec.minimum) * exp(newValue * Self.span)))
        }
    }

    private var value: Binding<Int> {
        Binding { dpi } set: { setDPI($0) }
    }

    private func setDPI(_ raw: Int) {
        guard model.dpi.stages.indices.contains(index) else { return }
        model.dpi.stages[index] = DPICodec.snap(raw)
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { model.dpi.activeStage = index } label: {
                Image(systemName: isActive ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(isActive ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help(isActive ? "Active stage" : "Make this the active stage")
            .accessibilityLabel("Stage \(index + 1) active")
            .accessibilityAddTraits(isActive ? .isSelected : [])

            Circle().fill(model.stageColor(index)).frame(width: 9, height: 9)
                .help("Indicator colour on the mouse")
            Text("Stage \(index + 1)")
                .fontWeight(isActive ? .semibold : .regular)
                .frame(width: 58, alignment: .leading)

            Slider(value: position)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Stage \(index + 1) DPI")
                .accessibilityValue("\(dpi)")

            TextField("DPI", value: value, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .labelsHidden()
                .frame(width: 66)
            Stepper("DPI", value: value, in: DPICodec.minimum...DPICodec.maximum, step: DPICodec.step(at: dpi))
                .labelsHidden()

            Button(role: .destructive) { remove() } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .disabled(model.dpi.stages.count <= 1)
            .help("Remove stage")
            .accessibilityLabel("Remove stage \(index + 1)")
        }
    }

    private func remove() {
        var config = model.dpi
        guard config.stages.count > 1, config.stages.indices.contains(index) else { return }
        config.stages.remove(at: index)
        if index < config.activeStage || config.activeStage >= config.stages.count {
            config.activeStage = max(0, config.activeStage - 1)
        }
        model.dpi = config
    }
}
