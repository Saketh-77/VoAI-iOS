// Where the objects in one photo stand, for the walking path (obstacle-alerts, phase 1). Cloud Vision names and
// boxes come in; hazards in VoAI-core's `pathFrame` shape come out. One camera has no depth, so distance is
// worked out from where an object meets the floor and how the phone is tilted (design D5).
import Foundation

/// One object Cloud Vision found: its box in fractions of the photo, top left at 0, 0.
public struct PathObject: Decodable, Equatable, Sendable {
    public struct Box: Decodable, Equatable, Sendable {
        public var x, y, w, h: Double
        public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
    }
    public var name: String
    public var score: Double
    public var box: Box
    public init(name: String, score: Double, box: Box) { self.name = name; self.score = score; self.box = box }
}

/// A hazard as the core takes it (`assistant.pathFrame` in VoAI-core's docs/host-ports.md).
public struct PathHazard: Encodable, Equatable, Sendable {
    public var track: Int
    public var label: String?
    public var kind = "object"
    public var metres: Double
    public var plane = "body"
    public var side: String
    public var free: String?
    public var approaching = false
}

/// How the phone is held, from gravity in the phone's own axes (x right, y up, z out of the screen).
public struct PathPose: Equatable, Sendable {
    public var pitchDown: Double // radians the camera looks below level; negative is above
    public var upright: Bool

    static let limit = 35.0 * .pi / 180

    public init(pitchDown: Double, upright: Bool) {
        self.pitchDown = pitchDown
        self.upright = upright
    }

    /// Portrait, top up, camera within 35 degrees of level.
    public init(gravityX x: Double, y: Double, z: Double) {
        let length = (x * x + y * y + z * z).squareRoot()
        guard length > 0.5 else { self.init(pitchDown: 0, upright: false); return }
        // The rear camera looks along -z: its angle below level is the part of gravity along it.
        let down = asin(max(-1, min(1, -z / length)))
        let portrait = -y > abs(x) // the top of the phone is up, not on its side
        self.init(pitchDown: down, upright: portrait && abs(down) <= Self.limit)
    }
}

public enum PathGeometry {
    public static let holdHeight = 1.3 // metres: the phone at chest height (design D5)
    public static let corridorHalf = 0.5 // the walking corridor is 1 metre wide
    public static let maxMetres = 10.0 // past this, floor contact from one photo is too rough (D12)
    static let stepAside = 1.0 // how far beside the corridor a free side is looked for
    static let freeWidth = 0.6 // room needed to pass
    static let minScore = 0.5

    /// Boxes Cloud Vision draws around a whole group or a part of something it also names on its own.
    static let generic: Set<String> = [
        "furniture", "vehicle", "land vehicle", "wheel", "tire", "car tire", "auto part", "tableware", "kitchen appliance",
        "clothing", "footwear", "shoe", "top", "pants", "jeans", "shorts", "dress", "jacket", "hat", "handbag", "bag",
        "luggage & bags", "glasses", "sunglasses", "human face", "person part", "window", "building", "house",
    ]

    /// Names the core knows (obstacles.js in VoAI-core), longest first, so "street light" wins over "light".
    static let known = [
        "kitchen & dining room table", "coffee table", "street light", "traffic light", "parking meter", "fire hydrant",
        "traffic sign", "stop sign", "waste container", "potted plant", "person", "man", "woman", "boy", "girl", "child",
        "chair", "table", "desk", "bench", "couch", "sofa", "door", "stairs", "box", "bicycle", "motorcycle", "car", "van",
        "taxi", "bus", "truck", "dog", "cat", "cow", "cattle", "tree", "pole", "flowerpot", "houseplant", "suitcase", "wheelchair",
    ].sorted { $0.count > $1.count }

    /// The core's name for a Cloud Vision name: itself if the core knows it, else a known word inside it, else as it is.
    public static func coreName(_ name: String) -> String {
        let lower = name.lowercased()
        if lower == "kitchen & dining room table" { return "table" }
        if known.contains(lower) { return lower }
        let words = Set(lower.split(whereSeparator: { !$0.isLetter }).map(String.init))
        return known.first { !$0.contains(" ") && words.contains($0) } ?? lower
    }

    /// Hazards in the corridor, nearest first. `verticalFOV` is the photo's top-to-bottom view angle in radians and
    /// `aspect` its width over height. Tracks are left at 0 for `PathTracks` to fill in.
    public static func hazards(_ objects: [PathObject], pose: PathPose, verticalFOV: Double, aspect: Double) -> [PathHazard] {
        let kept = withoutGeneric(objects.filter { $0.score >= minScore })
        let focalY = 0.5 / tan(verticalFOV / 2) // in photo heights
        let focalX = focalY / aspect // in photo widths
        struct Placed { let object: PathObject; let metres, left, right: Double }
        let placed: [Placed] = kept.compactMap { object in
            let bottom = object.box.y + object.box.h
            guard bottom < 0.98 else { return nil } // cut off by the photo's edge: where it meets the floor is not seen
            let below = pose.pitchDown + atan((bottom - 0.5) / focalY)
            guard below > 1.0 * .pi / 180 else { return nil } // at or above the horizon: not standing on the floor in view
            let metres = holdHeight / tan(below)
            guard metres <= maxMetres else { return nil }
            let left = (object.box.x - 0.5) / focalX * metres
            let right = (object.box.x + object.box.w - 0.5) / focalX * metres
            return Placed(object: object, metres: metres, left: left, right: right)
        }
        return placed.filter { $0.right > -corridorHalf && $0.left < corridorHalf }
            .sorted { $0.metres < $1.metres }
            .map { hazard in
                let centre = (hazard.left + hazard.right) / 2
                // Everything at about the same distance can be in the way of a step aside.
                let near = placed.filter { abs($0.metres - hazard.metres) < 1.5 }
                return PathHazard(track: 0, label: coreName(hazard.object.name), metres: (hazard.metres * 10).rounded() / 10,
                                  side: centre < -0.2 ? "left" : centre > 0.2 ? "right" : "centre",
                                  free: freeSide(near.map { ($0.left, $0.right) }))
            }
    }

