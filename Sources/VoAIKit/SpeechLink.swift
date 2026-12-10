// The speech stream, kept open the way the web app keeps it (web/js/io/stt.js): reopened without a sound
// when the server or the network drops it, and at once when the language changes.
import Foundation

public protocol SpeechConnection: AnyObject, Sendable {
    func events() -> AsyncStream<SpeechEvent>
    func send(audio: Data) async
    func end() async
}
extension SpeechStream: SpeechConnection {}

@MainActor
public final class SpeechLink {
    public enum State: Equatable, Sendable { case listening, unavailable(code: String) }
    private static let longestWait = 15

    private let open: @MainActor (String) -> (any SpeechConnection)?
    private let sleep: @Sendable (Duration) async -> Void
    private let heard: @MainActor (SpeechEvent) -> Void
    private let changed: @MainActor (State) -> Void
    private var connection: (any SpeechConnection)?
    private var reader: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var wanted = false // false while not listening: nothing is sent
    private var blocked: String? // a reason that reconnecting cannot fix
    private var wait = 1 // seconds
    private var language = "auto" // `te-IN` and so on once a language is known

    public init(open: @escaping @MainActor (String) -> (any SpeechConnection)?,
                sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
                heard: @escaping @MainActor (SpeechEvent) -> Void,
                changed: @escaping @MainActor (State) -> Void) {
        self.open = open
        self.sleep = sleep
        self.heard = heard
        self.changed = changed
    }

    public func listen() {
        wanted = true
        connect()
    }

    public func stop() {
        wanted = false
        close()
    }

    /// The language is fixed when a stream opens, so changing it opens a new stream. `code` is BCP-47.
    public func setLanguage(_ code: String) {
        guard code != language else { return }
        language = code
        guard wanted else { return }
        close()
        connect()
    }

    public func send(audio: Data) async {
        await connection?.send(audio: audio)
    }

    private func connect() {
        retry?.cancel()
        guard wanted, blocked == nil, connection == nil, let next = open(language) else { return }
        connection = next
        let events = next.events()
        reader = Task { [weak self] in
            for await event in events { self?.received(event) }
            self?.closed(next)
        }
    }

    private func received(_ event: SpeechEvent) {
        switch event {
        case .begin:
            wait = 1
            changed(.listening)
        case .error(let code, true):
            if ["key_not_set", "invalid_subscription_key"].contains(code) { blocked = code }
            changed(.unavailable(code: code))
        default:
            heard(event)
        }
    }

    private func closed(_ gone: any SpeechConnection) {
        guard connection === gone else { return }
        connection = nil
        guard wanted, blocked == nil else { return }
        // The server drops a silent stream every minute; only a stream that will not come back is worth saying.
        if wait > 1 { changed(.unavailable(code: "disconnected")) }
        let seconds = wait
        wait = min(wait * 2, Self.longestWait)
        retry = Task { [weak self, sleep] in
            await sleep(.seconds(seconds))
            if !Task.isCancelled { self?.connect() }
        }
    }

    private func close() {
        retry?.cancel()
        guard let closing = connection else { return }
        connection = nil
        let reading = reader
        Task {
            await closing.end()
            reading?.cancel()
        }
    }
}
