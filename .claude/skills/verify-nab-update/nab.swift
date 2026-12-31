// Looks at and presses the menu of a running Nab through Accessibility. Used by verify-update.
import AppKit
import CryptoKit

func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &result)
    return result
}
func children(_ element: AXUIElement) -> [AXUIElement] { value(element, "AXChildren") as? [AXUIElement] ?? [] }

/// The items of the menu bar icon's menu, opened first, because macOS fills it only then.
func menu(_ pid: pid_t) -> [AXUIElement] {
    guard let bar = value(AXUIElementCreateApplication(pid), "AXExtrasMenuBar"),
          let item = children(bar as! AXUIElement).first else { return [] }
    DispatchQueue.global().async { AXUIElementPerformAction(item, kAXPressAction as CFString) }
    for _ in 0..<20 {
        usleep(50_000)
        if let items = children(item).first.map(children), !items.isEmpty { return items }
    }
    return []
}
func title(_ item: AXUIElement) -> String { value(item, "AXTitle") as? String ?? "" }
func windows(_ pid: pid_t) -> [[String: Any]] {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid }
}

let arguments = CommandLine.arguments
let pid = arguments.count > 2 ? pid_t(arguments[2]) ?? 0 : 0
switch arguments[1] {
case "trusted": exit(AXIsProcessTrusted() ? 0 : 1)
case "front": print(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)
case "menu":
    let items = menu(pid)
    print(items.map(title).filter { !$0.isEmpty }.joined(separator: "\n"))
    if let first = items.first { AXUIElementPerformAction(first, kAXCancelAction as CFString) }
    if let bar = value(AXUIElementCreateApplication(pid), "AXExtrasMenuBar"), let list = children(bar as! AXUIElement).first.map(children)?.first {
        AXUIElementPerformAction(list, kAXCancelAction as CFString)
    }
case "press":
    guard let item = menu(pid).first(where: { title($0) == arguments[3] }) else { exit(1) }
    exit(AXUIElementPerformAction(item, kAXPressAction as CFString) == .success ? 0 : 1)
case "quit": exit(NSRunningApplication(processIdentifier: pid)?.terminate() == true ? 0 : 1)
case "covered": // whether a window of ours covers the main display, as the frozen screen does
    let screen = CGDisplayBounds(CGMainDisplayID())
    let covers = windows(pid).contains {
        CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary).map { $0.contains(screen) } == true
    }
    exit(covers ? 0 : 1)
case "window":
    guard let id = windows(pid).first(where: { $0[kCGWindowLayer as String] as? Int == 0 })?[kCGWindowNumber as String] else { exit(1) }
    print(id)
case "idle": print(Int(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)))
case "newkey":
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.base64EncodedString().write(toFile: arguments[2], atomically: true, encoding: .utf8)
    print(key.publicKey.rawRepresentation.base64EncodedString())
default: exit(64)
}
