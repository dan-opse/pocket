import AudioToolbox
import CoreAudio
import Foundation

/// The volume of whatever the Mac is playing through: speakers, headphones or a display.
/// Core Audio tells it about changes made elsewhere, such as the volume keys, so it never has to poll.
@Observable
final class OutputVolume {
    /// From 0 to 1, or nil when this output has no volume that the Mac can change.
    private(set) var level: Double?
    private(set) var isMuted = false

    /// Nothing can be heard, either because of mute or because the volume is at zero.
    var isSilent: Bool { isMuted || level == 0 }

    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var listeners: [Listener] = []
    /// What to go back to when unmuting from zero, for each output. Shared, as each opening of the notch makes a new OutputVolume.
    private static var lastAudibleLevels: [AudioObjectID: Double] = [:]

    // MARK: Listening

    func start() {
        guard listeners.isEmpty else { return }
        listen(to: .defaultOutput, of: AudioObjectID(kAudioObjectSystemObject)) { $0.restart() }
        device = AudioProperty.defaultOutput.read(from: AudioObjectID(kAudioObjectSystemObject)) ?? device
        listen(to: .volume, of: device) { $0.refresh() }
        listen(to: .mute, of: device) { $0.refresh() }
        refresh()
    }

    func stop() {
        listeners.forEach { $0.remove() }
        listeners = []
    }

    /// A new output device needs new listeners.
    private func restart() {
        stop()
        start()
    }

    private func refresh() {
        let volume: Float32? = AudioProperty.volume.isSettable(on: device) ? AudioProperty.volume.read(from: device) : nil
        level = volume.map(Double.init)
        isMuted = AudioProperty.mute.read(from: device) == 1
    }

    private func listen<Value>(
        to property: AudioProperty<Value>, of object: AudioObjectID, then act: @escaping (OutputVolume) -> Void
    ) {
        guard property.exists(on: object) else { return }
        listeners.append(Listener(object: object, address: property.address) { [weak self] in
            if let self { act(self) }
        })
    }

    // MARK: Changing

    func setLevel(_ newLevel: Double) {
        guard level != nil else { return }
        if isMuted { setMuted(false) }
        AudioProperty.volume.write(Float32(newLevel), to: device)
        level = newLevel
    }

    func toggleMute() {
        guard let level else { return }
        if isSilent {
            if isMuted { setMuted(false) }
            if level == 0 { setLevel(Self.lastAudibleLevels[device] ?? 0.25) }
        } else {
            Self.lastAudibleLevels[device] = level
            // Some outputs have no mute switch. Zero volume does the same job.
            if AudioProperty.mute.isSettable(on: device) { setMuted(true) } else { setLevel(0) }
        }
    }

    private func setMuted(_ muted: Bool) {
        AudioProperty.mute.write(muted ? 1 : 0, to: device)
        isMuted = muted
    }
}

/// One Core Audio setting, with the C calls for reading and writing it kept in one place.
private struct AudioProperty<Value: ExpressibleByIntegerLiteral & BitwiseCopyable> {
    let address: AudioObjectPropertyAddress

    init(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) {
        address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func exists(on object: AudioObjectID) -> Bool {
        var address = address
        return AudioObjectHasProperty(object, &address)
    }

    func isSettable(on object: AudioObjectID) -> Bool {
        var address = address
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(object, &address, &settable) == noErr && settable.boolValue
    }

    func read(from object: AudioObjectID) -> Value? {
        var address = address
        var value: Value = 0
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    func write(_ value: Value, to object: AudioObjectID) {
        var address = address
        var value = value
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }
}

private extension AudioProperty where Value == AudioObjectID {
    static var defaultOutput: Self { Self(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal) }
    static var mute: Self { Self(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput) }
}

private extension AudioProperty where Value == Float32 {
    /// The same volume as in Control Center. It also covers outputs with one volume per channel.
    static var volume: Self { Self(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput) }
}

/// Remembers a Core Audio listener, because removing one needs exactly what was used to add it.
private struct Listener {
    let object: AudioObjectID
    let address: AudioObjectPropertyAddress
    let block: AudioObjectPropertyListenerBlock

    init(object: AudioObjectID, address: AudioObjectPropertyAddress, onChange: @escaping () -> Void) {
        self.object = object
        self.address = address
        block = { _, _ in MainActor.assumeIsolated { onChange() } }
        var address = address
        AudioObjectAddPropertyListenerBlock(object, &address, .main, block)
    }

    func remove() {
        var address = address
        AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
    }
}
