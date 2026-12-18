import AppKit
import Sparkle

/// Updates through Sparkle, for the signed app people download, and only for that.
///
/// Sparkle is on only when the app's Info.plist names a feed (`SUFeedURL`) and the key updates are signed
/// with (`SUPublicEDKey`): `scripts/bundle.sh` writes both from the environment when a release is built
/// (docs/RELEASING.md). A build from source has neither, so it starts no updater, makes no connection and
/// shows no "Check for Updates…". Nor does a run in a throwaway home (`JUGGLE_HOME`: the end-to-end tests).
///
/// When on, Sparkle asks the user once (its own standard question) whether to check by itself; until they
/// say yes it checks only when asked from the menu.
final class Updates: NSObject, SPUStandardUserDriverDelegate {
    /// The one updater, when updates are on (see `start`).
    private(set) static var shared: Updates?

    private var controller: SPUStandardUpdaterController?

    /// Whether this copy of Juggle may update itself: a feed and a key in its Info.plist, and a real home.
    static func available(info: [String: Any]?, environment: [String: String]) -> Bool {
        func filled(_ key: String) -> Bool {
            !((info?[key] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        }
        let isolated = !(environment["JUGGLE_HOME"] ?? "").isEmpty
        return filled("SUFeedURL") && filled("SUPublicEDKey") && !isolated
    }

    /// Starts the updater if this copy may update itself (see `available`). Call once, at launch.
    static func start() {
        guard shared == nil,
              available(info: Bundle.main.infoDictionary, environment: ProcessInfo.processInfo.environment) else { return }
        let updates = Updates()
        updates.controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil,
                                                          userDriverDelegate: updates)
        shared = updates
    }

    /// From "Check for Updates…" in either menu.
    func checkForUpdates() {
        // Juggle has no Dock icon: bring it forward so Sparkle's window shows in front.
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        controller?.checkForUpdates(nil)
    }

    // MARK: - SPUStandardUserDriverDelegate

    /// Juggle runs in the background with no Dock icon, so Sparkle asks its apps to say how a found update is
    /// shown. Sparkle's own way is the calm one here: its window, behind what you are doing, never in your face.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        true
    }
}
