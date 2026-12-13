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
        #expect(placed([box("motorbike", metres: 8, left: -2.3, right: -1.8)]).isEmpty)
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

    @Test func aboveTheHorizonIsNotOnTheFloor() {
        let sign = PathObject(name: "stop sign", score: 0.9, box: .init(x: 0.4, y: 0.2, w: 0.2, h: 0.25))
        #expect(placed([sign]).isEmpty)
    }

    @Test func tooCloseToSeeItsFeet() {
        let person = PathObject(name: "person", score: 0.9, box: .init(x: 0.3, y: 0.2, w: 0.4, h: 0.8))
        let found = placed([person])
        #expect(found.count == 1)
        #expect(found[0].metres < 2.3) // the nearest floor the camera sees: it is at least that close
        let crumb = PathObject(name: "backpack", score: 0.9, box: .init(x: 0.45, y: 0.9, w: 0.1, h: 0.1))
        #expect(placed([crumb]).isEmpty)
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

    @Test func detectorNames() {
        #expect(PathGeometry.coreName("diningtable") == "table")
        #expect(PathGeometry.coreName("motorbike") == "motorcycle")
        #expect(PathGeometry.coreName("pottedplant") == "potted plant")
        #expect(PathGeometry.coreName("chair") == "chair")
        #expect(PathGeometry.isObstacle("person") && PathGeometry.isObstacle("sofa"))
        #expect(!PathGeometry.isObstacle("bowl") && !PathGeometry.isObstacle("tie"))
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

    @Test func theSameChairKeepsItsNumber() {
        var tracks = PathTracks()
        let first = tracks.number(placed([box("Chair", metres: 5, left: -0.2, right: 0.2)]))
        let second = tracks.number(placed([box("Chair", metres: 4.4, left: -0.2, right: 0.2), box("Person", metres: 7, left: 0, right: 0.4)]))
        #expect(second[0].track == first[0].track)
        #expect(second[1].track != first[0].track)
    }

    @Test func aMissedFrameDoesNotMakeItNew() {
        var tracks = PathTracks()
        let first = tracks.number(placed([box("Chair", metres: 5, left: -0.2, right: 0.2)]), at: 0)
        _ = tracks.number([], at: 0.2)
        #expect(tracks.number(placed([box("Chair", metres: 5, left: -0.2, right: 0.2)]), at: 0.4)[0].track == first[0].track)
        _ = tracks.number([], at: 3)
        #expect(tracks.number(placed([box("Chair", metres: 5, left: -0.2, right: 0.2)]), at: 3.2)[0].track != first[0].track)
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

    @Test func openedFromTheLandingScreen() async throws {
        let said = Record<String>(), views = Record<CoreView>(), asked = Record<String>()
        let engine = try pathEngine(watch: true, said: said, views: views, asked: asked)
        let words = String(engine.sentence("pathphrase.walk_on", "en").split(separator: "|")[0])
        await engine.heard(words)
        #expect(asked.all == ["walk_on"])
        #expect(views.all.last?.screen == "path")
    }

    @Test func buttonWordsAreTheCoresOwn() throws {
        let engine = try CoreEngine(ports: HostPorts())
        #expect(engine.sentence("pathphrase.look", "en").hasPrefix("what's ahead|"))
        #expect(engine.sentence("pathphrase.walk_off", "en").hasPrefix("stop walking mode|"))
        #expect(engine.sentence("path.hold", "en") == "Hold the phone at chest level, facing forward.")
    }
}

// ---------- Walls, stairs, boxes and the rest, from the segmentation mask (path-hazards) ----------

private let side = 112 // a small mask over the same frame

/// A mask that is floor (190) with blocks painted on it, each `name` meeting the floor `metres` ahead from `left` to `right`.
private func scene(_ blocks: [(class: UInt8, metres: Double, left: Double, right: Double)]) -> PathScene {
    let focalY = 0.5 / tan(fov / 2), focalX = focalY / aspect
    var cells = [UInt8](repeating: 190, count: side * side)
    for block in blocks {
        let bottom = min(1, 0.5 + focalY * PathGeometry.holdHeight / block.metres)
        let columns = [block.left, block.right].map { Int(((0.5 + $0 / block.metres * focalX) * Double(side)).rounded()) }
        for y in 0..<Int(bottom * Double(side)) {
            for x in max(0, columns[0])..<min(side, columns[1]) where y > Int(bottom * Double(side)) - 30 { cells[y * side + x] = block.class }
        }
    }
    return PathScene(width: side, height: side, classes: cells)
}

private func found(_ scene: PathScene, stairsNamed: Bool = false) -> [PathHazard] {
    let spans = PathGeometry.surfaces(scene, stairsNamed: stairsNamed, pose: level, verticalFOV: fov, aspect: aspect)
    return PathGeometry.hazards([], surfaces: spans, pose: level, verticalFOV: fov, aspect: aspect)
}

@Suite struct PathSurfaceTests {
    @Test func aWallAheadBlocksThePath() {
        let wall = found(scene([(199, 4, -3, 3)]))
        #expect(wall.count == 1)
        #expect(wall[0].label == "wall" && wall[0].free == nil && wall[0].plane == "body")
        #expect(abs(wall[0].metres - 4) < 0.3)
    }

    @Test func aWallCloserThanTheFloorInViewIsAtTheNearestFloor() {
        let wall = found(scene([(171, 1, -1, 1)]))
        #expect(wall.first?.label == "wall")
        #expect((wall.first?.metres ?? 9) < 2.1)
    }

    @Test func aWallBesideThePathIsNotReported() {
        #expect(found(scene([(199, 4, 0.8, 2)])).isEmpty)
    }

    @Test func stairsAreOnTheGround() {
        let stairs = found(scene([(161, 3, -1, 1)]))
        #expect(stairs.first?.label == "stairs" && stairs.first?.plane == "ground")
    }

    @Test func cardboardPotAndBag() {
        #expect(found(scene([(100, 4, -0.3, 0.3)])).first?.label == "box")
        #expect(found(scene([(86, 3, -0.2, 0.2)])).first?.label == "pot")
        #expect(found(scene([(31, 3, -0.2, 0.2)])).first?.label == "bag")
    }

    @Test func aSpeckIsNothing() {
        #expect(found(scene([(199, 4, 0, 0.05)])).isEmpty)
    }

    @Test func stairsNamedByTheWholePictureStartAtTheNearestFloor() {
        let stairs = found(scene([]), stairsNamed: true)
        #expect(stairs.first?.label == "stairs" && (stairs.first?.metres ?? 9) < 2.1)
        #expect(found(scene([]), stairsNamed: false).isEmpty)
        #expect(found(scene([(161, 8, -1, 1)]), stairsNamed: true).count == 1) // the mask places them: no second guess
    }

    @Test func aPotholeBoxIsOnTheGround() {
        let hole = placed([box("pothole", metres: 3, left: -0.2, right: 0.2, height: 0.05)])
        #expect(hole.first?.label == "pothole" && hole.first?.plane == "ground")
    }

    @Test func aPotholeCountsOnlyOnOpenGround() {
        let hole = box("pothole", metres: 3, left: -0.3, right: 0.3, height: 0.1)
        let cells = { (kind: UInt8) in PathScene(width: side, height: side, classes: [UInt8](repeating: kind, count: side * side)) }
        #expect(PathGeometry.potholesOnGround([hole], scene: cells(149)).count == 1) // road
        #expect(PathGeometry.potholesOnGround([hole], scene: cells(199)).isEmpty) // wall
        #expect(PathGeometry.potholesOnGround([hole], scene: cells(161)).isEmpty) // stairs
        #expect(PathGeometry.potholesOnGround([hole], scene: nil).isEmpty)
        let chair = box("chair", metres: 3, left: -0.3, right: 0.3)
        #expect(PathGeometry.potholesOnGround([chair], scene: nil) == [chair])
        for x in [-0.5, 1.2] { // wholly outside the frame
            let out = PathObject(name: "pothole", score: 0.9, box: .init(x: x, y: 0.8, w: 0.2, h: 0.1))
            #expect(PathGeometry.potholesOnGround([out], scene: cells(149)).isEmpty)
        }
    }
}
