import Combine
import Sparkle
import SwiftUI

/// Signed automatic updates through Sparkle. Only active in a packaged app
/// whose Info.plist names an update feed, so development builds and tests
/// never contact the network.
@MainActor
final class Updater: ObservableObject {
    private let controller: SPUStandardUpdaterController?
    private var cancellables: Set<AnyCancellable> = []

    @Published private(set) var canCheck = false
    @Published var checksAutomatically = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = checksAutomatically }
    }
    @Published var installsAutomatically = false {
        didSet { controller?.updater.automaticallyDownloadsUpdates = installsAutomatically }
    }

    var isAvailable: Bool { controller != nil }

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let packaged = Bundle.main.bundleURL.pathExtension == "app"
            && info["SUFeedURL"] != nil && info["SUPublicEDKey"] != nil
            && !CommandLine.arguments.contains("--snapshot")
        controller = packaged
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            : nil
        guard let updater = controller?.updater else { return }
        checksAutomatically = updater.automaticallyChecksForUpdates
        installsAutomatically = updater.automaticallyDownloadsUpdates
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.canCheck = $0 }
            .store(in: &cancellables)
    }

    func checkForUpdates() {
        // A menu bar app may be in the background; bring the update window forward.
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }
}
