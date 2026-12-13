// The path camera (obstacle-alerts): while the path screen is shown it reads the camera live, finds what stands in
// the walking path with the on-phone detector, and passes each frame's hazards to the core. No frame leaves the
// phone. It decides nothing about what to say: that is VoAI-core.
import CoreGraphics
import Foundation
import VoAIKit
#if canImport(CoreMotion) && os(iOS)
import CoreMotion
#endif

@MainActor
final class PathWatcher {
    struct Needs {
        let camera: Camera
        let engine: () -> CoreEngine?
        let cameraReady: () -> Bool
        let keepTorch: () -> Bool // the torch was asked for at start, so it is left on
        let heldWrong: (Bool) -> Void // for the screen's "hold the phone upright" card
        let log: ([String: Any]) -> Void
    }

    private static let frameGap: Duration = .milliseconds(150) // about 5 looks a second
    private static let lightCheck = 1.0 // seconds between brightness checks
    private static let dim = 45.0, dark = 30.0, covered = 8.0 // mean brightness, 0 to 255

    private let needs: Needs
    private var task: Task<Void, Never>?
    private var asked: (window: PathWindow, began: Double)? // a "what's ahead?" still waiting for its answer
    private var torchLit = false
    private var gravity: (x: Double, y: Double, z: Double)?
    private var tracks = PathTracks()
    #if canImport(CoreMotion) && os(iOS)
    private let motion = CMMotionManager()
    #endif

    init(_ needs: Needs) { self.needs = needs }

    /// The core's `watchPath`. False when the camera cannot be used.
    func watch(_ mode: String) -> Bool {
        if mode == "walk_off" {
            stop()
            return true
        }
        guard needs.cameraReady() else { return false }
        if mode == "look" { asked = (PathWindow(at: 0), Self.now()) }
        if task == nil {
            startSensing()
            tracks = PathTracks()
            task = Task { [weak self] in await self?.run() }
        }
        return true
    }

    /// Everything off at once: leaving the path screen or the background.
    func stop() {
        guard task != nil else { return }
        task?.cancel()
        task = nil
        asked = nil
        stopSensing()
        lightOff()
        needs.heldWrong(false)
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func startSensing() {
        #if canImport(CoreMotion) && os(iOS)
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: OperationQueue()) { [weak self] sample, _ in
            guard let g = sample?.gravity else { return }
            Task { @MainActor in self?.gravity = (g.x, g.y, g.z) }
        }
        #endif
    }

    private func stopSensing() {
        #if canImport(CoreMotion) && os(iOS)
        motion.stopDeviceMotionUpdates()
        #endif
        gravity = nil
    }

    private var pose: PathPose {
        // Without motion data (a simulator) the phone is taken as held level.
        guard let g = gravity else { return PathPose(pitchDown: 0, upright: true) }
        return PathPose(gravityX: g.x, y: g.y, z: g.z)
    }

    private func run() async {
        guard await PathDetector.shared.ready() else {
            if !Task.isCancelled { end("no_model", why: "look") }
            return
        }
        // Loading the model takes seconds the first time: a look that is waiting starts counting from now.
        if asked != nil { asked = (PathWindow(at: 0), Self.now()) }
        var hot = false
        var lit = -Double.infinity, brightness = 128.0
        var logged = Self.now(), spent = 0.0, frames = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.frameGap)
            guard !Task.isCancelled else { return }
            let time = Self.now()
            if [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) {
                if !hot { end("hot", why: "walk") } // said once, until it has cooled
                hot = true
                try? await Task.sleep(for: .seconds(10))
                continue
            }
            hot = false
            guard pose.upright else {
                needs.heldWrong(true)
                send([], limits: .init(pose: true))
                closeAsked(found: 0, at: time, reason: "pose")
                try? await Task.sleep(for: .milliseconds(250))
                continue
            }
            needs.heldWrong(false)
            if time - lit >= Self.lightCheck, let frame = await needs.camera.frames(1).first {
                lit = time
                brightness = await Task.detached { level(frame) }.value
                if brightness < Self.dim, !torchLit, brightness >= Self.covered {
                    torchLit = true // kept on while the path is watched: no flicker
                    needs.camera.setTorch(true)
                }
            }
            guard !Task.isCancelled else { return }
            if brightness < Self.covered {
                send([], limits: .init(pocket: true))
                closeAsked(found: 0, at: time, reason: "pocket")
                lit = -.infinity
                try? await Task.sleep(for: .milliseconds(400))
                continue
            }
            let held = pose // the tilt the frame was taken with
            let fov = await needs.camera.verticalFieldOfView()
            guard let pixels = await needs.camera.pixels() else { continue }
            let seen = await PathDetector.shared.look(in: pixels)
            guard !Task.isCancelled else { return }
            let done = Self.now()
            let surfaces = seen.scene.map { PathGeometry.surfaces($0, stairsNamed: seen.stairs, pose: held, verticalFOV: fov, aspect: pixels.aspect) }
            let found = tracks.number(PathGeometry.hazards(seen.objects, surfaces: surfaces ?? [], pose: held, verticalFOV: fov, aspect: pixels.aspect), at: done)
            send(found, limits: brightness < Self.dark && torchLit ? .init(dark: true) : nil)
            closeAsked(found: found.count, at: done, reason: "done")
            // For the server's log: how fast the phone looks. No picture, only numbers.
            spent += done - time
            frames += 1
            if done - logged >= 10 {
                needs.log(["stage": "path", "durationMs": Int(spent / Double(frames) * 1000), "detail": ["frames": frames]])
                (logged, spent, frames) = (done, 0, 0)
            }
        }
    }

    /// A "what's ahead?" is answered by the sentences for what is seen; when nothing was, the core says so.
    private func closeAsked(found: Int, at time: Double, reason: String) {
        guard var look = asked else { return }
        let age = time - look.began
        if reason == "done" { look.window.photo(at: age, hazards: found) }
        asked = look
        guard look.window.over(at: age) else { return }
        asked = nil
        if reason == "done" { end("done", why: "look") } // held wrong or in a pocket has been said already
    }

    private struct Limits: Encodable {
        var pose: Bool?
        var pocket: Bool?
        var dark: Bool?
    }

    private func end(_ reason: String, why: String) {
        struct End: Encodable { let why, reason: String }
        if let data = try? JSONEncoder().encode(End(why: why, reason: reason)) { needs.engine()?.pathEnd(data) }
    }

    private func send(_ hazards: [PathHazard], limits: Limits?) {
        struct Frame: Encodable {
            let t: Int
            let why: String
            let hazards: [PathHazard]
            let source = "device" // counted by the core after two of three frames
            let limits: Limits?
        }
        // The core's clock (HostPorts.now), so its timing rules line up.
        let now = Int(DispatchTime.now().uptimeNanoseconds / 1_000_000)
        let why = asked == nil ? "walk" : "look"
        if let data = try? JSONEncoder().encode(Frame(t: now, why: why, hazards: hazards, limits: limits)) { needs.engine()?.pathFrame(data) }
    }

    private func lightOff() {
        guard torchLit else { return }
        torchLit = false
        if !needs.keepTorch() { needs.camera.setTorch(false) }
    }
}
