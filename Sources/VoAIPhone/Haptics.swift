// Plays the core's cues on the phone's motor. It holds no pattern of its own, and is the only user of the motor.
import CoreHaptics
import VoAIKit

@MainActor
final class Haptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    private var gate = CueGate()
    private var later: Task<Void, Never>? // a cue waiting for the silence after speech
    private static func now() -> Int { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }

    static var supported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    func play(_ pulses: [CoreEngine.Pulse]) {
        let length = Int(pulses.reduce(0) { $0 + $1.ms + $1.pauseMs })
        guard Self.supported, !pulses.isEmpty, let wait = gate.buzz(length: length, at: Self.now()) else { return }
        later?.cancel()
        guard wait > 0 else { return start(pulses) }
        later = Task {
            try? await Task.sleep(for: .milliseconds(wait))
            if !Task.isCancelled { start(pulses) }
        }
    }

    private func start(_ pulses: [CoreEngine.Pulse]) {
        var start = 0.0
        let events = pulses.map { pulse in
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: Float(pulse.strength)),
                .init(parameterID: .hapticSharpness, value: 0.6),
            ], relativeTime: start, duration: pulse.ms / 1000)
            start += (pulse.ms + pulse.pauseMs) / 1000
            return event
        }
        do {
            if engine == nil {
                engine = try CHHapticEngine()
                engine?.isAutoShutdownEnabled = true
            }
            try engine?.start()
            player = try engine?.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player?.start(atTime: CHHapticTimeImmediate)
        } catch {
            engine = nil // a cue that fails changes nothing that is said or shown
        }
    }

    /// Waits until the microphone or the voice may start.
    func quiet() async {
        let wait = gate.soundWait(at: Self.now())
        if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
    }

    /// The voice reports here, so nothing vibrates over it.
    func speech(_ on: Bool) {
        guard on else { return gate.speechEnded(at: Self.now()) }
        stop()
        gate.speechStarted()
    }

    func stop() {
        later?.cancel()
        gate.stopped(at: Self.now())
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}
