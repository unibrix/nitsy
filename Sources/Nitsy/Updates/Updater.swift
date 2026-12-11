import AppKit
import Sparkle

/// In-app updates through Sparkle. It reads the update feed named by `SUFeedURL` in Info.plist
/// (https://nitsy.app/appcast.xml) and installs only updates signed with the EdDSA key in `SUPublicEDKey` and with
/// the same Developer ID as the running app, so the Accessibility permission carries over. Sparkle asks on the second
/// launch whether to check automatically; Settings › Advanced changes the answer.
///
/// Off when Info.plist lacks either key: `swift run`, debug bundles (scripts/build-app.sh drops the feed from them).
@MainActor
final class Updater: NSObject, ObservableObject {
    static let shared = Updater()

    /// A version that a scheduled check found while Nitsy was in the background. Nitsy has no Dock icon, so instead
    /// of an update window popping up at a random moment, the menu shows a row for it until the user looks at it.
    @Published private(set) var pendingVersion: String?
    /// Sparkle's setting, mirrored so the Settings toggle redraws.
    @Published var checksAutomatically = false {
        didSet {
            guard let updater = controller?.updater, updater.automaticallyChecksForUpdates != checksAutomatically else { return }
            updater.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    private var controller: SPUStandardUpdaterController?
    private var previewAvailable = false

    /// Whether this build can update itself.
    var isAvailable: Bool { controller != nil || previewAvailable }

    static var isConfigured: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = info["SUFeedURL"] as? String ?? ""
        let key = info["SUPublicEDKey"] as? String ?? ""
        return Bundle.main.bundleURL.pathExtension == "app" && !feed.isEmpty && !key.isEmpty
    }

    func start() {
        guard controller == nil, Self.isConfigured else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        self.controller = controller
        refresh()
    }

    /// Picks up an answer given in Sparkle's own "check automatically?" prompt.
    func refresh() {
        guard let updater = controller?.updater else { return }
        if checksAutomatically != updater.automaticallyChecksForUpdates {
            checksAutomatically = updater.automaticallyChecksForUpdates
        }
    }

    /// Checks now, or shows the update a background check already found.
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    var diagnosticLines: [String] {
        guard let updater = controller?.updater else { return ["updates: off in this build"] }
        let last = updater.lastUpdateCheckDate.map { "\($0)" } ?? "never"
        return ["updates: automatic \(updater.automaticallyChecksForUpdates), last check \(last), pending \(pendingVersion ?? "none")"]
    }

    #if DEBUG
    static func preview(pendingVersion: String? = nil) -> Updater {
        let updater = Updater()
        updater.previewAvailable = true
        updater.pendingVersion = pendingVersion
        updater.checksAutomatically = true
        return updater
    }
    #endif
}

/// Gentle reminders, Sparkle's mode for apps without a Dock icon: a scheduled check that finds an update shows it
/// right away only near launch; otherwise the menu row above takes over until the user opens the update.
extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate && !state.userInitiated {
            pendingVersion = update.displayVersionString
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        pendingVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        pendingVersion = nil
    }
}
