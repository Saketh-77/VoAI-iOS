// The pictures of one look at a strip. Swift keeps the pixels; the core decides what they say
// (readCloud, readOriented, countFrames in VoAI-core).
import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public protocol Pictures: Sendable {
    var count: Int { get }
    var width: Int { get }
    var height: Int { get }
    /// The server's text pages for these pictures, as a JSON array. `nil`: read on the phone instead.
    func pages(_ indices: [Int]) async -> Data?
    /// Text lines read on the phone from the picture turned `turn` quarter turns clockwise, as a JSON array.
    func lines(_ index: Int, turn: Int) async -> Data
    /// The server's pocket finding for one picture. `nil` when it could not be asked.
    func pills(_ index: Int) async -> Data?
}

/// How good the pictures are, in the core's shape.
public struct Quality: Codable, Equatable, Sendable {
    public var sharpness, contrast, brightness, motion: Double
}

public struct Photos: Pictures {
    private let images: [CGImage] // sharpest first
    private let server: ServerClient
    public let quality: Quality
    public var count: Int { images.count }
    public var width: Int { images.first?.width ?? 1 }
    public var height: Int { images.first?.height ?? 1 }
    public var sharpest: CGImage? { images.first }

    /// `frames` in the order they were taken.
    public init(_ frames: [CGImage], server: ServerClient) {
        let grays = frames.map(Gray.init)
        let ranked = grays.indices.sorted { grays[$0].sharpness > grays[$1].sharpness }
        images = ranked.map { frames[$0] }
        self.server = server
        let best = ranked.first.map { grays[$0] }
        quality = Quality(
            sharpness: best?.sharpness ?? 0, contrast: best?.contrast ?? 0, brightness: best?.mean ?? 0,
            motion: grays.count > 1 ? grays[0].difference(from: grays[grays.count - 1]) : 0)
    }

    public func pages(_ indices: [Int]) async -> Data? {
        let jpegs = indices.compactMap { images.indices.contains($0) ? jpeg(images[$0], maxWidth: 2560) : nil }
        guard jpegs.count == indices.count, let reply = try? await server.readText(images: jpegs),
              let pages = (try? JSONSerialization.jsonObject(with: reply) as? [String: Any])?["pages"] as? [Any], pages.count == jpegs.count
        else { return nil }
        return try? JSONSerialization.data(withJSONObject: pages)
    }

    public func lines(_ index: Int, turn: Int) async -> Data {
        struct Line: Encodable { let text: String; let score: Float; let box: [String: Double] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false // names and dates are not dictionary words
        let orientation: CGImagePropertyOrientation = [.up, .right, .down, .left][turn % 4]
        guard images.indices.contains(index), (try? VNImageRequestHandler(cgImage: images[index], orientation: orientation).perform([request])) != nil else { return Data("[]".utf8) }
        let turned = turn % 2 == 0 ? (Double(width), Double(height)) : (Double(height), Double(width))
        let lines = (request.results ?? []).compactMap { found -> Line? in
            guard let best = found.topCandidates(1).first else { return nil }
            let box = found.boundingBox // 0 to 1, from the bottom left
            return Line(text: best.string, score: best.confidence, box: [
                "x": box.minX * turned.0, "y": (1 - box.maxY) * turned.1, "w": box.width * turned.0, "h": box.height * turned.1,
            ])
        }
        return (try? JSONEncoder().encode(lines)) ?? Data("[]".utf8)
    }

    public func pills(_ index: Int) async -> Data? {
        guard images.indices.contains(index), let picture = jpeg(images[index]) else { return nil }
        return try? await server.findPills(jpeg: picture)
    }
}

/// How bright a picture is, 0 to 255.
public func level(_ image: CGImage) -> Double { Gray(image).mean }

/// How sharp a picture is, by the same measure the label reading uses; larger is sharper.
public func sharpness(_ image: CGImage) -> Double { Gray(image).sharpness }

public func jpeg(_ image: CGImage, maxWidth: Int = .max, quality: Double = 0.85) -> Data? {
    var image = image
    if image.width > maxWidth, let small = scaled(image, width: maxWidth) { image = small }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
}

private func scaled(_ image: CGImage, width: Int) -> CGImage? {
    let height = max(1, image.height * width / image.width)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    context?.interpolationQuality = .high
    context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context?.makeImage()
}

/// A small grey copy, enough to tell a sharp, lit picture from a poor one. Accelerate does the sums, because
/// a loop over every pixel took seconds in a development build.
// shortcut: measured at 960 px wide while the web measures at full size; tune the core's limits on real photos.
private struct Gray {
    var pixels: [Float] = []
    var mean = 0.0, contrast = 0.0, sharpness = 0.0

    init(_ image: CGImage) {
        let width = min(960, image.width)
        let height = max(1, image.height * width / image.width)
        var bytes = [UInt8](repeating: 0, count: width * height)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        pixels = vDSP.integerToFloatingPoint(bytes, floatingPointType: Float.self)
        (mean, contrast) = Self.spread(pixels)
        guard width > 2, height > 2 else { return }
        // Neighbours minus four times the pixel; the outermost row and column stay zero.
        var edges = [Float](repeating: 0, count: pixels.count)
        vDSP_f3x3(pixels, vDSP_Length(height), vDSP_Length(width), [0, 1, 0, 1, -4, 1, 0, 1, 0], &edges)
        let deviation = Self.spread(edges).1
        sharpness = deviation * deviation
    }

    /// Mean and standard deviation.
    private static func spread(_ values: [Float]) -> (Double, Double) {
        let mean = Double(vDSP.mean(values))
        return (mean, max(0, Double(vDSP.meanSquare(values)) - mean * mean).squareRoot())
    }

    func difference(from other: Gray) -> Double {
        guard pixels.count == other.pixels.count, !pixels.isEmpty else { return 0 }
        return Double(vDSP.meanMagnitude(vDSP.subtract(pixels, other.pixels)))
    }
}
