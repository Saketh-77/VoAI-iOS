// server-client, against recorded replies. No request leaves the machine.
import Foundation
import Testing
@testable import VoAIKit

private let repository = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized

private let statusReply = #"{"voice":true,"cloud":true,"visionFallback":true,"textReader":"google","agent":true,"health":{"google":"ok"},"keys":{},"countKey":"openrouter","something_new":7}"#

/// Answers every request from `reply`, and keeps what was asked.
final class Stub: URLProtocol, @unchecked Sendable {
    static let asked = Record<URLRequest>()
    nonisolated(unsafe) static var reply: @Sendable (URLRequest) -> (Int, String)? = { _ in (200, "{}") }

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Stub.asked.add(request)
        guard let (status, body) = Stub.reply(request) else { return } // never answers
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private let config = ServerConfig(host: "server.example", token: "secret-token")
private func client() -> ServerClient { ServerClient(config: config, session: Stub.session) }

@Suite(.serialized) struct ServerTests {
    @Test func tokenIsSentOnEveryRouteAndTheSpeechStream() async throws {
        let before = Stub.asked.all.count
        Stub.reply = { request in
            switch request.url!.path {
            case "/api/status": (200, statusReply)
            case "/api/cloud/status": (200, #"{"keyConfigured":true}"#)
            case "/api/tts": (200, #"{"audio":"UklGRg=="}"#)
            default: (200, #"{"say":"hello","pages":[]}"#)
            }
        }
        let server = client()
        _ = try await server.status()
        _ = try await server.cloudKeyConfigured()
        _ = try await server.agent(Data(#"{"mode":"decide","lang":"en"}"#.utf8))
        #expect(try await server.speech("hello", language: "en") == Data("RIFF".utf8))
        _ = try await server.readText(images: [Data([1])])
        _ = try await server.findPills(jpeg: Data([1]))
        _ = try await server.cloud(Data("{}".utf8))
        await server.log([Data(#"{"at":1,"stage":"label","outcome":"ok"}"#.utf8)])
        let asked = Array(Stub.asked.all.dropFirst(before))
        #expect(asked.map(\.url!.path) == ["/api/status", "/api/cloud/status", "/api/agent", "/api/tts", "/api/ocr", "/api/vision/fallback", "/api/cloud", "/api/log"])
        #expect(asked.allSatisfy { $0.url!.scheme == "https" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token" })
        let socket = try server.speechStream(language: "te-IN").task.originalRequest!
        #expect(socket.url!.absoluteString.hasSuffix("/ws/stt?language_code=te-IN"))
        #expect(["wss", "https"].contains(socket.url!.scheme!))
        #expect(socket.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token")
    }

    @Test func unknownFieldsAndEventsAreIgnored() async throws {
        Stub.reply = { _ in (200, statusReply) }
        #expect(try await client().status() == ServerStatus(voice: true, agent: true, cloud: true, visionFallback: true, textReader: "google"))
        #expect(SpeechEvent.parse(#"{"event":"something.new","x":1}"#) == nil)
        #expect(SpeechEvent.parse(#"{"event":"session.begin","extra":true}"#) == .begin)
        #expect(SpeechEvent.parse(#"{"event":"transcript.final","text":"hi","language":"hi-IN","base_language":"te-IN","language_confidence":0.9}"#) == .final(text: "hi", language: "te-IN", probability: 0.9))
        #expect(SpeechEvent.parse(#"{"event":"error","code":"key_not_set","is_fatal":true,"message":"x"}"#) == .error(code: "key_not_set", isFatal: true))
        #expect(SpeechStream.message(audio: Data([0, 1])) == #"{"event":"audio_input","audio":"AAE="}"#)
    }

    @Test func statusIsAskedAtStartAndWhenTheNetworkReturns() async throws {
        let before = Stub.asked.all.count
        Stub.reply = { _ in (200, statusReply) }
        let (online, network) = AsyncStream.makeStream(of: Bool.self)
        for state in [true, true, false, true] { network.yield(state) }
        network.finish()
        let applied = Record<ServerStatus>()
        await watchServer(client(), online: online) { applied.add($0) }
        #expect(applied.all.map(\.agent) == [true, false, true])
        #expect(Stub.asked.all.count - before == 2)
    }

    @Test func aServerMissedAtStartIsAskedAgain() async {
        let before = Stub.asked.all.count
        Stub.reply = { _ in Stub.asked.all.count - before < 3 ? (500, "") : (200, statusReply) }
        let (online, network) = AsyncStream.makeStream(of: Bool.self)
        network.yield(true)
        network.finish()
        let applied = Record<ServerStatus>()
        await watchServer(client(), online: online, waits: [.milliseconds(1), .milliseconds(1), .milliseconds(1)]) { applied.add($0) }
        #expect(applied.all.map(\.voice) == [false, true])
        #expect(Stub.asked.all.count - before == 3)
    }

    @Test func whatTheServerCannotDoIsTurnedOff() async throws {
        var ports = phone(said: Record())
        ports.agent = { _ in nil }
        ports.countTablets = { Data() }
        let engine = try CoreEngine(ports: ports)
        engine.apply(.nothing)
        #expect(engine.evaluate("ports.agent") == "null")
        #expect(engine.evaluate("ports.countTablets") == "null")
        engine.apply(ServerStatus(voice: true, agent: true, cloud: true, visionFallback: true, textReader: "google"))
        #expect(engine.evaluate("typeof ports.countTablets") == "function")
        #expect(engine.evaluate("typeof ports.agent.decide") == "function")
    }

    @Test func failuresAreToldApart() async throws {
        func failure(_ status: Int, _ body: String) async -> ServerError? {
            Stub.reply = { _ in (status, body) }
            do { _ = try await client().speech("hi", language: "en"); return nil } catch { return error as? ServerError }
        }
        #expect(await failure(401, "") == .refused)
        #expect(await failure(500, "") == .unavailable)
        #expect(await failure(200, #"{"error":"rate_limited"}"#) == .reported("rate_limited"))
        #expect(await failure(200, "not json") == .unavailable)
    }

    @Test func aSlowCallIsGivenUpAfterItsWaitingTime() async throws {
        Stub.reply = { _ in nil }
        let started = ContinuousClock.now
        await #expect(throws: ServerError.unavailable) { try await client().agent(Data(#"{"mode":"decide"}"#.utf8)) }
        let waited = ContinuousClock.now - started
        #expect(waited >= .milliseconds(4500) && waited < .seconds(7), "\(waited)")
    }

    @Test func withoutATokenNothingIsCalled() async throws {
        let before = Stub.asked.all.count
        for config in [ServerConfig(host: "server.example", token: ""), ServerConfig(host: "server.example", token: "$(VOAI_APP_TOKEN)"), ServerConfig(info: ["VOAI_SERVER_HOST": "server.example"])] {
            #expect(config == nil)
            await #expect(throws: ServerError.notSetUp) { try await ServerClient(config: config, session: Stub.session).status() }
        }
        #expect(Stub.asked.all.count == before)
    }

    @Test func theHostIsInOneFileAndNoTokenIsCommitted() throws {
        let git = Process(), output = Pipe()
        git.executableURL = URL(filePath: "/usr/bin/git")
        git.arguments = ["-C", repository.path(percentEncoded: false), "ls-files", "--cached", "--others", "--exclude-standard"]
        git.standardOutput = output
        try git.run()
        let files = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
        let server = try String(contentsOf: repository.appending(path: "Config/Server.xcconfig"), encoding: .utf8)
        let host = try #require(server.firstMatch(of: /(?m)^VOAI_SERVER_HOST = (\S+)$/)).1
        // The token this Mac builds with, if it has one, must be in no file git would take.
        let secrets = try? String(contentsOf: repository.appending(path: "Config/Secrets.xcconfig"), encoding: .utf8)
        let token = secrets?.firstMatch(of: /(?m)^VOAI_APP_TOKEN = (\S+)$/)?.1
        var withHost: [String] = []
        for file in files {
            guard let text = try? String(contentsOf: repository.appending(path: String(file)), encoding: .utf8) else { continue }
            if text.contains(host) { withHost.append(String(file)) }
            let assigned = text.firstMatch(of: /(?m)^VOAI_APP_TOKEN *= *\S/) != nil
            let copied = token.map { text.contains($0) } ?? false
            #expect(!assigned && !copied, "a token in \(file)")
        }
        #expect(withHost == ["Config/Server.xcconfig"])
    }

    @Test func aReleaseBuildCarriesNoToken() throws {
        let project = try String(contentsOf: repository.appending(path: "App/VoAI.xcodeproj/project.pbxproj"), encoding: .utf8)
        // The app target's own Release settings, which win over the token read from Secrets.xcconfig.
        let release = try #require(project.firstMatch(of: /A10000000000000000000014 \/\* Release \*\/ = \{[^}]*\}/)).0
        #expect(release.contains(#"VOAI_APP_TOKEN = "";"#))
    }

    /// Against the real server, only when asked: VOAI_LIVE_TOKEN=... ./scripts/test.sh --filter live
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOAI_LIVE_TOKEN"] != nil))
    func live() async throws {
        let file = try String(contentsOf: repository.appending(path: "Config/Server.xcconfig"), encoding: .utf8)
        let host = try #require(file.firstMatch(of: /(?m)^VOAI_SERVER_HOST = (\S+)$/)).1
        let server = ServerClient(config: ServerConfig(host: String(host), token: ProcessInfo.processInfo.environment["VOAI_LIVE_TOKEN"]))
        let status = try await server.status()
        print("live status: \(status)")
        var first: SpeechEvent?
        for await event in try server.speechStream(language: "en-IN").events() { first = event; break }
        #expect(first == .begin)
        let refused = ServerClient(config: ServerConfig(host: String(host), token: "wrong"))
        await #expect(throws: ServerError.refused) { try await refused.status() }
    }
}
