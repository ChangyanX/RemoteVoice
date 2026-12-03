import AVFoundation
import CoreAudio
import Foundation

/// Plays 16 kHz mono PCM into a loopback audio device so that it appears as a microphone.
/// Phase 1 borrows SayAll's loopback driver (UID `MiRemoteV2ch_UID`); phase 2 ships our own.
final class VirtualMicOutput {
    let deviceUID: String
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private(set) var isRunning = false
    private(set) var lastError: String?
    private let startQueue = DispatchQueue(label: "RemoteVoice.virtualMic.start")
    private var starting = false
    private var everStarted = false   // a start succeeded once (the device and driver respond)

    /// Start without blocking the caller: a hung audio driver can make Core Audio calls wait forever,
    /// which must not freeze the app (buttons and touch keep working). Reports a hint after 6 s.
    func startInBackground(onChange: @escaping () -> Void) {
        guard !isRunning, !starting else { return }
        starting = true
        lastError = L("启动中…")
        startQueue.async { [weak self] in
            guard let self else { return }
            _ = self.start()
            DispatchQueue.main.async { self.starting = false; onChange() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.starting else { return }
            self.lastError = L("虚拟麦克风无响应：请重启音频服务（sudo launchctl kickstart -k system/com.apple.audio.coreaudiod）")
            Log.info("virtual mic: Core Audio not responding while selecting \(self.deviceUID)")
            onChange()
        }
    }

    init(deviceUID: String) {
        self.deviceUID = deviceUID
        engine.attach(player)
        // AVAudioEngine stops by itself when the audio hardware changes (a Bluetooth device or the iPhone
        // microphone coming or going, a Core Audio restart). Without a restart the voice goes nowhere.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: nil) { [weak self] _ in
            self?.restart(reason: "audio configuration changed")
        }
        // When the system's default output changes (AirPods connect or disconnect) the engine can quietly
        // follow it, so the voice plays on the speakers instead of the virtual mic.
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, startQueue) { [weak self] _, _ in
            guard let self, self.isRunning else { return }
            self.repairIfNeeded()
        }
    }

    /// The device the engine is actually playing to (0 if unknown).
    private var currentOutputDevice: AudioDeviceID {
        guard let unit = engine.outputNode.audioUnit else { return 0 }
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &size)
        return device
    }

    /// Restart if the engine stopped or is no longer playing into the virtual mic. Call on `startQueue`.
    private func repairIfNeeded() {
        let want = Self.deviceID(forUID: deviceUID)
        let current = currentOutputDevice
        guard !engine.isRunning || want == nil || current != want else { return }
        Log.info("virtual mic: output is device \(current), engine running=\(engine.isRunning); reconnecting to \(deviceUID)")
        player.stop()
        engine.stop()
        isRunning = false
        if !start() { Log.info("virtual mic: reconnect failed: \(lastError ?? "?")") }
    }

    /// Make sure the voice goes into the virtual mic (blocks briefly if it has to reconnect). Called when
    /// push-to-talk starts.
    func ensureRoute() {
        guard !starting else { return }
        startQueue.sync { if self.everStarted { self.repairIfNeeded() } }
    }

    /// Re-select the virtual mic and start the engine again (off the caller's thread).
    func restart(reason: String) {
        startQueue.async { [weak self] in
            guard let self else { return }
            Log.info("virtual mic: \(reason), restarting")
            self.player.stop()
            self.engine.stop()
            self.isRunning = false
            if !self.start() { Log.info("virtual mic: restart failed: \(self.lastError ?? "?")") }
        }
    }

    static func deviceID(forUID uid: String) -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var cfUID = uid as CFString
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafePointer(to: &cfUID) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                       UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return status == noErr && id != 0 ? id : nil
    }

    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        guard var device = Self.deviceID(forUID: deviceUID) else {
            lastError = L("找不到虚拟麦克风 \(deviceUID)")
            Log.info("virtual mic: device \(deviceUID) not found")
            return false
        }
        let status = AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioOutputUnitProperty_CurrentDevice,
                                          kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            lastError = L("无法切换到虚拟麦克风（\(status)）")
            return false
        }
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            player.play()
            isRunning = true
            everStarted = true
            lastError = nil
            Log.info("virtual mic: output → \(deviceUID) (device \(device))")
            return true
        } catch {
            lastError = L("音频引擎启动失败：\(error.localizedDescription)")
            Log.info("virtual mic: engine start failed \(error)")
            return false
        }
    }

    func play(_ samples: ArraySlice<Int16>) {
        if isRunning && !engine.isRunning {      // stopped behind our back and no notification arrived
            isRunning = false
            restart(reason: "engine found stopped")
            return
        }
        guard isRunning, !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let dst = buffer.floatChannelData![0]
        for (i, sample) in samples.enumerated() { dst[i] = Float(sample) / 32768 }
        player.scheduleBuffer(buffer, completionHandler: nil)
    }
}
