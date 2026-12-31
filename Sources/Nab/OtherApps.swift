import AppKit

/// Finds an app that reacts to the same shortcut, by the window it opens. macOS often does not report that clash.
final class OtherApps {
    nonisolated struct Window: Equatable {
        let id: CGWindowID
        let owner: pid_t
        let layer: Int
        /// Measured down from the top of the primary display.
        let frame: CGRect
    }

    nonisolated struct App: Equatable {
        let bundleID: String?
        let name: String?
    }

    /// The app that opened a window right after the last press, if any.
    private(set) var name: String?
    private var before: Set<CGWindowID> = []
    private var looks: Task<Void, Never>?
    /// A window that opens later has nothing to do with the press.
    private var isLate = false

    func shortcutPressed() {
        guard looks == nil else { return }
        (name, isLate) = (nil, false)
        before = Set(Self.onScreen().map(\.id))
        looks = Task {
            for pause in [0.3, 0.5] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled else { return }
                look()
            }
            isLate = true
        }
    }

    func captureEnded() {
        // A capture from the menu has no press, and what an earlier one found is old.
        if looks == nil { name = nil } else if !isLate { look() }
        looks?.cancel()
        looks = nil
    }

    func stop() {
        looks?.cancel()
        (name, looks) = (nil, nil)
    }

    private func look() {
        name = name ?? Self.newcomer(in: Self.onScreen(), before: before, own: getpid()) { pid in
            NSRunningApplication(processIdentifier: pid).map { App(bundleID: $0.bundleIdentifier, name: $0.localizedName) }
        }
    }

    nonisolated static func newcomer(
        in windows: [Window], before: Set<CGWindowID>, own: pid_t, app: (pid_t) -> App?
    ) -> String? {
        for window in windows where !before.contains(window.id) && window.owner != own {
            guard min(window.frame.width, window.frame.height) >= 40, let app = app(window.owner),
                  app.bundleID?.hasPrefix("com.apple.") != true, let name = app.name
            else { continue }
            return name
        }
        return nil
    }

    /// Front to back.
    static func onScreen() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[CFString: Any]] ?? []).compactMap { info in
            guard let id = info[kCGWindowNumber] as? CGWindowID,
                  let owner = info[kCGWindowOwnerPID] as? pid_t,
                  let layer = info[kCGWindowLayer] as? Int,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return Window(id: id, owner: owner, layer: layer, frame: frame)
        }
    }
}
