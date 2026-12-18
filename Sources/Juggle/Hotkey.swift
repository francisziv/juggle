import Carbon.HIToolbox

/// A system-wide keyboard shortcut. Uses the Carbon hot key API, which needs no permission.
///
/// Every shortcut has its own id, and one handler for them all calls the action of the shortcut that was
/// pressed (a handler per shortcut would hear every shortcut's presses, and run its action for each).
final class Hotkey {
    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32
    private let action: () -> Void

    /// The shortcuts registered so far, by id. Only touched on the main thread.
    private static var registered: [UInt32: Hotkey] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    private static let signature = OSType(0x4A47474C) // "JGGL"

    /// `keyCode` is a virtual key (e.g. kVK_ANSI_J); `modifiers` are Carbon flags (e.g. controlKey | optionKey).
    init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        id = Self.nextID
        Self.nextID += 1
        self.action = action
        Self.installHandler()
        Self.registered[id] = self

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            NSLog("Juggle: could not register a keyboard shortcut (another app may be using it)")
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        Self.registered[id] = nil
    }

    /// One handler for all of Juggle's shortcuts: it reads which one was pressed from the event.
    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, _ in
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard status == noErr, pressed.signature == Hotkey.signature, let hotkey = Hotkey.registered[pressed.id] else {
                return OSStatus(eventNotHandledErr)
            }
            hotkey.action()
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec, nil, nil)
    }
}
