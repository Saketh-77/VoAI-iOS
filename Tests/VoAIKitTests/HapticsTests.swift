// haptics: when a cue may play, and which aim cue the camera and the tilt ask for.
import CoreGraphics
import Foundation
import Testing
@testable import VoAIKit

@Test func noCueWhileSpeakingAndSilenceAfter() {
    var gate = CueGate()
    #expect(gate.buzz(length: 100, at: 0) == 0)
    gate.speechStarted()
    #expect(gate.buzz(length: 100, at: 500) == nil)
    gate.speechEnded(at: 1000)
    #expect(gate.buzz(length: 100, at: 1050) == 100) // 150 ms after speech
    #expect(gate.buzz(length: 100, at: 2000) == 0)
}

@Test func soundWaitsAfterACue() {
    var gate = CueGate()
    #expect(gate.soundWait(at: 0) == 0)
    _ = gate.buzz(length: 100, at: 1000)
    #expect(gate.soundWait(at: 1000) == 220) // the cue, then 120 ms
    #expect(gate.soundWait(at: 1500) == 0)
    _ = gate.buzz(length: 600, at: 2000)
    gate.stopped(at: 2100)
    #expect(gate.soundWait(at: 2100) == 120)
}

private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }

@Test func aimCues() {
    let centred = box(0.3, 0.4, 0.4, 0.2)
    #expect(aimCue(tilt: 0, box: centred) == "centred")
    #expect(aimCue(tilt: 30, box: centred) == "tilted")
    #expect(aimCue(tilt: 30, box: nil) == "tilted")
    #expect(aimCue(tilt: 80, box: centred) == "centred") // held upright
    #expect(aimCue(tilt: nil, box: centred) == "centred")
    #expect(aimCue(tilt: 0, box: nil) == nil) // nothing detected, nothing felt
    #expect(aimCue(tilt: 0, box: box(0.45, 0.45, 0.1, 0.05)) == "distance")
    #expect(aimCue(tilt: 0, box: box(0.05, 0.05, 0.9, 0.9)) == "distance")
    #expect(aimCue(tilt: 0, box: box(0, 0.4, 0.3, 0.2)) == "move")
}

@Test func aimDirections() {
    #expect(aimDirection(box: box(0.3, 0.4, 0.4, 0.2)) == nil) // centred
    #expect(aimDirection(box: box(0.45, 0.45, 0.1, 0.05)) == "closer")
    #expect(aimDirection(box: box(0.05, 0.05, 0.9, 0.9)) == "back")
    #expect(aimDirection(box: box(0, 0.4, 0.3, 0.2)) == "right") // text on the left: the strip goes right
    #expect(aimDirection(box: box(0.6, 0.4, 0.35, 0.2)) == "left")
    #expect(aimDirection(box: box(0.3, 0.75, 0.4, 0.2)) == "down") // Vision counts from the bottom: this is high up
    #expect(aimDirection(box: box(0.3, 0.05, 0.4, 0.2)) == "up")
}

@Test func aimCutOff() {
    #expect(aimCut(box: box(0.3, 0.4, 0.4, 0.2)) == nil) // whole
    #expect(aimCut(box: box(0.3, 0.6, 0.4, 0.4)) == "down") // runs off the top (Vision counts from the bottom)
    #expect(aimCut(box: box(0.3, 0, 0.4, 0.3)) == "up")
    #expect(aimCut(box: box(0, 0.4, 0.4, 0.2)) == "right")
    #expect(aimCut(box: box(0.7, 0.4, 0.3, 0.2)) == "left")
    #expect(aimCut(box: box(0, 0.4, 1, 0.2)) == "back") // off both sides
    #expect(aimCue(tilt: 0, box: box(0.3, 0.45, 0.4, 0.55)) == "move") // near the middle but cut off: not centred
}

@Test func aimsOnlyBeforeAPhotoBeingLinedUp() {
    #expect(aimsBefore(screen: "reading", followUp: false))
    #expect(aimsBefore(screen: "5b", followUp: false))
    #expect(!aimsBefore(screen: "reading", followUp: true)) // the core's repeat takes
    #expect(!aimsBefore(screen: "3", followUp: false)) // a silent re-check
    #expect(!aimsBefore(screen: "5c", followUp: false)) // after a countdown
}

/// What the real core asks of the motor and the voice, in order.
private func asked(_ label: Data, _ question: String) async throws -> [String] {
    let heard = Record<String>()
    var ports = phone(label: label, said: heard)
    ports.haptic = { name, _ in heard.add("buzz:" + name) }
    let engine = try CoreEngine(ports: ports)
    await engine.heard(question)
    return heard.all
}

@Test func anExpiredMedicineBuzzesBeforeTheWarning() async throws {
    let events = try await asked(strip(expiry: 2025, 2), "Is this medicine expired?")
    #expect(events.first == "buzz:expired", "\(events)")
    #expect(events.count > 1, "\(events)")
}

@Test func aGoodMedicineDoesNotBuzz() async throws {
    let events = try await asked(strip(expiry: 2027, 2), "Is this medicine expired?")
    #expect(!events.contains { $0.hasPrefix("buzz:") }, "\(events)")
}

@Test func aStripWithNoReadableExpiryEndsWithACaution() async throws {
    var page = try JSONSerialization.jsonObject(with: strip(expiry: 2027, 2)) as! [String: Any]
    var reading = page["reading"] as! [String: Any]
    reading["expiry"] = NSNull()
    page["reading"] = reading
    let heard = Record<String>(), clock = Record<Int>()
    var ports = phone(label: object(page), said: heard)
    ports.haptic = { name, _ in heard.add("buzz:" + name) }
    ports.now = { clock.add(0); return clock.all.count * 6000 } // the core's time budgets pass at once
    let engine = try CoreEngine(ports: ports)
    await engine.heard("Is this medicine expired?")
    try await Task.sleep(for: .seconds(1))
    #expect(heard.all.suffix(2).first == "buzz:caution", "\(heard.all)")
    #expect(engine.pattern("caution").count == 3)
    #expect(engine.pattern("expired").count == 4)
}
