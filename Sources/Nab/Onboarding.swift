/// The steps from the first launch to the first copied picture.
nonisolated struct Onboarding: Hashable {
    /// Saved, so that onboarding continues where it stopped when macOS quits Nab for the permission.
    enum Progress: String { case new, asked, done }

    enum Step: Hashable {
        case welcome, waiting, confirm, card, taken
        case clash(app: String)
        case copied
    }

    enum Event: Hashable {
        case opened(access: Bool)
        case asked, accessGranted, accessRefused
        case continued
        case shortcutTaken, shortcutFree
        /// The user chose other keys, and they are ours.
        case keysChanged
        case captureEnded(alsoOpened: String?)
        case copied(alsoOpened: String?)
        case closed
    }

    private(set) var step = Step.welcome
    private(set) var progress: Progress
    private(set) var hasPicture = false

    init(progress: Progress) { self.progress = progress }

    mutating func handle(_ event: Event) {
        switch (event, step) {
        case (.opened(let access), _):
            hasPicture = false
            step = switch (access, progress) {
            case (true, .asked): .confirm
            case (true, _): .card
            case (false, .asked): .waiting
            case (false, _): .welcome
            }
        case (.asked, .welcome), (.asked, .waiting):
            step = .waiting
            progress = .asked
        case (.accessGranted, .welcome), (.accessGranted, .waiting): step = .confirm
        case (.accessRefused, .waiting): break
        case (.accessRefused, _):
            // All steps come again, so a picture from before must not end them early.
            hasPicture = false
            step = .welcome
        case (.continued, .confirm): step = .card
        case (.continued, .clash): step = hasPicture ? .copied : .card
        case (.shortcutTaken, .card): step = .taken
        case (.shortcutFree, .taken): step = .card
        case (.keysChanged, .taken), (.keysChanged, .clash): step = hasPicture ? .copied : .card
        case (.captureEnded(let name), .card), (.captureEnded(let name), .clash):
            step = name.map(Step.clash) ?? .card
        case (.copied(let name), _):
            hasPicture = true
            progress = .done
            step = name.map(Step.clash) ?? .copied
        case (.closed, _): progress = .done
        case (.asked, _), (.accessGranted, _), (.continued, _), (.shortcutTaken, _), (.shortcutFree, _), (.keysChanged, _),
             (.captureEnded, _): break
        }
    }
}
