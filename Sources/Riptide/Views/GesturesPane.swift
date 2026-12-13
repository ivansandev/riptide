import SharkKit
import SwiftUI

struct GesturesPane: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences
    @State private var recording: Slot?

    /// A place an action can be assigned: one of four directions, or a click.
    enum Slot: Hashable, Identifiable {
        case direction(GestureDirection), click
        var id: Self { self }
    }

    private var settings: GestureSettings { preferences.gestures }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                GestureDial(settings: settings, last: model.lastGesture)
                Text(settings.enabled ? "Hold the \(settings.trigger.name.lowercased()) and move the mouse."
                                      : "Gestures are off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(width: 300)
            .frame(maxHeight: .infinity)

            Form {
                AccessibilityBanner()

                Section {
                    Toggle(isOn: $preferences.gestures.enabled) {
                        Text("Gesture Button")
                        Text("Hold a button and move the mouse to switch Spaces, open Mission Control and more.")
                    }
                    Picker("Button", selection: $preferences.gestures.trigger) {
                        ForEach(GestureTrigger.allCases) { Text($0.name).tag($0) }
                    }
                    .disabled(!settings.enabled)
                    mappingWarning
                }

                Section {
                    ForEach(GestureDirection.allCases) { direction in
                        row(.direction(direction))
                    }
                    row(.click)
                } header: {
                    Text("Actions")
                } footer: {
                    Footnote("A click without moving does what the button normally does. Spaces switch with the ⌃← and ⌃→ shortcuts, so keep those enabled in Keyboard Shortcuts › Mission Control.")
                }
                .disabled(!settings.enabled)

                Section("Feel") {
                    LabeledSlider(title: "Movement Needed", value: $preferences.gestures.distance, range: 20...150, step: 5,
                                  label: distanceLabel)
                    Toggle(isOn: $preferences.gestures.repeatGestures) {
                        Text("Repeat While Holding")
                        Text("Keep holding and swipe again to repeat, for example to move across several Spaces.")
                    }
                    Toggle(isOn: $preferences.gestures.freezePointer) {
                        Text("Keep Pointer Still While Gesturing")
                        Text("The pointer stays put while the button is held, the way trackpad swipes behave.")
                    }
                }
                .disabled(!settings.enabled)

                Section {
                    Button("Restore Default Actions") {
                        let defaults = GestureSettings()
                        for direction in GestureDirection.allCases {
                            preferences.gestures[direction] = defaults[direction]
                        }
                        preferences.gestures.click = defaults.click
                    }
                    .disabled(settings.hasDefaultActions)
                }
            }
            .formStyle(.grouped)
        }
        .sheet(item: $recording) { slot in
            ShortcutRecorder(title: "Shortcut for \(title(slot))",
                             prompt: "Press the key combination this gesture should send.") { action in
                if case .key(let mods, let usage) = action {
                    assign(.shortcut(modifiers: mods.rawValue, usage: usage), to: slot)
                }
            }
        }
    }

    /// The tap only sees the button if the mouse still sends its standard click.
    @ViewBuilder
    private var mappingWarning: some View {
        let trigger = settings.trigger
        if settings.enabled, model.isReady, model.buttons[trigger.physicalButton] != trigger.requiredAction {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text("The \(trigger.name.lowercased()) is set to \(model.buttons[trigger.physicalButton].name) on the mouse, so gestures can't see it.")
                    .font(.callout)
                Spacer(minLength: 8)
                Button("Set to \(trigger.requiredAction.name)") {
                    var map = model.buttons
                    map[trigger.physicalButton] = trigger.requiredAction
                    if map.hasLeftClick { model.buttons = map }
                }
            }
        }
    }

    private func title(_ slot: Slot) -> String {
        switch slot {
        case .direction(let direction): direction.name
        case .click: "Click Without Moving"
        }
    }

    private func action(_ slot: Slot) -> GestureAction {
        switch slot {
        case .direction(let direction): settings[direction]
        case .click: settings.click
        }
    }

    private func assign(_ action: GestureAction, to slot: Slot) {
        switch slot {
        case .direction(let direction): preferences.gestures[direction] = action
        case .click: preferences.gestures.click = action
        }
    }

    private func row(_ slot: Slot) -> some View {
        let current = action(slot)
        return LabeledContent {
            Menu {
                let item = { (choice: GestureAction) in
                    Toggle(choice.name, isOn: Binding { current == choice } set: { _ in assign(choice, to: slot) })
                }
                if slot == .click { item(.click) }
                Section("macOS") { ForEach(GestureAction.system, id: \.self) { item($0) } }
                Section("Shortcuts") {
                    Menu("Navigation") { ForEach(GestureAction.navigation, id: \.self) { item($0) } }
                    Menu("Editing") { ForEach(GestureAction.editing, id: \.self) { item($0) } }
                    Menu("Media") { ForEach(GestureAction.mediaKeys, id: \.self) { item($0) } }
                    Button("Record Shortcut…") { recording = slot }
                }
                Section { item(.none) }
            } label: {
                Label(current.name, systemImage: current.symbol)
            }
            .fixedSize()
        } label: {
            Label {
                Text(title(slot))
            } icon: {
                Image(systemName: slot == .click ? "cursorarrow.click" : "arrow.\(slotDirection(slot))")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func slotDirection(_ slot: Slot) -> String {
        if case .direction(let direction) = slot { return direction.rawValue }
        return ""
    }

    private var distanceLabel: String {
        switch settings.distance {
        case ..<40: "Short"
        case ..<90: "Medium"
        default: "Long"
        }
    }
}

/// A compass of the four gesture actions around the button, lighting up
/// whichever direction last ran.
private struct GestureDial: View {
    let settings: GestureSettings
    let last: AppModel.GestureEvent?
    @State private var lit: GestureDirection??

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                chip(.up)
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
            GridRow {
                chip(.left)
                center
                chip(.right)
            }
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                chip(.down)
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
        .opacity(settings.enabled ? 1 : 0.45)
        .onChange(of: last) { _, event in
            guard let event else { return }
            withAnimation(.easeOut(duration: 0.15)) { lit = .some(event.direction) }
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                if last == event { withAnimation(.easeOut(duration: 0.4)) { lit = nil } }
            }
        }
    }

    private var center: some View {
        let active = lit == .some(nil)
        return VStack(spacing: 4) {
            Image(systemName: "computermouse.fill")
                .font(.system(size: 22))
                .foregroundStyle(active ? Color.white : Color.indigo)
            Text(settings.click.name)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(width: 78, height: 78)
        .background(Circle().fill(active ? AnyShapeStyle(Color.indigo.gradient) : AnyShapeStyle(.background.secondary)))
        .overlay(Circle().strokeBorder(Color.indigo.opacity(0.5), lineWidth: 1.5))
    }

    private func chip(_ direction: GestureDirection) -> some View {
        let action = settings[direction]
        let active = lit == .some(direction)
        return VStack(spacing: 5) {
            Image(systemName: direction.symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(active ? Color.white : Color.indigo)
            Image(systemName: action.symbol)
                .font(.system(size: 17))
                .symbolRenderingMode(.hierarchical)
            Text(action.name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(active ? Color.white : (action == .none ? Color.secondary : Color.primary))
        .frame(width: 78, height: 78)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(active ? AnyShapeStyle(Color.indigo.gradient) : AnyShapeStyle(.background.secondary)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator.opacity(0.6)))
        .scaleEffect(active ? 1.06 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(direction.name): \(action.name)")
    }
}
