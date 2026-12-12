// camera-and-reading: pictures in, the core's reading out. The picture is drawn here, so no camera is needed.
import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import VoAIKit

/// A white label with large dark text, turned `quarters` quarter turns.
private func label(_ lines: [String], quarters: Int = 0) -> CGImage {
    let (width, height) = (1280, 720)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
    context.rotate(by: CGFloat(quarters) * .pi / 2)
    for (row, text) in lines.enumerated() {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 72, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
        context.textPosition = CGPoint(x: -300, y: 80 - CGFloat(row) * 140)
        CTLineDraw(line, context)
    }
    return context.makeImage()!
}

private struct Reply: Decodable {
    struct Reading: Decodable {
        struct Expiry: Decodable { let year, month: Int }
        let name: String?
        let expiry: Expiry?
    }
    let reading: Reading
}

private let offline = ServerClient(config: nil)

@Suite struct ReadingTests {
    @Test func theTextIsReadOnThePhoneWhenTheServerCannot() async throws {
        let picture = label(["Dolo 650", "EXP 02/2027"])
        let photos = Photos([picture, picture], server: offline)
        let engine = try CoreEngine(ports: HostPorts())
        // Asked to use the server, which is not set up: the phone reads instead.
        let data = try #require(await engine.readLabel(photos, useServer: true))
        let reading = try JSONDecoder().decode(Reply.self, from: data).reading
        #expect(reading.name?.uppercased() == "DOLO 650", "\(String(decoding: data, as: UTF8.self))")
        #expect(reading.expiry?.year == 2027 && reading.expiry?.month == 2)
    }

    @Test func picturesAreMeasured() {
        let sharp = label(["Dolo 650"])
        let blank = label([])
        let photos = Photos([blank, sharp], server: offline)
        #expect(photos.quality.brightness > 200)
        #expect(photos.quality.motion > 0)
        #expect(photos.quality.sharpness > Photos([blank, blank], server: offline).quality.sharpness)
        #expect(jpeg(sharp, maxWidth: 640)!.count > 1000)
    }

    @Test func pillsAreNotCountedWithoutTheServer() async throws {
        let photos = Photos([label([]), label([])], server: offline)
        let engine = try CoreEngine(ports: HostPorts())
        let data = try #require(await engine.countPills(photos))
        #expect(String(decoding: data, as: UTF8.self).contains(#""why":"unavailable""#))
    }

    @Test func screenTextAndCuesComeFromTheCore() throws {
        let engine = try CoreEngine(ports: HostPorts())
        #expect(engine.strings("en")["startOver"] == "Start over")
        #expect(engine.strings("te")["startOver"] != "Start over")
        #expect(engine.pattern("expired").map(\.ms) == [90, 90, 90, 120])
        #expect(engine.pattern("count", count: 4).count == 4)
        #expect(engine.pattern("nothing").isEmpty)
        #expect(engine.isEcho("this has expired", of: "Warning: this has expired. Please do not take it."))
    }
}
