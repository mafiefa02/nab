import Carbon.HIToolbox

/// A system-wide shortcut. Carbon is used because it needs no permission and
/// keeps the key press from reaching the app in front.
final class HotKey {
    private static var lastID: UInt32 = 0

    private let id: UInt32
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init?(keyCode: Int, modifiers: Int = 0, action: @escaping () -> Void) {
        Self.lastID += 1
        id = Self.lastID
        self.action = action

        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                return MainActor.assumeIsolated {
                    Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().handle(event)
                }
            },
            1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard installed == noErr else { return nil }

        // Exclusive, because otherwise macOS never reports a clash. It still only
        // reports one with an app that asked for the same. With any other app,
        // this succeeds and both apps react.
        let registered = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x4E41_4220, id: id),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKey
        )
        guard registered == noErr else { return nil }
    }

    isolated deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var pressed = EventHotKeyID()
        GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed
        )
        guard pressed.id == id else { return OSStatus(eventNotHandledErr) }
        action()
        return noErr
    }
}
