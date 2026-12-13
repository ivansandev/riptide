import SwiftUI

struct ScrollingPane: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        Form {
            AccessibilityBanner()

            Section {
                Toggle(isOn: $preferences.scroll.enabled) {
                    Text("Smooth Scrolling")
                    Text("Glide through pages like a trackpad instead of jumping line by line.")
                }
                Group {
                    LabeledSlider(title: "Distance per Notch", value: $preferences.scroll.distance, range: 20...200, step: 5,
                                  label: "\(Int(preferences.scroll.distance)) px")
                    LabeledSlider(title: "Smoothness", value: $preferences.scroll.smoothness, range: 0...1, step: 0.05,
                                  label: smoothnessLabel)
                    LabeledSlider(title: "Acceleration", value: $preferences.scroll.acceleration, range: 0...1, step: 0.05,
                                  label: "\(Int(preferences.scroll.acceleration * 100))%")
                }
                .disabled(!preferences.scroll.enabled)
            } footer: {
                Footnote("Applies to wheel mice only. Trackpads and Magic Mouse keep their own behaviour.")
            }

            Section("Direction") {
                Toggle(isOn: $preferences.scroll.reverse) {
                    Text("Reverse Wheel Direction")
                    Text("Independent of the trackpad's natural scrolling setting.")
                }
                Toggle(isOn: $preferences.scroll.shiftScrollsHorizontally) {
                    Text("Hold Shift to Scroll Horizontally")
                }
                .disabled(!preferences.scroll.enabled)
            }

            Section("Try It") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(1...60, id: \.self) { line in
                            HStack {
                                Text("\(line)").monospacedDigit().foregroundStyle(.tertiary).frame(width: 26, alignment: .trailing)
                                Capsule().fill(.quaternary).frame(width: CGFloat(60 + (line * 37) % 220), height: 7)
                                Spacer()
                            }
                            .frame(height: 22)
                        }
                    }
                }
                .frame(height: 132)
            }
        }
        .formStyle(.grouped)
    }

    private var smoothnessLabel: String {
        switch preferences.scroll.smoothness {
        case ..<0.25: "Snappy"
        case ..<0.6: "Balanced"
        default: "Gliding"
        }
    }
}
