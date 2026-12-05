import SwiftUI
import Sparkle

/// Automatic updates through Sparkle. The feed is `appcast.xml` at the root of the repository's
/// `main` branch (`SUFeedURL` in Info.plist); each update is signed with the EdDSA key whose public
/// half is `SUPublicEDKey`. See docs/releasing.md.
///
/// The updater doesn't run in debug builds (they're all build 1, so every release looks newer)
/// or in demo mode (screenshots must not catch an update window).
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private let controller: SPUStandardUpdaterController
    @Published private(set) var canCheck = false

    private init() {
        #if DEBUG
        let start = false
        #else
        let start = !DemoMode.isOn
        #endif
        controller = SPUStandardUpdaterController(startingUpdater: start, updaterDelegate: nil, userDriverDelegate: nil)
        if start {
            controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        }
    }

    func checkForUpdates() { controller.checkForUpdates(nil) }
}

/// MacMoney ▸ Check for Updates…
struct CheckForUpdatesCommand: View {
    @ObservedObject var updater: Updater

    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheck)
    }
}
