import AppKit
import CoreAudio
import Foundation
import os

/// The app whose sound we want.
nonisolated struct TappedApp: Equatable {
    let bundleID: String
    let pid: pid_t?

    /// Browsers play sound from a helper process, for example com.google.Chrome.helper.
    func owns(_ process: AudioHardwareProcess) -> Bool {
        if let pid, pid == (try? process.pid) { return true }
        guard let id = (try? process.bundleID)?.lowercased() else { return false }
        let appID = bundleID.lowercased()
        if id == appID || id.hasPrefix(appID + ".helper") { return true }
        // Safari and every app that shows web pages play sound from a helper with this same name.
        guard id == "com.apple.webkit.gpu", let helper = try? process.pid else { return false }
        // Not knowing whose it is means not listening. The waveform then makes up its movement.
        return ResponsibleApp.bundleID(of: helper)?.lowercased() == appID
    }
}

/// Finds the app a helper process works for. macOS starts such helpers itself, so their parent doesn't say.
private nonisolated enum ResponsibleApp {
    private typealias Lookup = @convention(c) (pid_t) -> pid_t
    /// Not a public function, so it is looked up by name and may be missing one day.
    private static let lookup: Lookup? = {
        let everyLibrary = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(everyLibrary, "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: Lookup.self) }
    }()

    static func bundleID(of helper: pid_t) -> String? {
        guard let pid = lookup?(helper), pid > 0 else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }
}

/// Owns the Core Audio objects that copy one app's sound to a `SpectrumAnalyzer`.
///
/// Core Audio calls can hang for seconds, so they all run on `queue`, never on the main thread.
/// `@unchecked Sendable` is safe because every changing property is used only on that queue.
/// The queue runs work in order, so a stop can never overtake the start before it.
nonisolated final class ProcessTap: @unchecked Sendable {
    enum State {
        /// The app has not played any sound yet.
        case waiting
        case listening(SpectrumAnalyzer)
        case failed(String)
    }

    private let queue = DispatchQueue(label: "Pocket.ProcessTap", qos: .userInitiated)
    private let system = AudioHardwareSystem.shared

    private var app: TappedApp?
    private var report: (@MainActor @Sendable (State) -> Void)?
    /// The Core Audio processes we last tried to tap. `nil` means we have not tried yet.
    private var processIDs: Set<AudioObjectID>?
    private var tap: AudioHardwareTap?
    private var device: AudioHardwareAggregateDevice?
    private var callbackID: AudioDeviceIOProcID?
    private var analyzer: SpectrumAnalyzer?

    // Kept in properties because Core Audio needs the very same block again to remove a listener.
    private var onProcessesChanged: AudioObjectPropertyListenerBlock?
    private var onOutputChanged: AudioObjectPropertyListenerBlock?
    private var onWake: NSObjectProtocol?

    func follow(_ app: TappedApp, report: @escaping @MainActor @Sendable (State) -> Void) {
        queue.async { [self] in
            if self.app == nil { addListeners() }
            if self.app?.bundleID != app.bundleID { processIDs = nil }
            self.app = app
            self.report = report
            refresh()
        }
    }

    func stop() {
        queue.async { [self] in
            guard app != nil else { return }
            removeListeners()
            tearDown()
            app = nil
            report = nil
            processIDs = nil
        }
    }

    // MARK: - Everything below runs on `queue`

    /// Rebuilds the tap if the app's processes changed: it launched, quit, or gained a helper.
    /// Remembering failed attempts too means a failure is not retried in a loop.
    private func refresh() {
        guard let app else { return }
        let processes = ((try? system.processes) ?? []).filter(app.owns)
        let newIDs = Set(processes.map(\.id))
        guard newIDs != processIDs else { return }
        processIDs = newIDs
        rebuild()
    }

    private func rebuild() {
        tearDown()
        guard let processIDs, !processIDs.isEmpty else { return send(.waiting) }
        do {
            send(.listening(try startListening(to: Array(processIDs))))
        } catch {
            tearDown()
            Logger().error("Audio tap failed: \(error)")
            send(.failed("Pocket could not listen to the music. Check that it is allowed in System "
                + "Settings, Privacy & Security, Screen & System Audio Recording."))
        }
    }

    /// Runs after a change of output or a wake from sleep, either of which can stop the sound.
    /// Our device is not tied to the speakers, so it normally survives a change of output.
    /// Rebuilding every time made AirPods grab the sound back, so only do it if sound stopped.
    private func rebuildIfStalled() {
        guard let analyzer else { return }
        let countBefore = analyzer.callbacksReceived
        queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.analyzer === analyzer,
                  analyzer.callbacksReceived == countBefore else { return }
            self.rebuild()
        }
    }

    private func startListening(to processIDs: [AudioObjectID]) throws -> SpectrumAnalyzer {
        let description = CATapDescription(monoMixdownOfProcesses: processIDs)
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard let tap = try system.makeProcessTap(description: description) else {
            throw AudioHardwareError(kAudioHardwareUnspecifiedError)
        }
        self.tap = tap

        // A tap can only be read through a device, so make a hidden one that holds just the tap.
        guard let device = try system.makeAggregateDevice(description: [
            kAudioAggregateDeviceNameKey: "Pocket Waveform",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]) else {
            throw AudioHardwareError(kAudioHardwareUnspecifiedError)
        }
        self.device = device

        let sampleRate = (try? device.nominalSampleRate) ?? 0
        let analyzer = SpectrumAnalyzer(sampleRate: sampleRate > 0 ? sampleRate : 48_000)
        // This closure runs on the realtime thread, so it touches the analyzer and nothing else.
        let status = AudioDeviceCreateIOProcIDWithBlock(&callbackID, device.id, nil) { _, input, _, _, _ in
            analyzer.process(input)
        }
        guard status == noErr else { throw AudioHardwareError(status) }
        try device.start(IOProcID: callbackID)
        self.analyzer = analyzer
        return analyzer
    }

    /// Undoes `startListening` in reverse order. Also cleans up a start that failed halfway.
    private func tearDown() {
        if let device {
            if let callbackID {
                try? device.stop(IOProcID: callbackID)
                AudioDeviceDestroyIOProcID(device.id, callbackID)
            }
            try? system.destroyAggregateDevice(device)
        }
        if let tap { try? system.destroyProcessTap(tap) }
        callbackID = nil
        device = nil
        tap = nil
        analyzer = nil
    }

    private func send(_ state: State) {
        guard let report else { return }
        DispatchQueue.main.async { report(state) }
    }

    private func addListeners() {
        onProcessesChanged = listen(to: kAudioHardwarePropertyProcessObjectList) { $0.refresh() }
        onOutputChanged = listen(to: kAudioHardwarePropertyDefaultOutputDevice) { $0.rebuildIfStalled() }
        onWake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            queue.async { self.rebuildIfStalled() }
        }
    }

    private func listen(
        to property: AudioObjectPropertySelector, then act: @escaping (ProcessTap) -> Void
    ) -> AudioObjectPropertyListenerBlock {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            if let self { act(self) }
        }
        var address = PropertyAddress(property)
        AudioObjectAddPropertyListenerBlock(system.id, &address, queue, block)
        return block
    }

    private func removeListeners() {
        remove(onProcessesChanged, from: kAudioHardwarePropertyProcessObjectList)
        remove(onOutputChanged, from: kAudioHardwarePropertyDefaultOutputDevice)
        onProcessesChanged = nil
        onOutputChanged = nil
        if let onWake { NSWorkspace.shared.notificationCenter.removeObserver(onWake) }
        onWake = nil
    }

    private func remove(_ block: AudioObjectPropertyListenerBlock?, from property: AudioObjectPropertySelector) {
        guard let block else { return }
        var address = PropertyAddress(property)
        AudioObjectRemovePropertyListenerBlock(system.id, &address, queue, block)
    }
}
