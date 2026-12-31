import AppKit

// See ScreenAccess.
if CommandLine.arguments.contains(ScreenAccess.checkArgument) {
    exit(CGPreflightScreenCaptureAccess() ? 0 : 1)
}

BackgroundCursor.allow()
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
