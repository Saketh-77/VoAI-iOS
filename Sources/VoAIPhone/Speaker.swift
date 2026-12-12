// Speaks the core's words unchanged: the server's voice, and the phone's own when that fails.
import AVFoundation
import VoAIKit

@MainActor
final class Speaker: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private let synthesiser = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var finished: CheckedContinuation<SpeechResult, Never>?
    private var turn = 0
    private var beep: AVAudioPlayer?
    /// What the microphone could be hearing from the speaker right now.
    private(set) var audible = ""
    private(set) var speaking = false

    private let haptics: Haptics
    private var sounding = false

    init(haptics: Haptics) {
        self.haptics = haptics
        super.init()
        synthesiser.delegate = self
    }

    func say(_ text: String, language: String, rate: Double, server: ServerClient?, started: @escaping @Sendable () -> Void) async -> SpeechResult {
        stop()
        turn += 1
        let mine = turn
        speaking = true
        let audio = try? await server?.speech(text, language: language, pace: rate)
        guard mine == turn else { return .cancelled }
        await haptics.quiet()
        guard mine == turn else { return .cancelled }
        sound(true)
        let result: SpeechResult = await withCheckedContinuation { done in
            finished = done
            audible = text
            if let audio, let player = try? AVAudioPlayer(data: audio), player.play() {
                self.player = player
                player.delegate = self
            } else {
                let utterance = AVSpeechUtterance(string: text)
                utterance.voice = AVSpeechSynthesisVoice(language: language == "od" ? "or-IN" : "\(language)-IN")
                utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
                // With no voice for this language the phone would read it in the wrong one: say it was not spoken.
                guard utterance.voice != nil else { return finish(.unspoken) }
                synthesiser.speak(utterance)
            }
            started()
        }
        if mine == turn {
            sound(false)
            speaking = false
            // The tail of a reply can still be reaching the microphone for a moment.
            Task { try? await Task.sleep(for: .seconds(2.5)); if mine == turn { audible = "" } }
        }
        return result
    }

    /// A soft tone, so a few seconds of reading do not feel like a freeze (the web app's `readingTone`).
    func tone() {
        beep = beep ?? (try? AVAudioPlayer(data: Self.toneSound()))
        beep?.play()
    }

    /// 0.12 s of 660 Hz as a WAV file.
    private static func toneSound() -> Data {
        let rate = 16000, count = rate * 12 / 100
        var wav = Data()
        func put(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        wav.append(contentsOf: "RIFF".utf8); put(UInt32(36 + count * 2)); wav.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        wav.append(contentsOf: "data".utf8); put(UInt32(count * 2))
        for i in 0..<count { put(Int16(sin(2 * .pi * 660 * Double(i) / Double(rate)) * 0.04 * 32767)) }
        return wav
    }

    func stop() {
        turn += 1
        speaking = false
        sound(false)
        player?.stop()
        player = nil
        synthesiser.stopSpeaking(at: .immediate)
        finish(.cancelled)
    }

    private func sound(_ on: Bool) {
        guard on != sounding else { return }
        sounding = on
        haptics.speech(on)
    }

    private func finish(_ result: SpeechResult) {
        finished?.resume(returning: result)
        finished = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let ended = ObjectIdentifier(player)
        Task { @MainActor in if self.player.map(ObjectIdentifier.init) == ended { self.finish(.end) } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish(.end) }
    }
}
