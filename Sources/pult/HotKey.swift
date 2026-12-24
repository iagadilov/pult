import AppKit
import Carbon.HIToolbox

/// Глобальная горячая клавиша через Carbon. Работает без доступа к «Универсальному доступу».
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private static var action: (() -> Void)?

    /// По умолчанию Alt+Shift+S.
    init(keyCode: UInt32 = UInt32(kVK_ANSI_S), modifiers: UInt32 = UInt32(optionKey | shiftKey), action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                DispatchQueue.main.async { HotKey.action?() }
                return noErr
            },
            1, &spec, nil, &handlerRef
        )
        let id = EventHotKeyID(signature: OSType(0x5055_4C54), id: 1) // 'PULT'
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    var isRegistered: Bool { hotKeyRef != nil }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