    /// The side the user can step to, past everything in `blocks` (lateral spans in metres), or nil.
    static func freeSide(_ blocks: [(Double, Double)]) -> String? {
        let inWay = blocks.filter { $0.1 > -corridorHalf && $0.0 < corridorHalf }
        guard let leftmost = inWay.map(\.0).min(), let rightmost = inWay.map(\.1).max() else { return nil }
        let reach = corridorHalf + stepAside
        // The open stretch beside the hazards, up to the next thing out there or the reach of a step aside.
        let rightEnd = blocks.filter { $0.0 >= rightmost }.map(\.0).min() ?? reach
        let leftEnd = blocks.filter { $0.1 <= leftmost }.map(\.1).max() ?? -reach
        let rightOpen = min(rightEnd, reach) - rightmost
        let leftOpen = leftmost - max(leftEnd, -reach)
        switch (leftOpen >= freeWidth, rightOpen >= freeWidth) {
        case (true, true): return rightOpen >= leftOpen ? "right" : "left"
        case (false, true): return "right"
        case (true, false): return "left"
        default: return nil
        }
    }

    /// A generic box ("Furniture") is dropped when most of it, or most of a named box, is shared with a named one.
    static func withoutGeneric(_ objects: [PathObject]) -> [PathObject] {
        let named = objects.filter { !generic.contains($0.name.lowercased()) }
        return objects.filter { object in
            guard generic.contains(object.name.lowercased()) else { return true }
            return !named.contains { overlap(object.box, $0.box) >= 0.6 }
        }
    }

    /// The shared area over the smaller box's area.
    static func overlap(_ a: PathObject.Box, _ b: PathObject.Box) -> Double {
        let w = max(0, min(a.x + a.w, b.x + b.w) - max(a.x, b.x))
        let h = max(0, min(a.y + a.h, b.y + b.h) - max(a.y, b.y))
        let smaller = min(a.w * a.h, b.w * b.h)
        return smaller > 0 ? w * h / smaller : 0
    }
}

/// The same hazard keeps its number from one photo to the next, so the core counts it once (crowded path,
/// repeat of a stop alert).
public struct PathTracks: Sendable {
    private var last: [PathHazard] = []
    private var next = 1

    public init() {}

    public mutating func number(_ hazards: [PathHazard]) -> [PathHazard] {
        var free = last
        let numbered = hazards.map { hazard -> PathHazard in
            var hazard = hazard
            let side = { (h: PathHazard) in h.side == "left" ? -1.0 : h.side == "right" ? 1.0 : 0 }
            if let i = free.indices.filter({ free[$0].label == hazard.label && abs(free[$0].metres - hazard.metres) < 2 && abs(side(free[$0]) - side(hazard)) <= 1 })
                .min(by: { abs(free[$0].metres - hazard.metres) < abs(free[$1].metres - hazard.metres) }) {
                hazard.track = free[i].track
                free.remove(at: i)
            } else {
                hazard.track = next
                next += 1
            }
            return hazard
        }
        last = numbered
        return numbered
    }
}

/// When a look ends (Watch window): 3 seconds after the last hazard, not before 2 seconds, at most 60.
/// A look held wrong the whole time gives up after 10 seconds.
public struct PathWindow: Sendable {
    public let started: Double
    public private(set) var lastHazard: Double?
    public private(set) var looked = false

    public init(at time: Double) { started = time }

    public mutating func photo(at time: Double, hazards: Int) {
        looked = true
        if hazards > 0 { lastHazard = time }
    }

    /// Whether the look is over at `time` (seconds).
    public func over(at time: Double) -> Bool {
        let age = time - started
        if age >= 60 { return true }
        guard looked else { return age >= 10 }
        return age >= 2 && time - (lastHazard ?? started) >= 3
    }
}

/// Walking, then standing still: at least 4 steps in 4 seconds, then no step for 1.2 seconds (Camera wakes only
/// when needed). Fed the phone's own acceleration, in g, about 50 times a second.
public struct StepWatch: Sendable {
    static let threshold = 0.12 // g above the resting level that counts as a footfall
    static let minGap = 0.3 // seconds between two steps
    private var steps: [Double] = []
    private var rising = false
    private var peak = 0.0

    public init() {}

    /// True once, at the moment the user stops after walking.
    public mutating func sample(at time: Double, acceleration: Double) -> Bool {
        if acceleration > Self.threshold {
            rising = true
            peak = max(peak, acceleration)
        } else if rising {
            rising = false
            peak = 0
            if time - (steps.last ?? -.infinity) >= Self.minGap { steps.append(time) }
        }
        steps.removeAll { time - $0 > 6 }
        guard let last = steps.last, time - last >= 1.2 else { return false }
        let walked = steps.filter { last - $0 <= 4 }.count >= 4
        if walked { steps.removeAll() }
        return walked
    }
}
