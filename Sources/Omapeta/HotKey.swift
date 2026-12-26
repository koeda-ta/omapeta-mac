import Carbon.HIToolbox

/// どのアプリが前面でも効くショートカット。アクセシビリティの許可は要らない。
final class HotKey {
    private static let signature = OSType(0x4F4D_5054)

    private let id: UInt32
    private let action: () -> Void
    private var reference: EventHotKeyRef?

    /// modifiers は Carbon の cmdKey など。id は、ショートカットごとに変える。
    init?(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.id = id
        self.action = action

        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue().handle(event)
        }, 1, &pressed, context, nil)

        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &reference)
        if status != noErr { return nil }
    }

    /// すべてのショートカットの知らせが届くので、自分のものだけを受ける。
    private func handle(_ event: EventRef?) -> OSStatus {
        var pressed = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                          MemoryLayout<EventHotKeyID>.size, nil, &pressed)
        guard pressed.signature == Self.signature, pressed.id == id else { return OSStatus(eventNotHandledErr) }
        action()
        return noErr
    }
}
