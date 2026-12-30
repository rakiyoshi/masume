import AppKit
import Carbon.HIToolbox
import ZoneCore

/// Control + Option + arrow keys
final class HotKeys {
    private let action: (Direction) -> Void
    private var refs: [EventHotKeyRef] = []
    private static let keys: [(code: Int, direction: Direction)] = [
        (kVK_LeftArrow, .left), (kVK_RightArrow, .right), (kVK_UpArrow, .up), (kVK_DownArrow, .down),
    ]

    init(action: @escaping (Direction) -> Void) { self.action = action }

    /// Returns false if any key could not be registered
    func register() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let error = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                          EventParamType(typeEventHotKeyID), nil,
                                          MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard error == noErr else { return error }
            Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().fire(Int(id.id))
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        guard status == noErr else { return false }

        for (i, key) in Self.keys.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x4D41_534D /* MASM */, id: UInt32(i))
            let error = RegisterEventHotKey(UInt32(key.code), UInt32(controlKey | optionKey), id,
                                            GetApplicationEventTarget(), 0, &ref)
            if error == noErr, let ref { refs.append(ref) }
        }
        return refs.count == Self.keys.count
    }

    private func fire(_ index: Int) {
        guard Self.keys.indices.contains(index) else { return }
        action(Self.keys[index].direction)
    }
}
