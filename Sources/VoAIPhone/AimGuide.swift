// Guides the hand by vibration before a photo (haptics D7): tilt from the motion sensor, position from the text found.
import CoreGraphics
import Vision
import VoAIKit
#if os(iOS)
import CoreMotion
#endif

@MainActor
final class AimGuide {
    private static let longest = Duration.seconds(6), steady = Duration.milliseconds(500), hint = Duration.milliseconds(2500)
    #if os(iOS)
    private let motion = CMMotionManager()
    #endif
    private var turn = 0

    /// The cue that applies now, shared with the task that repeats it.
    private final class Current { var name: String? }

    /// Ends the aiming that is running.
    func cancel() { turn += 1 }

    /// Returns when the strip has been centred for half a second, after 6 seconds, or when cancelled. `lost` runs
    /// once if no text has been found after 2.5 seconds, so the person is told what to do.
    func run(camera: Camera, every: @escaping (String) -> Double?, cue: @escaping (String) -> Void, lost: () -> Void, alive: () -> Bool) async {
        turn += 1
        let mine = turn
        startMotion()
        defer { stopMotion() }
        let current = Current()
        // Repeats apart from the looking: a frame takes longer to read than the gap between two ticks.
        let ticker = Task { @MainActor in
            let clock = ContinuousClock()
            var played: (name: String, at: ContinuousClock.Instant)?
            while !Task.isCancelled {
                if mine == turn, let name = current.name, played?.name != name || clock.now - played!.at >= .milliseconds(Int(every(name) ?? 600)) {
                    cue(name)
                    played = (name, clock.now)
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        defer { ticker.cancel() }
        let clock = ContinuousClock(), started = clock.now
        var centredSince: ContinuousClock.Instant?
        var found = false, hinted = false
        while mine == turn, alive() {
            guard clock.now - started < Self.longest else { return cue("stuck") }
            guard let frame = await camera.frames(1).first else { return }
            let box = await Task.detached { textBox(frame) }.value
            guard mine == turn, alive() else { return }
            current.name = aimCue(tilt: tilt, box: box)
            found = found || box != nil
            if !found, !hinted, clock.now - started >= Self.hint {
                hinted = true
                lost()
            }
            if current.name == "centred" {
                if let since = centredSince, clock.now - since >= Self.steady { return }
                centredSince = centredSince ?? clock.now
            } else {
                centredSince = nil
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func startMotion() {
        #if os(iOS)
        motion.startDeviceMotionUpdates()
        #endif
    }

    private func stopMotion() {
        #if os(iOS)
        motion.stopDeviceMotionUpdates()
        #endif
    }

    /// Degrees from lying flat with the camera facing down; `nil` without a sensor.
    private var tilt: Double? {
        #if os(iOS)
        motion.deviceMotion.map { acos(max(-1, min(1, -$0.gravity.z))) * 180 / .pi }
        #else
        nil
        #endif
    }
}

/// The smallest box round all the text in the picture, 0 to 1.
private func textBox(_ image: CGImage) -> CGRect? {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .fast
    request.usesLanguageCorrection = false
    guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil, let found = request.results, let first = found.first else { return nil }
    return found.dropFirst().reduce(first.boundingBox) { $0.union($1.boundingBox) }
}
