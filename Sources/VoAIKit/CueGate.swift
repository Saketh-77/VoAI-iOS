// When a vibration may play and when sound may start, so neither covers the other (haptics). Times in ms.
public struct CueGate: Sendable {
    private var speaking = false
    private var spokeUntil = -1_000_000
    private var buzzUntil = -1_000_000

    public init() {}

    public mutating func speechStarted() { speaking = true }

    public mutating func speechEnded(at now: Int) {
        speaking = false
        spokeUntil = now
    }

    /// How long to wait before a cue of `length`; `nil` while the app speaks, so the cue is dropped.
    public mutating func buzz(length: Int, at now: Int) -> Int? {
        guard !speaking else { return nil }
        let wait = max(0, spokeUntil + 150 - now)
        buzzUntil = now + wait + length
        return wait
    }

    public mutating func stopped(at now: Int) { buzzUntil = min(buzzUntil, now) }

    /// How long the microphone or the voice must still wait.
    public func soundWait(at now: Int) -> Int { max(0, buzzUntil + 120 - now) }
}
