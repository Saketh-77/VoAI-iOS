// Runs the released core in JavaScriptCore. One serial queue owns the JavaScript context; Swift work happens
// off it and comes back to it, so a slow camera or server never blocks the screen.
import Foundation
import JavaScriptCore

public final class CoreEngine: @unchecked Sendable {
    public struct ScriptError: Error, CustomStringConvertible { public let description: String }

    private let queue = DispatchQueue(label: "voai.core")
    private let ports: HostPorts
    // Touched only on `queue`.
    private var context: JSContext!
    private var bridge: JSValue!
    private var assistant: JSValue!
    private var ended = false

    private typealias Get = @convention(block) (String, String) -> String?
    private typealias Call = @convention(block) (String, String, JSValue, JSValue) -> Void
    /// A JavaScript value carried across threads, used again only on `queue`.
    private struct Held: @unchecked Sendable { let value: JSValue }

    public init(ports: HostPorts, language: String = "en") throws {
        self.ports = ports
        try queue.sync {
            context = JSContext()
            var failure: String?
            context.exceptionHandler = { _, error in failure = error?.toString() }
            context.evaluateScript(try Self.script("Vendor/voai-core.js"))
            let make = context.evaluateScript(try Self.script("Bridge.js"))
            bridge = make?.call(withArguments: [natives()])
            bridge?.invokeMethod("canCount", withArguments: [ports.countTablets != nil])
            bridge?.invokeMethod("hasAgent", withArguments: [ports.agent != nil])
            bridge?.invokeMethod("canVibrate", withArguments: [ports.haptic != nil])
            bridge?.invokeMethod("canWatchPath", withArguments: [ports.watchPath != nil])
            assistant = context.objectForKeyedSubscript("VoAICore")?.objectForKeyedSubscript("createAssistant")?
                .call(withArguments: [bridge.objectForKeyedSubscript("ports")!, ["lang": language]])
            if let failure { throw ScriptError(description: failure) }
            context.exceptionHandler = { [ports] _, error in
                ports.log(Self.json(["stage": "core", "outcome": "error", "code": String((error?.toString() ?? "").prefix(120))]))
            }
        }
    }

    /// The session is over: the core can reach nothing on the phone from now on.
    public func end() {
        queue.sync { ended = true }
    }

    /// Passes on what the user said. Returns at once; `done` runs when the core has finished with it.
    public func hear(_ utterance: Utterance, done: (@Sendable () -> Void)? = nil) {
        guard let data = try? JSONEncoder().encode(utterance) else { return }
        run("hear", done: done) { context in [context.objectForKeyedSubscript("JSON").invokeMethod("parse", withArguments: [String(decoding: data, as: UTF8.self)])!] }
    }

    /// Speaks one of the core's fixed sentences, such as `settings.sample`.
    public func say(_ id: String, done: (@Sendable () -> Void)? = nil) {
        run("say", done: done) { _ in [id] }
    }

    /// The user switched cloud help on.
    public func allowCloud(done: (@Sendable () -> Void)? = nil) {
        run("allowCloud", done: done) { _ in [] }
    }

    /// One processed look at the path: `{ t, why, hazards, source, limits }` (VoAI-core docs/host-ports.md).
    public func pathFrame(_ frame: Data, done: (@Sendable () -> Void)? = nil) {
        run("pathFrame", done: done) { context in [context.objectForKeyedSubscript("JSON").invokeMethod("parse", withArguments: [String(decoding: frame, as: UTF8.self)])!] }
    }

    /// A look at the path has ended: `{ why, reason }`.
    public func pathEnd(_ end: Data, done: (@Sendable () -> Void)? = nil) {
        run("pathEnd", done: done) { context in [context.objectForKeyedSubscript("JSON").invokeMethod("parse", withArguments: [String(decoding: end, as: UTF8.self)])!] }
    }

    /// One of the core's sentences, such as `path.hold`, in a reply language that has been loaded (else English).
    public func sentence(_ id: String, _ language: String) -> String {
        queue.sync {
            let core = context.objectForKeyedSubscript("VoAICore")!
            return core.invokeMethod("render", withArguments: [["id": id], language])?.toString() ?? ""
        }
    }

    /// What the server can do changes while the app runs.
    public func apply(_ status: ServerStatus) {
        queue.async {
            self.bridge.invokeMethod("canCount", withArguments: [status.visionFallback && self.ports.countTablets != nil])
            self.bridge.invokeMethod("hasAgent", withArguments: [status.agent && self.ports.agent != nil])
        }
    }

