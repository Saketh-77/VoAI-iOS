// The torch, on while a picture is being taken in a dim room (camera-and-reading D4).
import Foundation

@MainActor
public final class Light {
    private static let dim = 60.0 // mean brightness, 0 to 255; the core calls 35 and under dark
    private let brightness: () async -> Double?
    private let torch: (Bool) -> Void
    private let keep: () -> Bool // the torch was asked for at start, so it is left on
    private let settle: Duration // the camera's exposure follows the new light
    private let linger: Duration // the core often takes a further photo at once: no flicker between them
    private var lit = false
    private var users = 0
    private var off: Task<Void, Never>?

    public init(brightness: @escaping () async -> Double?, torch: @escaping (Bool) -> Void, keep: @escaping () -> Bool,
                settle: Duration = .milliseconds(400), linger: Duration = .seconds(5)) {
        self.brightness = brightness
        self.torch = torch
        self.keep = keep
        self.settle = settle
        self.linger = linger
    }

    /// Lights the room if it is dim, before `work` takes its pictures.
    public func during<T>(_ work: () async throws -> T) async rethrows -> T {
        off?.cancel()
        users += 1
        defer {
            users -= 1
            if users == 0, lit { off = Task { await self.darken() } }
        }
        if !lit, await brightness() ?? Self.dim < Self.dim {
            lit = true
            torch(true)
            try? await Task.sleep(for: settle)
        }
        return try await work()
    }

    private func darken() async {
        try? await Task.sleep(for: linger)
        guard !Task.isCancelled else { return }
        lit = false
        if !keep() { torch(false) }
    }

    /// The camera has stopped, and its torch with it.
    public func forget() {
        off?.cancel()
        lit = false
    }
}
