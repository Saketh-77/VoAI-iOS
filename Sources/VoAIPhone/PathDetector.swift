// The object detector that runs on the phone (obstacle-alerts): YOLOv3 through Core ML. No frame leaves the phone.
import CoreML
import CryptoKit
import Foundation
import Vision
import VoAIKit

/// One camera frame, handed from the camera's queue to the detector.
public struct Pixels: @unchecked Sendable {
    public let buffer: CVPixelBuffer
    var aspect: Double { Double(CVPixelBufferGetWidth(buffer)) / Double(max(1, CVPixelBufferGetHeight(buffer))) }
}

actor PathDetector {
    static let shared = PathDetector()
    private static let checksum = "0e32f297ad9cfc0ea8e67276867956488c7ee10dc87c057da4debc939e20b76d" // scripts/fetch-models.sh
    private var model: VNCoreMLModel?
    private var loading: Task<VNCoreMLModel?, Never>?

    /// False when the model is not in the build, or is not the pinned one. The first call compiles it, which takes
    /// a few seconds; the compiled copy is kept.
    func ready() async -> Bool {
        if model != nil { return true }
        if loading == nil { loading = Task { await Self.load() } }
        model = await loading?.value
        return model != nil
    }

    private static func load() async -> VNCoreMLModel? {
        do {
            let caches = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let compiled = caches.appending(path: "detector-\(checksum.prefix(8)).mlmodelc")
            if !FileManager.default.fileExists(atPath: compiled.path) {
                guard let source = Bundle.module.url(forResource: "YOLOv3Int8LUT", withExtension: "mlmodel", subdirectory: "Models"),
                      SHA256.hash(data: try Data(contentsOf: source, options: .mappedIfSafe)).map({ String(format: "%02x", $0) }).joined() == checksum
                else { return nil }
                try FileManager.default.moveItem(at: await MLModel.compileModel(at: source), to: compiled)
            }
            return try VNCoreMLModel(for: MLModel(contentsOf: compiled))
        } catch {
            return nil
        }
    }

    /// The things in one upright frame that can be in a walker's way, with boxes from the top left.
    func objects(in pixels: Pixels) -> [PathObject] {
        guard let model else { return [] }
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFit // a tall frame is not squashed
        guard (try? VNImageRequestHandler(cvPixelBuffer: pixels.buffer).perform([request])) != nil else { return [] }
        return (request.results as? [VNRecognizedObjectObservation] ?? []).compactMap { seen in
            guard let label = seen.labels.first, PathGeometry.isObstacle(label.identifier) else { return nil }
            let box = seen.boundingBox // Vision counts from the bottom left
            return PathObject(name: label.identifier, score: Double(seen.confidence),
                              box: .init(x: box.minX, y: 1 - box.maxY, w: box.width, h: box.height))
        }
    }
}
