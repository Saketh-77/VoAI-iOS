// obstacle-alerts, phase 1: placing Cloud Vision boxes on the walking path, and the core's path screen through the
// bridge. Test names follow the spec's scenarios. Distances on the phone itself are checked on a measured walk.
import Foundation
import Testing
@testable import VoAIKit

private let fov = 65.0 * .pi / 180 // about the iPhone's wide camera, upright
private let aspect = 1080.0 / 1920
private let level = PathPose(pitchDown: 0, upright: true)

/// A box whose bottom meets the floor `metres` ahead, spanning `left` to `right` metres beside the walking line.
private func box(_ name: String, metres: Double, left: Double, right: Double, height: Double = 0.2, pose: PathPose = level) -> PathObject {
    let focalY = 0.5 / tan(fov / 2), focalX = focalY / aspect
    let bottom = 0.5 + focalY * tan(atan(PathGeometry.holdHeight / metres) - pose.pitchDown)
    let x = 0.5 + left / metres * focalX, w = (right - left) / metres * focalX
    return PathObject(name: name, score: 0.9, box: .init(x: x, y: bottom - height, w: w, h: height))
}

private func placed(_ objects: [PathObject], pose: PathPose = level) -> [PathHazard] {
    PathGeometry.hazards(objects, pose: pose, verticalFOV: fov, aspect: aspect)
}

@Suite struct PathGeometryTests {
    @Test func inTheCorridor() {
        let found = placed([box("Chair", metres: 5, left: -0.25, right: 0.25)])
        #expect(found.count == 1)
        #expect(abs(found[0].metres - 5) < 0.1)
        #expect(found[0].label == "chair" && found[0].side == "centre" && found[0].plane == "body")
    }

    @Test func chairAheadWithThePhoneTilted() {
        let tilted = PathPose(pitchDown: 12 * .pi / 180, upright: true)
        let found = placed([box("Chair", metres: 4, left: -0.2, right: 0.2, pose: tilted)], pose: tilted)
        #expect(abs((found.first?.metres ?? 0) - 4) < 0.1)
    }

    @Test func offToTheSide() {
        #expect(placed([box("Motorcycle", metres: 8, left: -2.3, right: -1.8)]).isEmpty)
    }

    @Test func partlyInTheCorridor() {
        let found = placed([box("Car", metres: 6, left: -1.6, right: -0.3)])
        #expect(found.count == 1 && found[0].side == "left")
    }

    @Test func freeSide() {
        #expect(placed([box("Chair", metres: 5, left: -0.5, right: -0.1)]).first?.free == "right")
        #expect(placed([box("Chair", metres: 5, left: 0.1, right: 0.5)]).first?.free == "left")
        let wall = placed([box("Table", metres: 5, left: -1.6, right: 1.6)])
        #expect(wall.count == 1 && wall[0].free == nil)
    }

    @Test func genericBox() {
        let chair = box("Chair", metres: 4, left: -0.3, right: 0.3)
        var furniture = chair
        furniture.name = "Furniture"
        furniture.box.x -= 0.02
        furniture.box.w += 0.04
        let found = placed([chair, furniture])
        #expect(found.map(\.label) == ["chair"])
    }

    @Test func notOnTheFloor() {
        let aboveHorizon = PathObject(name: "Sign", score: 0.9, box: .init(x: 0.4, y: 0.2, w: 0.2, h: 0.25))
        let cutOff = PathObject(name: "Chair", score: 0.9, box: .init(x: 0.4, y: 0.7, w: 0.2, h: 0.29))
        #expect(placed([aboveHorizon, cutOff]).isEmpty)
    }

    @Test func farAway() {
        #expect(placed([box("Car", metres: 12, left: -0.5, right: 0.5)]).isEmpty)
        #expect(placed([box("Car", metres: 9.5, left: -0.5, right: 0.5)]).count == 1)
    }

