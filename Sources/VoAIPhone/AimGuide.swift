// Guides the hand by vibration before a photo (haptics D7): tilt from the motion sensor, position from the text found.
import CoreGraphics
import Vision
import VoAIKit
#if os(iOS)
import CoreMotion
#endif

@MainActor
final class AimGuide {
    private static let longest = Duration.seconds(6), steady = Duration.milliseconds(500), cutWait = Duration.seconds(3), hint = Duration.milliseconds(2500), between = Duration.milliseconds(1500)
    #if os(iOS)
    private let motion = CMMotionManager()
    #endif
    private var turn = 0

    /// The cue that applies now, shared with the task that repeats it.
    private final class Current { var name: String? }

    /// Ends the aiming that is running.
    func cancel() { turn += 1 }

    /// Returns when the strip has been centred for half a second, after 6 seconds, or when cancelled. `lost` runs
    /// once if no text has been found after 2.5 seconds, so the person is told what to do. `say` gets the core's
    /// direction lines (haptics D8); a far strip is zoomed into first. The caller sets the zoom back after the photo.
    /// `arrow` gets the way the medicine should move, for the arrow on the camera window, and `nil` when it is right.
    /// A strip still cut off by the window's edge 3 seconds after being asked is taken as it is (haptics D9).
    func run(camera: Camera, every: @escaping (String) -> Double?, cue: @escaping (String) -> Void, lost: () -> Void,
             say: @escaping (String) -> Void, arrow: @escaping (String?) -> Void = { _ in }, alive: () -> Bool) async {
        defer { arrow(nil) }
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
        var zoomed = false, spoken: String?, spokenAt: ContinuousClock.Instant?, steadySaid = false
        var cutSince: ContinuousClock.Instant?
        while mine == turn, alive() {
            guard clock.now - started < Self.longest else { return cue("stuck") }
            guard let frame = await camera.frames(1).first else { return }
            let box = await Task.detached { textBox(frame) }.value
            guard mine == turn, alive() else { return }
            current.name = aimCue(tilt: tilt, box: box)
            if let box, current.name != "tilted" {
                let cut = aimCut(box: box)
                // Part of the strip is outside the window: bring it in before anything else. Not fixed after asking:
                // the photo is taken and the reading says what it saw, as before.
                if cut != nil, let since = cutSince, clock.now - since >= Self.cutWait { return }
                cutSince = cut == nil ? nil : (cutSince ?? clock.now)
                let direction = cut ?? aimDirection(box: box)
                arrow(direction)
                if direction == "closer", !zoomed {
                    // A far strip: zoom in before asking for it to be brought closer. The next frame is the zoomed one.
                    zoomed = true
                    camera.setZoom(0.4 / max(box.width, box.height, 0.05))
                    try? await Task.sleep(for: .milliseconds(200))
                    continue
                }
                if let direction, direction != spoken, spokenAt.map({ clock.now - $0 >= Self.between }) ?? true {
                    say("aim.\(direction)")
                    spoken = direction
                    spokenAt = clock.now
                } else if direction == nil, spoken != nil, !steadySaid {
                    steadySaid = true // only after a direction, so the person knows they found it
                    say("aim.steady")
                }
            }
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
