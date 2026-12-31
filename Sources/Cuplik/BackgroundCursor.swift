import CoreGraphics
import Darwin

/// macOS ignores cursor changes from an app that is not active, and Cuplik never
/// is while selecting. AppKit has no public way around that, so this asks the
/// window server directly. If the call ever goes away, only the crosshair is lost.
enum BackgroundCursor {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    static func allow() {
        let process = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(process, "CGSMainConnectionID"),
              let setProperty = dlsym(process, "CGSSetConnectionProperty")
        else { return }
        let id = unsafeBitCast(connection, to: MainConnection.self)()
        _ = unsafeBitCast(setProperty, to: SetProperty.self)(
            id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue
        )
    }
}
