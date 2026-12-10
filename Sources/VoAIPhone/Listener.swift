// The microphone: 16 kHz sound, in pieces of about 100 ms, for the speech stream.
import AVFoundation

@MainActor
final class Listener {
    private let engine = AVAudioEngine()
    private(set) var listening = false

    /// The sound system: playing and recording together, cues allowed while recording.
    static func prepareAudio() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try? session.setActive(true)
        #endif
    }

    static func output() -> [String: Any] {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        return ["volume": Int(session.outputVolume * 100), "output": session.currentRoute.outputs.map(\.portType.rawValue).joined(separator: ",")]
        #else
        return [:]
        #endif
    }

    /// False when the person has refused the microphone.
    static func allowed() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// `audio` gets each piece, off the main thread.
    func start(audio: @escaping @Sendable (Data) -> Void) -> Bool {
        stop()
        let input = engine.inputNode
        try? input.setVoiceProcessingEnabled(true) // cancels the app's own voice
        // It also turns other sound down, and the replies are other sound to it.
        input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        let from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0,
              let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: from, to: to) else { return false }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(from.sampleRate / 10), format: from) { buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / from.sampleRate) + 16
            guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: capacity) else { return }
            var given = false
            converter.convert(to: out, error: nil) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return buffer
            }
            guard out.frameLength > 0, let samples = out.int16ChannelData else { return }
            audio(Data(bytes: samples[0], count: Int(out.frameLength) * 2))
        }
        engine.prepare()
        guard (try? engine.start()) != nil else {
            input.removeTap(onBus: 0)
            return false
        }
        listening = true
        return true
    }

    func stop() {
        guard listening else { return }
        listening = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}