    @Test func lowScoresAreDropped() {
        var chair = box("Chair", metres: 4, left: -0.2, right: 0.2)
        chair.score = 0.4
        #expect(placed([chair]).isEmpty)
    }

    @Test func nearestFirst() {
        let found = placed([box("Table", metres: 7, left: -0.3, right: 0.3), box("Person", metres: 3, left: -0.2, right: 0.2)])
        #expect(found.map(\.label) == ["person", "table"])
    }

    @Test func cloudNamesTheCoreKnows() {
        #expect(PathGeometry.coreName("Kitchen & dining room table") == "table")
        #expect(PathGeometry.coreName("Office chair") == "chair")
        #expect(PathGeometry.coreName("Street light") == "street light")
        #expect(PathGeometry.coreName("Woman") == "woman")
        #expect(PathGeometry.coreName("Lamp") == "lamp") // the core calls it "something"
    }
}

@Suite struct PathPoseTests {
    @Test func upright() {
        let pose = PathPose(gravityX: 0, y: -1, z: 0)
        #expect(pose.upright && abs(pose.pitchDown) < 0.001)
        #expect(PathPose(gravityX: 0, y: -0.94, z: -0.34).upright) // 20 degrees down
    }

    @Test func pointingDown() {
        #expect(!PathPose(gravityX: 0, y: -0.5, z: -0.87).upright) // 60 degrees down
        #expect(!PathPose(gravityX: 0, y: -0.5, z: 0.87).upright) // 60 degrees up
        #expect(!PathPose(gravityX: -1, y: 0, z: 0).upright) // landscape
        #expect(!PathPose(gravityX: 0, y: 1, z: 0).upright) // upside down
    }
}

@Suite struct PathTimingTests {
    @Test func nothingThere() {
        var window = PathWindow(at: 0)
        window.photo(at: 1, hazards: 0)
        #expect(!window.over(at: 2.5))
        #expect(window.over(at: 3))
    }

    @Test func hazardStays() {
        var window = PathWindow(at: 0)
        for t in stride(from: 1.0, through: 59.0, by: 1.5) {
            window.photo(at: t, hazards: 1)
            #expect(!window.over(at: t + 1))
        }
        #expect(window.over(at: 60))
    }

    @Test func heldWrongGivesUp() {
        let window = PathWindow(at: 0)
        #expect(!window.over(at: 9))
        #expect(window.over(at: 10))
    }

    @Test func stoppedWalking() {
        var steps = StepWatch()
        var stops = 0
        // Five steps half a second apart, then standing still.
        for i in 0..<400 {
            let t = Double(i) / 50
            let step = t < 2.5 && Int(t * 50) % 25 < 3
            if steps.sample(at: t, acceleration: step ? 0.3 : 0.02) { stops += 1 }
        }
        #expect(stops == 1)
    }

    @Test func walkingOnIsNotAStop() {
        var steps = StepWatch()
        for i in 0..<500 {
            let t = Double(i) / 50
            let stopped = steps.sample(at: t, acceleration: Int(t * 50) % 25 < 3 ? 0.3 : 0.02)
            #expect(!stopped)
        }
    }

    @Test func standingStillIsNotAStop() {
        var steps = StepWatch()
        for i in 0..<500 {
            let stopped = steps.sample(at: Double(i) / 50, acceleration: 0.02)
            #expect(!stopped)
        }
    }

    @Test func theSameChairKeepsItsNumber() {
        var tracks = PathTracks()
        let first = tracks.number(placed([box("Chair", metres: 5, left: -0.2, right: 0.2)]))
        let second = tracks.number(placed([box("Chair", metres: 4.4, left: -0.2, right: 0.2), box("Person", metres: 7, left: 0, right: 0.4)]))
        #expect(second[0].track == first[0].track)
        #expect(second[1].track != first[0].track)
    }
}

extension ServerTests {
    private func pathClient() -> ServerClient { ServerClient(config: ServerConfig(host: "server.example", token: "secret-token"), session: Stub.session) }