    private typealias Ask = @convention(block) (String, String, JSValue) -> Void

    /// What the pictures say, by the core's rules: `{ reading, copies }`.
    public func readLabel(_ pictures: any Pictures, useServer: Bool) async -> Data? {
        await combine("readLabel", pictures, reader: useServer ? "google" : "device")
    }

    /// The pill count by the core's agreement rule.
    public func countPills(_ pictures: any Pictures) async -> Data? {
        await combine("countPills", pictures, reader: "")
    }

    private func combine(_ method: String, _ pictures: any Pictures, reader: String) async -> Data? {
        await withCheckedContinuation { (done: CheckedContinuation<Data?, Never>) in
            queue.async { [weak self] in
                guard let self else { return done.resume(returning: nil) }
                let ask: Ask = { [weak self] name, json, resolve in
                    let resolve = Held(value: resolve)
                    Task {
                        let reply = await Self.answer(name, Data(json.utf8), from: pictures)
                        self?.queue.async { _ = resolve.value.call(withArguments: [reply.map { String(decoding: $0, as: UTF8.self) } ?? NSNull()]) }
                    }
                }
                let succeeded: @convention(block) (JSValue) -> Void = { [weak self] value in
                    let json = self?.context.objectForKeyedSubscript("JSON").invokeMethod("stringify", withArguments: [value])?.toString()
                    done.resume(returning: json.map { Data($0.utf8) })
                }
                let failed: @convention(block) (JSValue) -> Void = { _ in done.resume(returning: nil) }
                let shot: [String: Any] = ["count": pictures.count, "width": pictures.width, "height": pictures.height, "reader": reader]
                let result = self.bridge.invokeMethod(method, withArguments: [shot, ask])
                result?.invokeMethod("then", withArguments: [succeeded, failed])
            }
        }
    }

    private static func answer(_ name: String, _ data: Data, from pictures: any Pictures) async -> Data? {
        let value = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        switch name {
        case "pages": return await pictures.pages(value as? [Int] ?? [])
        case "lines":
            let request = value as? [String: Int] ?? [:]
            return await pictures.lines(request["index"] ?? 0, turn: request["turn"] ?? 0)
        case "pills": return await pictures.pills(value as? Int ?? 0)
        default: return nil
        }
    }

    /// The screen text for a language, from the core.
    public func strings(_ language: String) -> [String: String] {
        queue.sync {
            let all = context.objectForKeyedSubscript("VoAICore").objectForKeyedSubscript("strings")!
            let chosen = all.objectForKeyedSubscript(language)
            let table = (chosen?.isUndefined == false ? chosen : all.objectForKeyedSubscript("en"))?.toDictionary() ?? [:]
            return table.reduce(into: [:]) { result, entry in if let key = entry.key as? String, let text = entry.value as? String { result[key] = text } }
        }
    }

    public struct Pulse: Decodable, Equatable, Sendable { public let ms, pauseMs, strength: Double }

    /// The pulses of a cue (`patternOf` in VoAI-core); empty when there is no such cue.
    public func pattern(_ name: String, count: Int? = nil) -> [Pulse] { patternOf(name, count)?.pulses ?? [] }

    /// How often a cue that repeats is played again, in ms.
    public func every(_ name: String) -> Double? { patternOf(name, nil)?.everyMs }

    private struct Pattern: Decodable {
        let pulses: [Pulse]
        let everyMs: Double?
    }

    private func patternOf(_ name: String, _ count: Int?) -> Pattern? {
        queue.sync {
            let core = context.objectForKeyedSubscript("VoAICore")!
            let value = core.invokeMethod("patternOf", withArguments: [name, count ?? NSNull()])
            let json = context.objectForKeyedSubscript("JSON").invokeMethod("stringify", withArguments: [value!])?.toString() ?? "null"
            return try? JSONDecoder().decode(Pattern.self, from: Data(json.utf8))
        }
    }

    /// Whether what the microphone heard is the app's own voice.
    public func isEcho(_ heard: String, of speaking: String) -> Bool {
        queue.sync { context.objectForKeyedSubscript("VoAICore").invokeMethod("isEcho", withArguments: [heard, speaking]).toBool() }
    }

    /// For tests: the value of a JavaScript expression, with `ports` in scope.
    func evaluate(_ expression: String) -> String {
        queue.sync {
            context.evaluateScript("(ports) => String(\(expression))").call(withArguments: [bridge.objectForKeyedSubscript("ports")!]).toString()
        }
    }

