import CoreAudio
import Foundation

/// Small typed wrapper around the CoreAudio property calls this app needs.
struct AudioProperty {
    var object: AudioObjectID
    var address: AudioObjectPropertyAddress

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        self.object = object
        address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                             mElement: kAudioObjectPropertyElementMain)
    }

    static func system(_ selector: AudioObjectPropertySelector) -> AudioProperty {
        AudioProperty(AudioObjectID(kAudioObjectSystemObject), selector)
    }

    func uint32() -> UInt32? {
        var address = address, value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    func set(_ value: UInt32) -> Bool {
        var address = address, value = value
        return AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    func float() -> Float? {
        var address = address, value: Float = 0, size = UInt32(MemoryLayout<Float>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    func set(_ value: Float) -> Bool {
        var address = address, value = value
        return AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &value) == noErr
    }

    /// Whether it can be changed at all. The sound of a television often cannot.
    var isSettable: Bool {
        var address = address, answer: DarwinBoolean = false
        return AudioObjectIsPropertySettable(object, &address, &answer) == noErr && answer.boolValue
    }

    func string() -> String? {
        var address = address, value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    func objects() -> [AudioObjectID] {
        var address = address, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    /// The handler runs on the main queue. Listeners live as long as the app or the object.
    func listen(_ handler: @escaping @MainActor () -> Void) {
        var address = address
        AudioObjectAddPropertyListenerBlock(object, &address, .main) { _, _ in
            MainActor.assumeIsolated { handler() }
        }
    }
}