    @Test func pathObjectsAreRead() async throws {
        Stub.reply = { _ in (200, #"{"objects":[{"name":"Chair","score":0.96,"box":{"x":0.1,"y":0.2,"w":0.3,"h":0.4}}]}"#) }
        let objects = try await pathClient().path(jpeg: Data([0xFF, 0xD8]))
        #expect(objects == [PathObject(name: "Chair", score: 0.96, box: .init(x: 0.1, y: 0.2, w: 0.3, h: 0.4))])
        #expect(Stub.asked.all.last?.url?.path == "/api/path")
    }

    @Test func pathServerErrors() async {
        for code in ["key_not_set", "off", "down", "rate_limited", "unavailable"] {
            Stub.reply = { _ in (200, #"{"error":"\#(code)"}"#) }
            await #expect(throws: ServerError.reported(code)) { try await pathClient().path(jpeg: Data([0xFF])) }
        }
    }

    @Test func lateReply() async {
        Stub.reply = { _ in nil } // never answers
        await #expect(throws: ServerError.unavailable) { try await pathClient().path(jpeg: Data([0xFF]), wait: .milliseconds(200)) }
    }
}

@Suite struct PathScreenTests {
    private func pathEngine(watch: Bool, said: Record<String>, views: Record<CoreView>, asked: Record<String>) throws -> CoreEngine {
        var ports = phone(said: said, views: views)
        if watch { ports.watchPath = { mode in asked.add(mode); return true } }
        return try CoreEngine(ports: ports)
    }

    @Test func phoneCannotCheck() async throws {
        let said = Record<String>(), views = Record<CoreView>(), asked = Record<String>()
        let engine = try pathEngine(watch: false, said: said, views: views, asked: asked)
        #expect(engine.evaluate("ports.watchPath") == "null")
        await engine.heard("What's ahead?")
        #expect(said.all.last == "This phone can't check the path.")
        #expect(!views.all.contains { $0.screen == "path" })
    }

    @Test func drawnFromTheViewAndDanger() async throws {
        let said = Record<String>(), views = Record<CoreView>(), asked = Record<String>()
        let engine = try pathEngine(watch: true, said: said, views: views, asked: asked)
        await engine.heard("What's ahead?")
        #expect(asked.all == ["look"])
        #expect(views.all.last?.screen == "path")
        let frame = object(["t": 1000, "why": "look", "source": "cloud",
                            "hazards": [["track": 1, "label": "chair", "kind": "object", "metres": 4.2, "plane": "body", "side": "centre", "free": "right", "approaching": false]]])
        await withCheckedContinuation { done in engine.pathFrame(frame) { done.resume() } }
        try await Task.sleep(for: .milliseconds(100))
        #expect(said.all.contains("Chair 4 metres, step right."), "\(said.all)")
        let path = views.all.last?.path
        #expect(path?.nearest?.name == "Chair" && path?.nearest?.tier == "near" && path?.said == "Chair 4 metres, step right.")
    }

    @Test func leavingTheScreenStopsTheCamera() async throws {
        let said = Record<String>(), views = Record<CoreView>(), asked = Record<String>()
        let engine = try pathEngine(watch: true, said: said, views: views, asked: asked)
        await engine.heard("Start walking mode")
        await engine.heard("Stop walking mode")
        try await Task.sleep(for: .milliseconds(100))
        #expect(asked.all == ["walk_on", "walk_off"])
        #expect(views.all.last?.screen == "1" && views.all.last?.path == nil)
    }

    @Test func buttonWordsAreTheCoresOwn() throws {
        let engine = try CoreEngine(ports: HostPorts())
        #expect(engine.sentence("pathphrase.look", "en").hasPrefix("what's ahead|"))
        #expect(engine.sentence("pathphrase.walk_off", "en").hasPrefix("stop walking mode|"))
        #expect(engine.sentence("path.hold", "en") == "Hold the phone at chest level, facing forward.")
    }
}
