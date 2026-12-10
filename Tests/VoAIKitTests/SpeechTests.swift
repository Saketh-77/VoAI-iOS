// voice: the speech stream, kept open the way the web app keeps it (web/js/io/stt.js).
import CoreGraphics
import Foundation
import Testing
@testable import VoAIKit

private final class FakeConnection: SpeechConnection, @unchecked Sendable {
    let language: String
    private let stream: AsyncStream<SpeechEvent>
    let server: AsyncStream<SpeechEvent>.Continuation
    let sent = Record<Data>()
    let ended = Record<Bool>()
    init(_ language: String) {
        self.language = language
        (stream, server) = AsyncStream.makeStream(of: SpeechEvent.self)
    }
    func events() -> AsyncStream<SpeechEvent> { stream }
    func send(audio: Data) async { sent.add(audio) }
    func end() async { ended.add(true) }
}

@MainActor private final class Phone {
    var opened: [FakeConnection] = []
    var waits: [Duration] = []
    var heard: [SpeechEvent] = []
    var states: [SpeechLink.State] = []
    lazy var link = SpeechLink(
        open: { [unowned self] language in
            let connection = FakeConnection(language)
            opened.append(connection)
            return connection
        },
        sleep: { [unowned self] wait in await MainActor.run { waits.append(wait) } },
        heard: { [unowned self] in heard.append($0) },
        changed: { [unowned self] in states.append($0) })
}

@MainActor private func until(_ done: () -> Bool) async {
    for _ in 0..<1000 where !done() { try? await Task.sleep(for: .milliseconds(1)) }
}

@MainActor @Suite struct SpeechTests {
    @Test func aClosedStreamIsOpenedAgainWithGrowingWaits() async {
        let phone = Phone()
        phone.link.listen()
        for n in 1...6 {
            await until { phone.opened.count == n }
            phone.opened[n - 1].server.finish() // the server refuses or drops it
        }
        await until { phone.opened.count == 7 }
        #expect(phone.waits == [1, 2, 4, 8, 15, 15].map { Duration.seconds($0) })
        // A stream that starts well resets the wait.
        phone.opened[6].server.yield(.begin)
        phone.opened[6].server.finish()
        await until { phone.opened.count == 8 }
        #expect(phone.waits.last == .seconds(1))
        #expect(phone.states.contains(.unavailable(code: "disconnected")))
        #expect(phone.states.suffix(1) == [.listening]) // the drop after a good stream says nothing
    }

    @Test func aSingleDropAfterAGoodStreamIsNotReported() async {
        let phone = Phone()
        phone.link.listen()
        await until { phone.opened.count == 1 }
        phone.opened[0].server.yield(.begin)
        phone.opened[0].server.finish()
        await until { phone.opened.count == 2 }
        #expect(phone.states == [.listening])
    }

    @Test func aNewLanguageOpensANewStreamAtOnce() async {
        let phone = Phone()
        phone.link.listen()
        await until { phone.opened.count == 1 }
        phone.link.setLanguage("te-IN")
        await until { phone.opened.count == 2 && !phone.opened[0].ended.all.isEmpty }
        #expect(phone.opened.map(\.language) == ["auto", "te-IN"])
        phone.link.setLanguage("te-IN")
        #expect(phone.opened.count == 2)
        #expect(phone.waits.isEmpty && phone.states.isEmpty)
        await phone.link.send(audio: Data([1]))
        await until { !phone.opened[1].sent.all.isEmpty }
        #expect(phone.opened[1].sent.all == [Data([1])])
    }

    @Test func whatWasHeardIsPassedOnAndStoppingClosesTheStream() async {
        let phone = Phone()
        phone.link.listen()
        await until { phone.opened.count == 1 }
        phone.opened[0].server.yield(.partial("how"))
        await until { !phone.heard.isEmpty }
        #expect(phone.heard == [.partial("how")])
        phone.link.stop()
        phone.opened[0].server.finish()
        await until { !phone.opened[0].ended.all.isEmpty }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(phone.opened.count == 1 && phone.waits.isEmpty)
    }

    @Test func aMissingKeyIsNotRetried() async {
        let phone = Phone()
        phone.link.listen()
        await until { phone.opened.count == 1 }
        phone.opened[0].server.yield(.error(code: "key_not_set", isFatal: true))
        phone.opened[0].server.finish()
        await until { !phone.states.isEmpty }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(phone.opened.count == 1)
        #expect(phone.states.last == .unavailable(code: "key_not_set"))
    }

    @Test func theLanguageIsNamedAsTheServerExpects() async throws {
        let said = Record<String>(), asked = Record<String>()
        var ports = phone(said: said)
        ports.setSpeechLanguage = { asked.add($0) }
        let engine = try CoreEngine(ports: ports)
        await engine.heard("దీని ఎక్స్పైరీ ఎంత?", "te-IN")
        #expect(asked.all == ["te-IN"])
    }

    /// The numbers the core's limits were tried against; a faster measurement must give the same ones.
    @Test func pictureQualityIsMeasuredTheSameWay() {
        func picture(_ shift: Int) -> CGImage {
            let width = 640, height = 480
            var pixels = [UInt8](repeating: 0, count: width * height)
            for y in 0..<height { for x in 0..<width { pixels[y * width + x] = UInt8(((x + shift) / 7 + y / 5) % 2 == 0 ? 40 + y % 100 : 200) } }
            return pixels.withUnsafeMutableBytes {
                CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!
            }
        }
        let quality = Photos([picture(0), picture(3)], server: ServerClient(config: nil)).quality
        for (measured, before) in [(quality.sharpness, 12127.2), (quality.contrast, 59.54), (quality.brightness, 143.91), (quality.motion, 47.85)] {
            #expect(abs(measured - before) < 0.01 * before, "\(measured) was \(before)")
        }
    }
}
