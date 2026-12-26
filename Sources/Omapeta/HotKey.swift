import Carbon.HIToolbox

/// どのアプリが前面でも効くショートカット（⌃⌥V）。アクセシビリティの許可は要らない。
final class HotKey {
    private let action: () -> Void
    private var reference: EventHotKeyRef?

    init?(action: @escaping () -> Void) {
        self.action = action

        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue().action()
            return noErr
        }, 1, &pressed, context, nil)

        let id = EventHotKeyID(signature: OSType(0x4F4D_5054), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey), id,
                                         GetApplicationEventTarget(), 0, &reference)
        if status != noErr { return nil }
    }
}
