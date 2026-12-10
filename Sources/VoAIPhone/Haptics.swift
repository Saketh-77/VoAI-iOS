// Plays the core's cues on the phone's motor. It holds no pattern of its own.
import CoreHaptics
import VoAIKit

@MainActor
final class Haptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    static var supported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    func play(_ pulses: [CoreEngine.Pulse]) {
        guard Self.supported, !pulses.isEmpty else { return }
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

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}
