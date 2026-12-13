import AppKit
import SwiftUI

/// Development aid: `Riptide --snapshot <dir>` renders every pane, the menu
/// bar panel and the DPI overlay to PNG files and quits, so layouts can be
/// reviewed without clicking through the app.
@MainActor
enum Snapshotter {
    static func runIfRequested(_ model: AppModel, _ preferences: Preferences, _ navigator: Navigator) {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--snapshot"), args.indices.contains(flag + 1) else { return }
        let directory = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
        Task {
            try? await Task.sleep(for: .seconds(4))
            for pane in Pane.allCases {
                navigator.pane = pane
                try? await Task.sleep(for: .milliseconds(700))
                guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true }),
                      let view = window.contentView?.superview ?? window.contentView else { continue }
                write(view, to: directory.appendingPathComponent("\(pane.rawValue).png"))
            }

            let panel = MenuBarPanel()
                .environmentObject(model).environmentObject(preferences).environmentObject(navigator)
                .environmentObject(Updater())
                .background(Color(nsColor: .windowBackgroundColor))
            await render(panel, to: directory.appendingPathComponent("menubar.png"))

            let stage = model.dpi.activeStage
            let overlay = DPIOverlay.OverlayView(dpi: model.dpi.activeDPI ?? 1600, stage: stage,
                                                 count: model.dpi.stages.count, color: model.stageColor(stage))
                .padding(20)
                .background(Color(nsColor: .underPageBackgroundColor))
            await render(overlay, to: directory.appendingPathComponent("overlay.png"))
            NSApp.terminate(nil)
        }
    }

    private static func render(_ content: some View, to url: URL) async {
        let host = NSHostingView(rootView: content)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(500))
        write(host, to: url)
        window.close()
    }

    private static func write(_ view: NSView, to url: URL) {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
