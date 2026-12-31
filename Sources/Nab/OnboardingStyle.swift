import AppKit

/// How onboarding looks, moves and reads. Nothing else in it holds a colour, size, duration or text.
enum OnboardingStyle {
    // MARK: Colour

    static let background = Brand.paper
    static let text = Brand.ink
    static let quietText = Brand.quietInk
    static let line = NSColor.separatorColor
    static let key = NSColor.controlColor
    static let pressedKey = Brand.accent
    static let pressedKeyText = Brand.onAccent
    static let mainButton = Brand.accent
    static let mainButtonText = Brand.onAccent
    static let pictureShadow = NSColor.shadowColor

    // MARK: Type

    static let titleFont = Brand.title
    static let bodyFont = Brand.body
    static let strongFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let keyFont = NSFont.systemFont(ofSize: 15, weight: .medium)
    static let buttonFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let lineSpacing: CGFloat = 2

    // MARK: Size

    static let width: CGFloat = 340
    static let insets = NSEdgeInsets(top: 44, left: 26, bottom: 24, right: 26)
    static let afterTitle: CGFloat = 8
    static let afterText: CGFloat = 16
    static let aroundNote: CGFloat = 11
    static let rowHeight: CGFloat = 46
    static let buttonHeight: CGFloat = 28
    static let buttonPadding: CGFloat = 14
    static let betweenButtons: CGFloat = 8
    static let keyColumn: CGFloat = 124
    static let keySide: CGFloat = 30
    static let keyPadding: CGFloat = 8
    static let keyGap: CGFloat = 5
    static let keyRadius: CGFloat = 7
    static let keyDepth: CGFloat = 2
    /// The copied picture is made to fit this.
    static let picture = CGSize(width: 200, height: 136)
    static let pictureTilt: CGFloat = 3 * .pi / 180
    static let pictureMargin: CGFloat = 20
    static let pictureShadowRadius: CGFloat = 12
    static let pictureShadowOpacity: Float = 0.3
    static let pictureOutlineOpacity: Float = 0.5
    static let gapToSettings: CGFloat = 12

    // MARK: Motion

    static let easeOut = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
    static let easeInOut = CAMediaTimingFunction(controlPoints: 0.77, 0, 0.175, 1)
    static let fadeOut = 0.12
    static let fadeIn = 0.25
    static let rise: CGFloat = 6
    static let windowMove = 0.4
    static let keyTravel = 0.12
    static let firstKey = 0.5
    static let betweenKeys = 0.14
    /// After the last one is down.
    static let keysHeld = 0.2
    static let pictureSettle = 0.7

    // MARK: Text

    static let windowTitle = "Getting Started"
    static let allow = "Allow Screen Recording"
    static let openSettings = "Open System Settings"
    static let chooseKeys = "Choose Different Keys"
    static let proceed = "Continue"
    static let done = "Done"
    static let launchAtLogin = "Launch at login"
    static let pictureLabel = "The screenshot you copied"
    static let freeze = "First freeze the screen"
    static let click = "Click"
    static let pick = "Then pick this card"
    static let copy = "Then copy the screenshot"
    static let note = "Optional marks: 1 text, 2 arrow, 3 box, 4 blur.\nNo mouse? Tab picks the next window."

    static func title(_ step: Onboarding.Step, _ shortcut: Shortcut) -> String {
        switch step {
        case .welcome: "Take a screenshot of anything on your screen"
        case .waiting: "Turn on Nab in the list"
        case .confirm: "macOS may ask once more"
        case .card: "Capture this card"
        case .taken: "\(shortcut.label) is taken"
        case .clash(let app): "“\(app)” opened too"
        case .copied: "Copied"
        }
    }

    static func body(_ step: Onboarding.Step, _ shortcut: Shortcut, isInMenuBar: Bool, listsKeys: Bool) -> String? {
        switch step {
        case .welcome: "macOS calls this screen recording, and asks you to allow it for every screenshot app. Nab saves your screenshots only on this Mac."
        case .waiting: "It’s under Screen & System Audio Recording. If Nab isn’t there, click + to add it. If macOS offers to quit Nab, you can continue here either way."
        case .confirm: "If macOS says Nab wants to bypass its window picker, choose Allow. Nab has its own picker."
        case .card: nil
        case .taken: "Another app uses it. Turn it off there, or choose different keys for Nab."
        case .clash: "It also uses \(shortcut.label). Turn it off there, or choose different keys for Nab."
        case .copied:
            (listsKeys ? "Paste it with ⌘V, or keep it as a list of Nab’s keys." : "Paste it with ⌘V.")
                + (isInMenuBar ? " Your screenshots and settings are in Nab’s menu bar icon." : " To see your screenshots, open Nab again.")
        }
    }
}