    private func run(_ method: String, done: (@Sendable () -> Void)?, arguments: @escaping @Sendable (JSContext) -> [Any]) {
        queue.async {
            let finished: @convention(block) () -> Void = { done?() }
            let result = self.assistant.invokeMethod(method, withArguments: arguments(self.context))
            result?.invokeMethod("then", withArguments: [finished, finished])
        }
    }

    private func natives() -> [String: Any] {
        let get: Get = { [weak self] name, json in self?.get(name, json) }
        let call: Call = { [weak self] name, json, resolve, onStart in self?.call(name, json, Held(value: resolve), Held(value: onStart)) }
        return ["get": get, "call": call]
    }

    private func get(_ name: String, _ json: String) -> String? {
        guard !ended else { return nil }
        let data = Data(json.utf8)
        func argument<T: Decodable>(_: T.Type) -> T? { try? JSONDecoder().decode(T.self, from: data) }
        switch name {
        case "stopSpeaking": ports.stopSpeaking()
        case "setSpeechLanguage": if let code = argument(String.self) { ports.setSpeechLanguage(code) }
        case "cloudState": return Self.encoded(ports.cloudState())
        case "today": return Self.encoded(ports.today())
        case "now": return Self.encoded(ports.now())
        case "dial": return Self.encoded(argument(String.self).map(ports.dial) ?? false)
        case "panel": if let command = argument(String.self) { ports.panel(command) }
        case "onView": if let view = argument(CoreView.self) { ports.onView(view) } else { ports.log(Self.json(["stage": "view", "outcome": "error"])) }
        case "log": ports.log(data)
        case "using": if let operation = argument(String.self) { ports.using(operation) }
        case "haptic":
            struct Cue: Decodable { let name: String; let count: Int? }
            if let cue = argument(Cue.self) { ports.haptic?(cue.name, cue.count) }
        case "stopHaptics": ports.stopHaptics()
        default: break
        }
        return nil
    }

    private func call(_ name: String, _ json: String, _ resolve: Held, _ onStart: Held) {
        guard !ended else { return } // never answered: the old core stops here
        let ports = ports
        let data = Data(json.utf8)
        // `nil` becomes the contract's answer for "could not" (Bridge.js).
        let work: @Sendable () async -> String?
        switch name {
        case "sleep":
            work = { await ports.sleep((try? JSONDecoder().decode(Int.self, from: data)) ?? 0); return nil }
        case "capture":
            work = {
                if let seen = try? await ports.capture(data) { return String(decoding: seen, as: UTF8.self) }
                // The core reads again until its time is up: a camera that fails at once must not spin it.
                await ports.sleep(500)
                return nil
            }
        case "countTablets":
            work = { (try? await ports.countTablets?()).flatMap { $0 }.map { String(decoding: $0, as: UTF8.self) } }
        case "agent":
            work = { (try? await ports.agent?(data)).flatMap { $0 }.map { String(decoding: $0, as: UTF8.self) } }
        case "cloud":
            work = { (try? await ports.cloud(data)).map { String(decoding: $0, as: UTF8.self) } }
        case "watchPath":
            let mode = (try? JSONDecoder().decode(String.self, from: data)) ?? ""
            work = { Self.encoded(await ports.watchPath?(mode) ?? false) }
        case "say":
            struct Speech: Decodable { let text, lang: String }
            guard let speech = try? JSONDecoder().decode(Speech.self, from: data) else { work = { nil }; break }
            let started: @Sendable () -> Void = { [weak self] in self?.queue.async { _ = onStart.value.call(withArguments: []) } }
            work = { (try? await ports.say(speech.text, speech.lang, started)).map { Self.encoded($0.rawValue) } }
        default:
            work = { nil }
        }
        Task { [weak self] in
            let reply = await work()
            self?.queue.async { _ = resolve.value.call(withArguments: [reply ?? NSNull()]) }
        }
    }

    /// The released core's files, as built into the app.
    static func resource(_ path: String) -> URL { Bundle.module.resourceURL!.appending(path: path) }
    private static func script(_ path: String) throws -> String {
        try String(contentsOf: resource(path), encoding: .utf8)
    }
    private static func encoded(_ value: some Encodable) -> String {
        String(decoding: (try? JSONEncoder().encode(value)) ?? Data("null".utf8), as: UTF8.self)
    }
    private static func json(_ object: [String: String]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }
}
