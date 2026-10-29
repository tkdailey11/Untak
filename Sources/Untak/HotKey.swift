import Carbon.HIToolbox

/// Global ⌃⌥Space hotkey via Carbon; needs no accessibility permission.
@MainActor
enum HotKey {
    private static var handler: (() -> Void)?

    static func register(_ action: @escaping () -> Void) {
        handler = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.handler?() } }
            return noErr
        }, 1, &spec, nil, nil)
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: OSType(0x554E544B), id: 1),
                            GetApplicationEventTarget(), 0, &ref)
    }
}
