import AppKit

/// Whether Nab may record the screen. macOS gives a running app its first answer forever,
/// so when that is no, or proved wrong, a new process is asked.
enum ScreenAccess {
    static let checkArgument = "--check-screen-access"

    private static var isLearned = false
    private static var isFirstAnswerWrong = false

    /// Costs nothing when true.
    private static var isKnown: Bool {
        isLearned || (!isFirstAnswerWrong && CGPreflightScreenCaptureAccess())
    }

    static func check() async -> Bool {
        if isKnown { return true }
        guard await askNewProcess() else { return false }
        isLearned = true
        return true
    }

    /// For when macOS refused a capture although the answer was yes.
    static func forget() {
        isLearned = false
        isFirstAnswerWrong = true
    }

    /// macOS shows its own alert, but only the first time.
    static func request() { CGRequestScreenCaptureAccess() }

    static func openSettings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        )
    }

    private static func askNewProcess() async -> Bool {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [checkArgument]
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
    }
}
