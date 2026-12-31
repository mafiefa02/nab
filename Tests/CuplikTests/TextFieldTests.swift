import AppKit
import Testing
@testable import Cuplik

@MainActor struct TextFieldTests {
    @Test func undoInOneTextDoesNotReachIntoAnother() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        let content = try #require(window.contentView)
        let first = TextField("", .red), second = TextField("", .red)
        content.addSubview(first)
        first.insertText("one", replacementRange: NSRange(location: 0, length: 0))
        first.breakUndoCoalescing()
        first.removeFromSuperview()
        content.addSubview(second)
        #expect(second.undoManager?.canUndo == false)
        second.undoManager?.undo()
        #expect(first.string == "one")
    }
}
