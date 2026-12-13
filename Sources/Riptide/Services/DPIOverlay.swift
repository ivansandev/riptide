import AppKit
import SwiftUI

/// A brief on-screen bezel shown when the DPI button changes the stage or a
/// gesture runs an action, in the spirit of the system volume indicator.
@MainActor
final class DPIOverlay {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(dpi: Int, stage: Int, count: Int, color: Color) {
        present(OverlayView(dpi: dpi, stage: stage, count: count, color: color))
    }

    func showAction(symbol: String, title: String) {
        present(ActionView(symbol: symbol, title: title))
    }

    private func present(_ view: some View) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: view)
        panel.setContentSize(NSSize(width: 220, height: 104))
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.midX - 110, y: frame.minY + 120))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideTask?.cancel()
        hideTask = Task { [weak panel] in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                panel?.animator().alphaValue = 0
            } completionHandler: {
                Task { @MainActor in if panel?.alphaValue == 0 { panel?.orderOut(nil) } }
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }

    struct OverlayView: View {
        let dpi: Int, stage: Int, count: Int
        let color: Color

        var body: some View {
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(dpi.formatted(.number.grouping(.never)))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("DPI").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                }
                HStack(spacing: 5) {
                    ForEach(0..<count, id: \.self) { index in
                        Capsule()
                            .fill(index == stage ? AnyShapeStyle(color) : AnyShapeStyle(.quaternary))
                            .frame(width: index == stage ? 22 : 10, height: 5)
                    }
                }
            }
            .frame(width: 220, height: 104)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    struct ActionView: View {
        let symbol: String, title: String

        var body: some View {
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
            }
            .frame(width: 220, height: 104)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}
