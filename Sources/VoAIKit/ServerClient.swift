// The server's API, contract version 1 (docs/api/contract.md in voice-for-eyes). Every call gives a value
// or a `ServerError` within the contract's waiting time; the caller has a fallback for each.
import Foundation

public enum ServerError: Error, Equatable {
    case notSetUp // built without a host or token
    case refused // 401: the token is not accepted
    case unavailable // offline, slow, or any other failure
    case reported(String) // the contract's { "error": code }
}

/// What the server can do. Fields this app does not use, and ones added later, are ignored.
public struct ServerStatus: Decodable, Equatable, Sendable {
    public var voice, agent, cloud, visionFallback: Bool
    public var textReader: String
    public static let nothing = ServerStatus(voice: false, agent: false, cloud: false, visionFallback: false, textReader: "device")
}

public struct ServerClient: Sendable {
    private let config: ServerConfig?
    private let session: URLSession

    public init(config: ServerConfig?, session: URLSession = URLSession(configuration: .ephemeral)) {
        self.config = config
        self.session = session
    }

    public func status() async throws -> ServerStatus {
        try decode(await send("/api/status", wait: .seconds(10)))
    }

    public func cloudKeyConfigured() async throws -> Bool {
        struct Reply: Decodable { let keyConfigured: Bool }
        let reply: Reply = try decode(await send("/api/cloud/status", wait: .seconds(10)))
        return reply.keyConfigured
    }

    /// `request` is the core's own `/api/agent` body, `mode` included.
    public func agent(_ request: Data) async throws -> Data {
        struct Mode: Decodable { let mode: String }
        let label = (try? JSONDecoder().decode(Mode.self, from: request))?.mode == "label"
        return try await send("/api/agent", body: request, wait: .milliseconds(label ? 12000 : 4500))
    }

    /// The reply as WAV bytes.
    public func speech(_ text: String, language: String, pace: Double = 1) async throws -> Data {
        struct Request: Encodable { let text, lang: String; let pace: Double }
        struct Reply: Decodable { let audio: Data }
        let body = try JSONEncoder().encode(Request(text: String(text.prefix(2500)), lang: language, pace: pace))
        let reply: Reply = try decode(await send("/api/tts", body: body, wait: .seconds(10)))
        return reply.audio
    }

    /// One or two JPEGs; the reply is `{ "pages": [...] }`.
    public func readText(images: [Data]) async throws -> Data {
        let body = try JSONEncoder().encode(["images": images.map { $0.base64EncodedString() }])
        return try await send("/api/ocr", body: body, wait: .seconds(12))
    }

    public func findPills(jpeg: Data) async throws -> Data {
        try await send("/api/vision/fallback", body: JSONEncoder().encode(["imageJpeg": jpeg.base64EncodedString()]), wait: .seconds(15))
    }

    /// The objects in one photo of the path (`POST /api/path`). Held to 2.5 seconds: a later answer is out of date.
    public func path(jpeg: Data, wait: Duration = .milliseconds(2500)) async throws -> [PathObject] {
        struct Reply: Decodable { let objects: [PathObject] }
        let reply: Reply = try decode(await send("/api/path", body: JSONEncoder().encode(["imageJpeg": jpeg.base64EncodedString()]), wait: wait))
        return reply.objects
    }

    /// `request` is the core's cloud request, with `imageJpeg` added for a scene.
    public func cloud(_ request: Data) async throws -> Data {
        try await send("/api/cloud", body: request, wait: .seconds(30))
    }

    /// Log entries, each a JSON object. Never pictures or audio. A lost entry is not worth an error.
    public func log(_ entries: [Data]) async {
        guard !entries.isEmpty else { return }
        let body = Data("{\"entries\":[".utf8) + Data(entries.prefix(50).joined(separator: Data(",".utf8))) + Data("]}".utf8)
        _ = try? await send("/api/log", body: body, wait: .seconds(10))
    }

    public func speechStream(language: String = "auto") throws -> SpeechStream {
        guard let config else { throw ServerError.notSetUp }
        return SpeechStream(task: session.webSocketTask(with: config.request("/ws/stt?language_code=\(language)", socket: true)))
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        do { return try JSONDecoder().decode(Value.self, from: data) } catch { throw ServerError.unavailable }
    }

    private func send(_ path: String, body: Data? = nil, wait: Duration) async throws -> Data {
        guard let config else { throw ServerError.notSetUp }
        var request = config.request(path)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await within(wait) { [session, request] in try await session.data(for: request) }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200, 204: break
        case 401: throw ServerError.refused
        default: throw ServerError.unavailable
        }
        struct Failure: Decodable { let error: String }
        if let failure = try? JSONDecoder().decode(Failure.self, from: data) { throw ServerError.reported(failure.error) }
        return data
    }

    /// The whole call, not each pause in it, is held to the waiting time.
    private func within<Value: Sendable>(_ wait: Duration, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask(operation: work)
            group.addTask { try await Task.sleep(for: wait); throw ServerError.unavailable }
            defer { group.cancelAll() }
            do { return try await group.next()! } catch { throw ServerError.unavailable }
        }
    }
}
