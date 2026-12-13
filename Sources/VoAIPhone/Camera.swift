// The rear camera: a live preview, a few frames when a reading is asked for, and the torch.
import AVFoundation
import CoreImage

public final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    public let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "voai.camera")
    private let context = CIContext()
    // Touched only on `queue`.
    private var latest: CVPixelBuffer?
    private var latestAt = 0.0
    private var device: AVCaptureDevice?

    /// False when the person has refused the camera, or there is none.
    public func start() async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        return await withCheckedContinuation { done in queue.async { done.resume(returning: self.open()) } }
    }

    private func open() -> Bool {
        if device == nil {
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return false }
            session.beginConfiguration()
            session.sessionPreset = .hd1920x1080 // small stamped dates need the pixels
            session.addInput(input)
            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.setSampleBufferDelegate(self, queue: queue)
            if session.canAddOutput(output) { session.addOutput(output) }
            #if os(iOS)
            // The app is held upright, so frames are turned to match.
            if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            #endif
            session.commitConfiguration()
            device = camera
        }
        if !session.isRunning { session.startRunning() }
        return true
    }

    public func stop() {
        queue.async {
            self.session.stopRunning()
            self.latest = nil
        }
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        latest = CMSampleBufferGetImageBuffer(sampleBuffer)
        latestAt = ProcessInfo.processInfo.systemUptime
    }

    /// The newest frame, for the on-phone detector. Nil when the camera has given none for half a second (a call, or
    /// another app has it): an old picture must not be reported as what is ahead now.
    public func pixels() async -> Pixels? {
        await withCheckedContinuation { done in
            queue.async {
                let fresh = ProcessInfo.processInfo.systemUptime - self.latestAt < 0.5
                done.resume(returning: fresh ? self.latest.map { Pixels(buffer: $0) } : nil)
            }
        }
    }

    /// Up to `count` frames, a moment apart. Empty when the camera is not running.
    public func frames(_ count: Int = 5) async -> [CGImage] {
        var frames: [CGImage] = []
        // The first frame can take a moment after the camera starts.
        for _ in 0..<(count * 4) where frames.count < count {
            if let frame = await frame() { frames.append(frame) }
            try? await Task.sleep(for: .milliseconds(80))
        }
        return frames
    }

    private func frame() async -> CGImage? {
        await withCheckedContinuation { done in
            queue.async {
                let image = self.latest.map { CIImage(cvPixelBuffer: $0) }
                done.resume(returning: image.flatMap { self.context.createCGImage($0, from: $0.extent) })
            }
        }
    }

    /// 1 is no zoom. Limited to what the camera allows, and to 2: past that the picture is too soft to read.
    public func setZoom(_ factor: Double) {
        #if os(iOS)
        queue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = max(1, min(CGFloat(factor), 2, device.activeFormat.videoMaxZoomFactor))
            device.unlockForConfiguration()
        }
        #endif
    }

    /// The frames' top-to-bottom view angle in radians. The frames are turned upright, so this is the sensor's wide
    /// side; zoom narrows it.
    public func verticalFieldOfView() async -> Double {
        await withCheckedContinuation { done in
            queue.async {
                guard let device = self.device else { return done.resume(returning: 65 * .pi / 180) }
                #if os(iOS)
                let wide = Double(device.activeFormat.videoFieldOfView) * .pi / 180
                let zoom = Double(device.videoZoomFactor)
                #else
                let wide = 65 * Double.pi / 180, zoom = 1.0
                #endif
                done.resume(returning: 2 * atan(tan(wide / 2) / zoom))
            }
        }
    }

    public func setTorch(_ on: Bool) {
        #if os(iOS)
        queue.async {
            guard let device = self.device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }
        #endif
    }
}
