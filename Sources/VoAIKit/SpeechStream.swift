// `WS /ws/stt`: microphone audio in, transcripts out.
import Foundation

public enum SpeechEvent: Equatable, Sendable {
    case begin
    case partial(String)
    /// One utterance, with the language and how sure the server is of it.
    case final(text: String, language: String?, probability: Double?)
    /// `isFatal`: do not reconnect.
    case error(code: String, isFatal: Bool)

    /// `nil` for events this app does not know.
    static func parse(_ message: String) -> SpeechEvent? {
        struct Message: Decodable {
            let event: String
            let text, language, base_language, code: String?
            let language_confidence: Double?
            let is_fatal: Bool?
        }
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(message.utf8)) else { return nil }
        switch message.event {
        case "session.begin": return .begin
        case "transcript.partial": return message.text.map(SpeechEvent.partial)
        case "transcript.final":
            return message.text.map { .final(text: $0, language: message.base_language ?? message.language, probability: message.language_confidence) }
        case "error": return .error(code: message.code ?? "unavailable", isFatal: message.is_fatal ?? false)
        default: return nil
        }
    }
}

public final class SpeechStream: Sendable {
    let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) { self.task = task }

    /// Opens the stream. It ends when the server closes it or the network fails.
    public func events() -> AsyncStream<SpeechEvent> {
        task.resume()
        return AsyncStream { continuation in
            let reader = Task { [task] in
                while let message = try? await task.receive() {
                    if case .string(let text) = message, let event = SpeechEvent.parse(text) { continuation.yield(event) }
                }
                continuation.finish()
            }
            continuation.onTermination = { [task] _ in
                reader.cancel()
                task.cancel(with: .goingAway, reason: nil)
            }
        }
    }

    /// About 100 ms of 16-bit, 16 kHz mono PCM.
    public func send(audio: Data) async {
        try? await task.send(.string(Self.message(audio: audio)))
    }

    /// No more audio.
    public func end() async {
        try? await task.send(.string(#"{"event":"end"}"#))
    }

    static func message(audio: Data) -> String {
        "{\"event\":\"audio_input\",\"audio\":\"\(audio.base64EncodedString())\"}"
    }
}
