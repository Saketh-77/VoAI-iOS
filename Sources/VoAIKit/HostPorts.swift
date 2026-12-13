// What the app supplies to the core: one closure per function of VoAI-core's host contract.
// Values the core defines (readings, counts, requests) stay JSON, so Swift cannot drift from their shapes.
import Foundation

/// What the screen shows (`src/contract.js` in VoAI-core).
public struct CoreView: Codable, Equatable, Sendable {
    public struct Tiles: Codable, Equatable, Sendable {
        public var name, expiry, expiryPrinted, count: String?
    }
    public var screen: String
    public var lang: String
    public var asked: String?
    public var spoken: String
    public var tone: String
    public var tiles: Tiles?
    public var risk: Bool
    public var step: Int
    public var readable: String?
    public var direction: String?
    public var cue: String?
    public var attempt: Int
    public var attempts: Int
    public var countdown: Int?
    public var final: Bool
    public var dial: String?
    /// On the path screen only (obstacle-alerts).
    public var path: PathState?
}

/// The path screen's part of the View.
public struct PathState: Codable, Equatable, Sendable {
    public struct Nearest: Codable, Equatable, Sendable {
        public var name: String
        public var metres: Double
        public var tier, side: String
    }
    public var state: String // watching, resting, hold or paused
    public var nearest: Nearest?
    public var said: String?
}

/// One thing the user said.
public struct Utterance: Encodable, Sendable {
    public var text: String
    public var sttLang: String?
    public var probability: Double?
    public init(_ text: String, sttLang: String? = "en-IN", probability: Double? = 1) {
        self.text = text
        self.sttLang = sttLang
        self.probability = probability
    }
}

public enum SpeechResult: String, Sendable { case end, cancelled, unspoken }

public struct CloudState: Encodable, Sendable {
    public var enabled, keyConfigured, online: Bool
    public init(enabled: Bool = false, keyConfigured: Bool = false, online: Bool = true) {
        self.enabled = enabled
        self.keyConfigured = keyConfigured
        self.online = online
    }
}

public struct Today: Encodable, Sendable {
    public var year, month, day: Int
    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }
    public static func now() -> Today {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return Today(year: parts.year!, month: parts.month!, day: parts.day!)
    }
}

/// Every default answers "cannot": a new `HostPorts()` is a phone with no camera, voice or network.
/// A function that throws is reported to the core the way the contract allows, and the app carries on.
/// The closures that are not `async` are called on the core's queue and must return quickly.
public struct HostPorts: Sendable {
    public struct Unavailable: Error { public init() {} }

    public var capture: @Sendable (_ options: Data) async throws -> Data = { _ in throw Unavailable() }
    /// `nil` when pills cannot be counted.
    public var countTablets: (@Sendable () async throws -> Data)?
    /// The request is a `POST /api/agent` body. `nil` when there is no agent.
    public var agent: (@Sendable (_ request: Data) async throws -> Data?)?
    public var say: @Sendable (_ text: String, _ lang: String, _ onStart: @escaping @Sendable () -> Void) async throws -> SpeechResult = { _, _, _ in .unspoken }
    public var stopSpeaking: @Sendable () -> Void = {}
    public var setSpeechLanguage: @Sendable (_ code: String) -> Void = { _ in }
    public var cloud: @Sendable (_ request: Data) async throws -> Data = { _ in throw Unavailable() }
    public var cloudState: @Sendable () -> CloudState = { CloudState() }
    /// True when a call was started.
    public var dial: @Sendable (_ number: String) -> Bool = { _ in false }
    public var panel: @Sendable (_ command: String) -> Void = { _ in }
    /// Milliseconds, only ever rising.
    public var now: @Sendable () -> Int = { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }
    public var sleep: @Sendable (_ ms: Int) async -> Void = { try? await Task.sleep(for: .milliseconds($0)) }
    public var today: @Sendable () -> Today = { Today.now() }
    public var onView: @Sendable (CoreView) -> Void = { _ in }
    public var log: @Sendable (_ entry: Data) -> Void = { _ in }
    public var using: @Sendable (_ operation: String) -> Void = { _ in }
    /// `nil` on a device that cannot vibrate.
    public var haptic: (@Sendable (_ name: String, _ count: Int?) -> Void)?
    public var stopHaptics: @Sendable () -> Void = {}
    /// `'look'`, `'walk_on'` or `'walk_off'`; true once the path camera is watching. `nil` when the phone cannot check the path.
    public var watchPath: (@Sendable (_ mode: String) async -> Bool)?

    public init() {}
}
