import AppKit
import Sparkle

/// Finds and downloads new versions by itself, and installs them while nobody uses Nab.
final class Updater: NSObject, SPUUpdaterDelegate, NSMenuItemValidation {
    enum Track { case stable, nightly, off }
    enum Cause { case away, asked }

    struct Update {
        let version: String
        /// Quits Nab, replaces it and opens it again. After a refused quit, it can be called again.
        let install: () -> Void
    }

    private enum State {
        case nothing
        case ready(Update)
        case restarting(Update, Cause)
    }

    private var state = State.nothing {
        didSet {
            waiting?.cancel()
            waiting = if case .ready = state { waitUntilAway() } else { nil }
            onChange()
        }
    }
    private var waiting: Task<Void, Never>?
    let version: String
    private let isInUse: () -> Bool
    private let onChange: () -> Void
    private lazy var sparkle = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil
    )

    /// Nil in a development build, whose `info` names no feed. `isInUse` returns whether a restart would disturb the user.
    init?(info: [String: Any], isInUse: @escaping () -> Bool, onChange: @escaping () -> Void) {
        guard info["SUFeedURL"] != nil, let version = info["CFBundleShortVersionString"] as? String else { return nil }
        self.version = version
        self.isInUse = isInUse
        self.onChange = onChange
    }

    func start() { sparkle.startUpdater() }

    /// Sparkle remembers whether it looks for updates. Only the choice between the two kinds is ours.
    var track: Track {
        get {
            guard sparkle.updater.automaticallyChecksForUpdates else { return .off }
            return isNightly ? .nightly : .stable
        }
        set {
            sparkle.updater.automaticallyChecksForUpdates = newValue != .off
            // Off keeps the kind, because Sparkle looks at once when the channels change.
            guard newValue != .off else { return }
            isNightly = newValue == .nightly
            sparkle.updater.automaticallyDownloadsUpdates = true
            if !sparkle.updater.sessionInProgress { sparkle.updater.checkForUpdatesInBackground() }
        }
    }

    private var isNightly: Bool {
        get { UserDefaults.standard.bool(forKey: "nightly") }
        set { UserDefaults.standard.set(newValue, forKey: "nightly") }
    }

    /// The downloaded update, until it is installed.
    var update: Update? {
        switch state {
        case .nothing: nil
        case .ready(let update), .restarting(let update, _): update
        }
    }

    // MARK: Restart

    private func waitUntilAway() -> Task<Void, Never> {
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled, let self else { return }
                if Self.isUserAway, !isInUse() { restart(.away) }
            }
        }
    }

    private static var isUserAway: Bool {
        guard let anyEvent = CGEventType(rawValue: ~0) else { return false } // kCGAnyInputEventType
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent) >= 300
    }

    func restart(_ cause: Cause) {
        guard let update else { return }
        state = .restarting(update, cause)
        update.install()
    }

    /// Ask again right before the reply to a quit. Sparkle asks for that quit from another process,
    /// so by then the user may be back.
    static func mayQuit(isCapturing: Bool, updater: Updater?) -> Bool {
        guard isCapturing || updater?.isUnwelcome == true else { return true }
        updater?.quitRefused()
        return false
    }

    private var isUnwelcome: Bool {
        if case .restarting(_, .away) = state { isInUse() } else { false }
    }

    private func quitRefused() {
        if case .restarting(let update, _) = state { state = .ready(update) }
    }

    // MARK: Menu

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Check for Updates…", action: #selector(checkOrRestart), keyEquivalent: "")
        item.target = self
        return item
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.title = update == nil ? "Check for Updates…" : "Restart to Update"
        return update != nil || sparkle.updater.canCheckForUpdates
    }

    @objc private func checkOrRestart() {
        if update == nil { sparkle.checkForUpdates(nil) } else { restart(.asked) }
    }

    // MARK: Sparkle

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        isNightly ? ["nightly"] : []
    }

    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock install: @escaping () -> Void
    ) -> Bool {
        state = .ready(Update(version: item.displayVersionString, install: install))
        return true
    }

    /// While an update is ready its cycle stays open, so this only comes after Sparkle gave that update up.
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if update != nil { state = .nothing }
    }
}
