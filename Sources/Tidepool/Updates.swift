import Sparkle
import SwiftUI

/// Set while files are being removed, so an update cannot relaunch the app in the middle.
@MainActor enum Busy {
    static var removals = 0
}

@MainActor final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    private var controller: SPUStandardUpdaterController?

    override init() {
        super.init()
        // Without a signing key in Info.plist there is nothing that could be verified, so stay off.
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    var available: Bool { controller != nil }
    func check() { controller?.checkForUpdates(nil) }
    var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }

    var automaticChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { objectWillChange.send(); controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    var automaticInstall: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set { objectWillChange.send(); controller?.updater.automaticallyDownloadsUpdates = newValue }
    }

    nonisolated func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                             untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        MainActor.assumeIsolated {
            guard Busy.removals > 0 else { return false }
            Task { @MainActor in
                while Busy.removals > 0 { try? await Task.sleep(for: .seconds(1)) }
                installHandler()
            }
            return true
        }
    }
}
