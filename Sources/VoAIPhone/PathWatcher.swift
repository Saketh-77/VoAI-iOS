// The path camera (obstacle-alerts, phase 1): on the path screen only, it looks when asked or when the user stops
// after walking, sends the sharpest photo to the server's Cloud Vision check, places what it finds and passes the
// hazards to the core. It decides nothing about what to say: that is VoAI-core.
import CoreGraphics
import Foundation
import Network
import VoAIKit
#if canImport(CoreMotion) && os(iOS)
import CoreMotion
#endif

@MainActor
final class PathWatcher {
    struct Needs {
        let camera: Camera
        let server: ServerClient
        let engine: () -> CoreEngine?
        let cameraReady: () -> Bool
        let cloudOn: () -> Bool // the user's cloud help setting
        let keepTorch: () -> Bool // the torch was asked for at start, so it is left on
        let log: ([String: Any]) -> Void
    }

    private static let photoGap: Duration = .milliseconds(1500) // Cloud rhythm
    private static let replyWait = 2.5 // seconds: a later reply is out of date
    private static let wakeGap = 10.0 // seconds between two looks woken by stopping
    private static let dim = 45.0, dark = 30.0, covered = 8.0 // mean brightness, 0 to 255

    private let needs: Needs
    private var on = false
    private var window: Task<Void, Never>?
    private var windowNumber = 0
    private var why = "look"
    private var torchLit = false
    private var lastWake = -Double.infinity
    private var gravity: (x: Double, y: Double, z: Double)?
    private var steps = StepWatch()
    private var online = true
    private var monitor: NWPathMonitor?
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
        if !on {
            on = true
            startSensing()
        }
        if mode == "look" { look("look") }
        return true
    }

    /// Everything off at once: leaving the path screen, the background, a call.
    func stop() {
        guard on || window != nil else { return }
        on = false
        window?.cancel()
        window = nil
        stopSensing()
        lightOff()
    }

    // MARK: - when to look

    private func look(_ reason: String) {
        window?.cancel()
        why = reason
        tracks = PathTracks()
        windowNumber += 1
        let number = windowNumber
        window = Task { [weak self] in
            await self?.run()
            if self?.windowNumber == number { self?.window = nil } // not a newer look's
        }
    }

    private func moved(at time: Double, acceleration: Double) {
        guard on, steps.sample(at: time, acceleration: acceleration), window == nil, time - lastWake >= Self.wakeGap else { return }
        lastWake = time
        look("walk")
    }

    private func startSensing() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.online = up }
        }
        monitor.start(queue: DispatchQueue(label: "voai.path.network"))
        self.monitor = monitor
        #if canImport(CoreMotion) && os(iOS)
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 50
        motion.startDeviceMotionUpdates(to: OperationQueue()) { [weak self] sample, _ in
            guard let sample else { return }
            let g = sample.gravity, a = sample.userAcceleration
            let time = sample.timestamp, push = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            Task { @MainActor in
                self?.gravity = (g.x, g.y, g.z)
                self?.moved(at: time, acceleration: push)
            }
        }
        #endif
    }

    private func stopSensing() {
        monitor?.cancel()
        monitor = nil
        #if canImport(CoreMotion) && os(iOS)
        motion.stopDeviceMotionUpdates()
        #endif
        gravity = nil
        steps = StepWatch()
    }

    // MARK: - one look

    private var pose: PathPose {
        // Without motion data (a simulator) the phone is taken as held level.
        guard let g = gravity else { return PathPose(pitchDown: 0, upright: true) }
        return PathPose(gravityX: g.x, y: g.y, z: g.z)
    }

    private func run() async {
        let clock = ContinuousClock(), start = clock.now
        func seconds() -> Double { Double((clock.now - start) / .milliseconds(1)) / 1000 }
        var window = PathWindow(at: 0)
        var problem: String? // why nothing was looked at yet: 'pose' or 'pocket'
        var late = false, inTime = false
        var lastPhoto: ContinuousClock.Instant?

        while !Task.isCancelled {
            if window.over(at: seconds()) {
                let reason = window.looked ? "done" : late && !inTime ? "slow_network" : problem ?? "pose"
                return end(reason)
            }
            guard pose.upright else {
                problem = "pose"
                send([], limits: .init(pose: true))
                try? await Task.sleep(for: .milliseconds(400))
                continue
            }
            if let lastPhoto, clock.now - lastPhoto < Self.photoGap {
                try? await Task.sleep(for: Self.photoGap - (clock.now - lastPhoto))
                continue
            }
            let frames = await needs.camera.frames(3)
            guard !Task.isCancelled else { return }
            guard let photo = await Task.detached(operation: { frames.max { sharpness($0) < sharpness($1) } }).value else {
                try? await Task.sleep(for: .milliseconds(300))
                continue
            }
            let brightness = await Task.detached { level(photo) }.value
            if brightness < Self.covered {
                problem = "pocket"
                send([], limits: .init(pocket: true))
                try? await Task.sleep(for: .milliseconds(400))
                continue
            }
            if brightness < Self.dim, !torchLit {
                torchLit = true // and kept on until the look ends: no flicker (Torch in the dark)
                needs.camera.setTorch(true)
                try? await Task.sleep(for: .milliseconds(400))
                continue
            }
            guard needs.cloudOn() else { return end("cloud_off") }
            guard online else { return end("offline") }
            let held = pose // the tilt the photo was taken with
            let aspect = Double(photo.width) / Double(max(1, photo.height))
            let fov = await needs.camera.verticalFieldOfView()
            guard let picture = await Task.detached(operation: { jpeg(photo, maxWidth: 640, quality: 0.75) }).value else { continue }
            lastPhoto = clock.now
            let sent = clock.now
            let objects: [PathObject]
            do {
                objects = try await needs.server.path(jpeg: picture)
            } catch let error as ServerError {
                guard !Task.isCancelled else { return }
                switch error {
                case .reported(let code):
                    let reason = ["off": "key_not_set", "key_not_set": "key_not_set", "rate_limited": "rate_limited"][code] ?? "down"
                    return end(reason)
                case .notSetUp, .refused: return end("key_not_set")
                case .unavailable:
                    guard online else { return end("offline") }
                    late = true // no answer within 2.5 seconds
                    continue
                }
            } catch {
                continue
            }
            guard !Task.isCancelled else { return }
            let took = Double((clock.now - sent) / .milliseconds(1)) / 1000
            needs.log(["stage": "path", "durationMs": Int(took * 1000), "detail": ["objects": objects.count]])
            if took > Self.replyWait {
                late = true
                continue
            }
            inTime = true
            let found = tracks.number(PathGeometry.hazards(objects, pose: held, verticalFOV: fov, aspect: aspect))
            window.photo(at: seconds(), hazards: found.count)
            send(found, limits: brightness < Self.dark && torchLit ? .init(dark: true) : nil)
        }
    }

    private func end(_ reason: String) {
        lightOff()
        struct End: Encodable { let why, reason: String }
        if let data = try? JSONEncoder().encode(End(why: why, reason: reason)) { needs.engine()?.pathEnd(data) }
    }

    private struct Limits: Encodable {
        var pose: Bool?
        var pocket: Bool?
        var dark: Bool?
    }

    private func send(_ hazards: [PathHazard], limits: Limits?) {
        struct Frame: Encodable {
            let t: Int
            let why: String
            let hazards: [PathHazard]
            let source = "cloud"
            let limits: Limits?
        }
        // The core's clock (HostPorts.now), so its timing rules line up.
        let now = Int(DispatchTime.now().uptimeNanoseconds / 1_000_000)
        if let data = try? JSONEncoder().encode(Frame(t: now, why: why, hazards: hazards, limits: limits)) { needs.engine()?.pathFrame(data) }
    }

    private func lightOff() {
        guard torchLit else { return }
        torchLit = false
        if !needs.keepTorch() { needs.camera.setTorch(false) }
    }
}
