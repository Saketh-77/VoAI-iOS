// The models that run on the phone (obstacle-alerts, path-hazards): YOLOv3 for objects, DETR segmentation for walls,
// stairs, doors and boxes, a small pothole detector, and Apple's own picture classifier for stairs. No frame leaves
// the phone.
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

/// What the models made of one frame.
struct PathSeen: Sendable {
    var objects: [PathObject] = []
    var scene: PathScene?
    var stairs = false // the whole picture reads as stairs
}

actor PathDetector {
    static let shared = PathDetector()

    /// A bundled model and the pinned checksums of its files (scripts/fetch-models.sh).
    private struct Model: Sendable {
        let file: String
        let checks: [(path: String, sum: String)] // "" is the file itself; a package is checked file by file
    }
    private static let models = [
        Model(file: "YOLOv3Int8LUT.mlmodel", checks: [("", "0e32f297ad9cfc0ea8e67276867956488c7ee10dc87c057da4debc939e20b76d")]),
        Model(file: "DETRSegmentation.mlpackage", checks: [
            ("Data/com.apple.CoreML/model.mlmodel", "3d3666837fe990d3948308e417949864b5c2ab0dd9f21091c755c8effa005c40"),
            ("Data/com.apple.CoreML/weights/weight.bin", "8e0a22ecc1921f81611864434714ae1989f3e992ec04994ed22a8ead6deccce7"),
        ]),
        Model(file: "PotholeDetector.mlmodel", checks: [("", "e9df3fe0055647f47c7ee2f2aa16ec3e523cc74baa8481d1d74779ae240bb875")]),
    ]
    private var loaded: [VNCoreMLModel] = []
    private var loading: Task<[VNCoreMLModel], Never>?

    /// False when a model is not in the build, or is not the pinned one. The first call compiles them, which takes
    /// some seconds; the compiled copies are kept.
    func ready() async -> Bool {
        if !loaded.isEmpty { return true }
        if loading == nil {
            loading = Task {
                var all: [VNCoreMLModel] = []
                for model in Self.models {
                    guard let one = await Self.load(model) else { return [] }
                    all.append(one)
                }
                return all
            }
        }
        loaded = await loading?.value ?? []
        return !loaded.isEmpty
    }

    private static func load(_ model: Model) async -> VNCoreMLModel? {
        do {
            let caches = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let compiled = caches.appending(path: "\(model.file)-\(model.checks[0].sum.prefix(8)).mlmodelc")
            if !FileManager.default.fileExists(atPath: compiled.path) {
                guard let source = Bundle.module.url(forResource: model.file, withExtension: nil, subdirectory: "Models"),
                      try model.checks.allSatisfy({ check in
                          let data = try Data(contentsOf: check.path.isEmpty ? source : source.appending(path: check.path), options: .mappedIfSafe)
                          return SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == check.sum
                      })
                else { return nil }
                try FileManager.default.moveItem(at: await MLModel.compileModel(at: source), to: compiled)
            }
            return try VNCoreMLModel(for: MLModel(contentsOf: compiled))
        } catch {
            return nil
        }
    }

    /// What is in one upright frame, with boxes from the top left.
    func look(in pixels: Pixels) -> PathSeen {
        guard loaded.count == 3 else { return PathSeen() }
        let objects = VNCoreMLRequest(model: loaded[0]), surfaces = VNCoreMLRequest(model: loaded[1]), potholes = VNCoreMLRequest(model: loaded[2])
        objects.imageCropAndScaleOption = .scaleFit // a tall frame is not squashed
        surfaces.imageCropAndScaleOption = .scaleFill // the whole frame, so a cell of the mask is a place in it
        potholes.imageCropAndScaleOption = .scaleFit
        let picture = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(cvPixelBuffer: pixels.buffer).perform([objects, surfaces, potholes, picture])) != nil else { return PathSeen() }
        let found = ((objects.results ?? []) + (potholes.results ?? [])).compactMap { $0 as? VNRecognizedObjectObservation }.compactMap { seen -> PathObject? in
            guard let label = seen.labels.first, PathGeometry.isObstacle(label.identifier) else { return nil }
            let box = seen.boundingBox // Vision counts from the bottom left
            return PathObject(name: label.identifier, score: Double(seen.confidence),
                              box: .init(x: box.minX, y: 1 - box.maxY, w: box.width, h: box.height))
        }
        let stairs = (picture.results ?? []).contains { $0.identifier == "stairs" && $0.confidence >= 0.7 }
        let scene = Self.scene(surfaces)
        return PathSeen(objects: PathGeometry.potholesOnGround(found, scene: scene), scene: scene, stairs: stairs)
    }

    private static func scene(_ request: VNCoreMLRequest) -> PathScene? {
        guard let array = (request.results?.first as? VNCoreMLFeatureValueObservation)?.featureValue.multiArrayValue,
              array.dataType == .int32, array.shape.count == 2 else { return nil }
        let height = array.shape[0].intValue, width = array.shape[1].intValue
        let row = array.strides[0].intValue, column = array.strides[1].intValue
        let classes = array.withUnsafeBufferPointer(ofType: Int32.self) { cells in
            (0..<height * width).map { UInt8(clamping: cells[($0 / width) * row + ($0 % width) * column]) }
        }
        return PathScene(width: width, height: height, classes: classes)
    }
}
