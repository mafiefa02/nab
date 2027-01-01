import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

setvbuf(stdout, nil, _IONBF, 0)

func processes(named name: String) -> [pid_t] {
    var pids = [pid_t](repeating: 0, count: 8192)
    let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
    return pids.prefix(max(0, count)).filter { pid in
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, 256)
        return String(cString: buffer).lowercased() == name
    }
}

func shortcutIsFree() -> Bool {
    var reference: EventHotKeyRef?
    let status = RegisterEventHotKey(
        UInt32(kVK_ANSI_X), UInt32(cmdKey | shiftKey), EventHotKeyID(signature: 0x5646_5259, id: 1),
        GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference
    )
    if let reference { UnregisterEventHotKey(reference) }
    return status == noErr
}

/// Reasons not to run. Changes nothing.
func problems() -> [String] {
    var found: [String] = []
    for pid in processes(named: "nab") { found.append("another Nab is running (pid \(pid)). Quit it first.") }
    for pid in processes(named: "vorssaint") {
        found.append("Vorssaint is running (pid \(pid)) and also uses ⇧⌘X. macOS cannot always report that clash. Quit it first.")
    }
    if !shortcutIsFree() { found.append("⇧⌘X is already taken by another app.") }
    if !CGPreflightScreenCaptureAccess() { found.append("this terminal has no Screen Recording permission.") }
    if !CGPreflightPostEventAccess() || !AXIsProcessTrusted() { found.append("this terminal has no Accessibility permission.") }
    if let owner = systemAlert() { found.append(alertText(owner)) }
    if NSScreen.screens.count != 1 { found.append("\(NSScreen.screens.count) displays are connected. The scenarios are written for one.") }
    if W < 1280 || H < 800 { found.append("the display is \(Int(W))x\(Int(H)) pt. The scenarios need 1280x800.") }
    return found
}

func doctor() -> Bool {
    let found = problems()
    for problem in found { print("REFUSED:", problem) }
    if found.isEmpty { print("ready: \(Int(W))x\(Int(H)) pt at \(Int(S))x, ⇧⌘X free, permissions granted") }
    return found.isEmpty
}

var pointerBefore = CGPoint.zero
var appBefore: NSRunningApplication?
var keepAlive: [Any] = []

private var alertWatch: Timer?

func finish(_ code: Int32) -> Never {
    alertWatch?.invalidate() // stopApp runs the run loop, which could end up here again
    releaseInput()
    stopApp()
    coverWindow.orderOut(nil)
    floorWindow.orderOut(nil)
    var code = code
    if FileManager.default.fileExists(atPath: backupFile.path) {
        do {
            try Snapshot.restore(from: backupFile)
            print("clipboard restored")
        } catch {
            print("FAIL clipboard:", error)
            code = 1
        }
    }
    CGWarpMouseCursorPosition(pointerBefore)
    appBefore?.activate()
    try? FileManager.default.removeItem(at: state.appendingPathComponent("harness.pid"))
    exit(code)
}

func waitForQuiet() throws {
    let anything = CGEventType(rawValue: ~0)!
    guard waitUntil(120, { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anything) > 2 }) != nil else {
        throw Abort("the Mac was in use for two minutes. Try again when it is idle.")
    }
}

func run(_ names: [String]) async {
    let chosen = names.isEmpty ? publicScenarios : names
    guard chosen.allSatisfy({ scenarios[$0] != nil }) else { print("unknown scenario. Known:", publicScenarios.joined(separator: " ")); exit(64) }
    let found = problems()
    guard found.isEmpty else { found.forEach { print("REFUSED:", $0) }; exit(2) }

    pointerBefore = pointer()
    appBefore = NSWorkspace.shared.frontmostApplication
    for number in [SIGINT, SIGTERM, SIGHUP] {
        signal(number, SIG_IGN)
        let handler = DispatchSource.makeSignalSource(signal: number, queue: .main)
        handler.setEventHandler { print("interrupted"); finish(130) }
        handler.resume()
        keepAlive.append(handler)
    }
    try? "\(getpid())".write(to: state.appendingPathComponent("harness.pid"), atomically: true, encoding: .utf8)

    alertWatch = Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { stopOnSystemAlert() } }
    RunLoop.main.add(alertWatch!, forMode: .common)

    do {
        try waitForQuiet()
        try Snapshot.current().save(to: backupFile)
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.finishLaunching()
        for name in chosen {
            try waitForQuiet()
            print("== \(name)")
            let start = Date(), scenario = scenarios[name]!
            leakedKeys = 0
            floorWindow.orderFrontRegardless()
            if scenario.covered { coverWindow.orderFrontRegardless() } else { coverWindow.orderOut(nil) }
            (scenario.covered ? coverWindow : floorWindow).makeKey()
            NSApp.activate(ignoringOtherApps: true)
            guard waitUntil(2, { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }) != nil else {
                throw Abort("could not bring the test window to the front")
            }
            pump(0.3)
            let watchdog = DispatchSource.makeTimerSource(queue: .main)
            watchdog.schedule(deadline: .now() + 60)
            watchdog.setEventHandler { print("FAIL \(name) took over 60 s"); finish(1) }
            watchdog.resume()
            if scenario.launches { try launchApp() }
            try await scenario.body()
            check(app?.isRunning == true, "Nab is still running")
            check(leakedKeys == 0, "no key reached the app in front (\(leakedKeys))")
            check(NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid(), "the app in front never changed")
            stopApp()
            watchdog.cancel()
            print(String(format: "   %.1f s", Date().timeIntervalSince(start)))
        }
    } catch {
        print("ABORTED:", error)
        finish(1)
    }
    print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    finish(failures == 0 ? 0 : 1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
func start() async throws {
    switch arguments.first {
    case "doctor": exit(doctor() ? 0 : 2)
    case "run": await run(Array(arguments.dropFirst()))
    case "save": try Snapshot.current().save(to: URL(fileURLWithPath: arguments[1]))
    case "restore": try Snapshot.restore(from: URL(fileURLWithPath: arguments[1]))
    case "fill": try Snapshot.sample().put()
    case "digest": print(try Snapshot.current().digest)
    case "describe":
        for (index, item) in try Snapshot.current().items.enumerated() {
            print("  item \(index + 1):", item.map { "\($0.type) (\($0.data.count) bytes)" }.joined(separator: ", "))
        }
    case "icon": try saveIcon(of: arguments[1], to: URL(fileURLWithPath: arguments[2]))
    case "hog": // See failedCopy. Pauses our Nab again and again and clears the clipboard in each pause.
        let pid = pid_t(arguments[1])!
        while getppid() != 1 {
            kill(pid, SIGSTOP)
            pasteboard.clearContents()
            kill(pid, SIGCONT)
            usleep(50)
        }
        kill(pid, SIGCONT)
    default: exit(64)
    }
}

Task {
    do {
        try await start()
        exit(0)
    } catch {
        print("FAILED:", error)
        exit(1)
    }
}
// AppKit can stop the run loop. With `await` up here, Swift would then end the run without a word, as if all had passed.
while true { RunLoop.main.run() }
