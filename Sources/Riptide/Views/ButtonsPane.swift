import SharkKit
import SwiftUI

struct ButtonsPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: PhysicalButton? = .back
    @State private var recording: PhysicalButton?
    @State private var showLeftClickAlert = false

    private static let order: [PhysicalButton] = [.left, .right, .wheel, .dpi, .forward, .back]

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                MouseDiagram(selection: selection) { selection = $0 }
                    .frame(maxHeight: 330)
                Text("Click a button to select it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(width: 290)
            .frame(maxHeight: .infinity)

            Form {
                Section {
                    ForEach(Self.order) { button in
                        row(button)
                    }
                } footer: {
                    Footnote("Assignments are stored on the mouse, so they work on any computer without Riptide running. macOS actions send the system's default keyboard shortcuts.")
                }
                Section {
                    Button("Restore Default Buttons") { model.buttons = .factory }
                        .disabled(model.buttons == .factory)
                }
            }
            .formStyle(.grouped)
        }
        .sheet(item: $recording) { button in
            ShortcutRecorder(title: "Shortcut for \(button.name)",
                             prompt: "Press the key combination you want this button to type.") { assign($0, to: button) }
        }
        .alert("Keep a Left Click", isPresented: $showLeftClickAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("At least one button has to stay assigned to Left Click, otherwise the mouse can no longer click.")
        }
    }

    private func row(_ button: PhysicalButton) -> some View {
        let action = model.buttons[button]
        return LabeledContent {
            Menu {
                actionMenu(for: button, current: action)
            } label: {
                Text(action.name)
            }
            .fixedSize()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(selection == button ? Color.accentColor : Color.clear)
                    .frame(width: 6, height: 6)
                Text(button.name)
                    .fontWeight(selection == button ? .semibold : .regular)
                if action != button.factoryAction {
                    Text("Customized")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { selection = button }
    }

    @ViewBuilder
    private func actionMenu(for button: PhysicalButton, current: ButtonAction) -> some View {
        let item = { (action: ButtonAction) in
            Toggle(action.name, isOn: Binding { current == action } set: { _ in assign(action, to: button) })
        }
        Section("Mouse") {
            ForEach([ButtonAction.leftClick, .rightClick, .middleClick, .back, .forward, .doubleClick], id: \.self) { item($0) }
        }
        Section("Sensitivity") {
            ForEach([ButtonAction.dpiCycle, .dpiUp, .dpiDown], id: \.self) { item($0) }
        }
        Section("Shortcuts") {
            Menu("macOS") { ForEach(Shortcut.system, id: \.self) { item($0.action) } }
            Menu("Navigation") { ForEach(Shortcut.navigation, id: \.self) { item($0.action) } }
            Menu("Editing") { ForEach(Shortcut.editing, id: \.self) { item($0.action) } }
            Menu("Media") { ForEach(MediaKey.allCases, id: \.self) { item(.media($0)) } }
            Menu("Scroll") { ForEach([ButtonAction.scrollUp, .scrollDown], id: \.self) { item($0) } }
            Button("Record Shortcut…") { selection = button; recording = button }
        }
        Section {
            item(.disabled)
        }
    }

    private func assign(_ action: ButtonAction, to button: PhysicalButton) {
        var map = model.buttons
        map[button] = action
        guard map.hasLeftClick else {
            showLeftClickAlert = true
            return
        }
        selection = button
        model.buttons = map
    }
}

/// Captures a key combination and hands it back as a button action.
struct ShortcutRecorder: View {
    let title: String
    let prompt: String
    let onCommit: (ButtonAction) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var modifiers = KeyModifiers()
    @State private var captured: ButtonAction?
    @State private var unsupported = false
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 18) {
            Text(title).font(.headline)

            Text(display)
                .font(.system(size: 30, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 76)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(captured == nil ? .secondary : .primary)

            Text(unsupported ? "That key isn't supported. Try another." : prompt)
                .font(.callout)
                .foregroundStyle(unsupported ? .red : .secondary)

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                Button("Use Shortcut") {
                    if let captured { onCommit(captured) }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(captured == nil)
            }
        }
        .padding(22)
        .frame(width: 380)
        .onAppear(perform: startListening)
        .onDisappear(perform: stopListening)
    }

    private var display: String {
        if let captured { return captured.name }
        return modifiers.isEmpty ? "Type Shortcut" : modifiers.symbols
    }

    private func startListening() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let mods = Self.modifiers(from: event.modifierFlags)
            if event.type == .flagsChanged {
                if captured == nil { modifiers = mods }
                return nil
            }
            if let usage = KeyUsage.usage(forKeyCode: event.keyCode) {
                captured = .key(mods, usage: usage)
                unsupported = false
            } else {
                unsupported = true
            }
            return nil
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static func modifiers(from flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var mods = KeyModifiers()
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.option) { mods.insert(.option) }
        if flags.contains(.shift) { mods.insert(.shift) }
        if flags.contains(.command) { mods.insert(.command) }
        return mods
    }
}
