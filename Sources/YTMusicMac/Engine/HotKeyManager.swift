import Carbon.HIToolbox
import Foundation

enum GlobalHotKeyAction: UInt32 {
    case playPause = 1
    case nextTrack = 2
    case previousTrack = 3
    case toggleLyrics = 4
    case toggleMiniPlayer = 5
    case toggleMainWindow = 6
    case toggleLyricsLock = 7
}

@MainActor
final class HotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private let onAction: (GlobalHotKeyAction) -> Void

    private static weak var sharedInstance: HotKeyManager?

    init(onAction: @escaping (GlobalHotKeyAction) -> Void) {
        self.onAction = onAction
        HotKeyManager.sharedInstance = self
    }

    func setEnabled(_ enabled: Bool) {
        unregisterAll()
        if enabled {
            registerDefaultHotKeys()
        }
    }

    private func registerDefaultHotKeys() {
        installEventHandlerIfNeeded()

        let modifiers: UInt32 = UInt32(cmdKey | optionKey)

        // ⌥⌘P: Play/Pause
        register(id: .playPause, keyCode: UInt32(kVK_ANSI_P), modifiers: modifiers)
        // ⌥⌘→: Next Track
        register(id: .nextTrack, keyCode: UInt32(kVK_RightArrow), modifiers: modifiers)
        // ⌥⌘←: Previous Track
        register(id: .previousTrack, keyCode: UInt32(kVK_LeftArrow), modifiers: modifiers)
        // ⌥⌘L: Toggle Desktop Lyrics
        register(id: .toggleLyrics, keyCode: UInt32(kVK_ANSI_L), modifiers: modifiers)
        // ⌥⌘K: Lock / Unlock Desktop Lyrics Click-Through
        register(id: .toggleLyricsLock, keyCode: UInt32(kVK_ANSI_K), modifiers: modifiers)
        // ⌥⌘M: Toggle Mini Player
        register(id: .toggleMiniPlayer, keyCode: UInt32(kVK_ANSI_M), modifiers: modifiers)
        // ⌥⌘Y: Show / Hide Main Window
        register(id: .toggleMainWindow, keyCode: UInt32(kVK_ANSI_Y), modifiers: modifiers)
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr, let action = GlobalHotKeyAction(rawValue: hotKeyID.id) {
                DispatchQueue.main.async {
                    HotKeyManager.sharedInstance?.onAction(action)
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }

    private func register(id: GlobalHotKeyAction, keyCode: UInt32, modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x59544D43), id: id.rawValue) // 'YTMC'
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs.append(ref)
        }
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    deinit {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}
