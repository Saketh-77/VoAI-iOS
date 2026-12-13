// Connects the core to the phone: supplies the host functions, listens, and holds what the screens show.
// It decides nothing about medicines; that is VoAI-core.
import Observation
import SwiftUI
import VoAIKit
#if canImport(UIKit)
import UIKit
#endif

/// What the core's queue reads at once, without waiting for the main thread.
private final class Shared: @unchecked Sendable {
    private let lock = NSLock()
    private var cloud = CloudState()
    var cloudState: CloudState {
        get { lock.withLock { cloud } }
        set { lock.withLock { cloud = newValue } }
    }
}

@MainActor @Observable
public final class AppModel {
    private static let quietSeconds = 120.0 // after this long unused, listening stops and the phone may lock (voice D2)

    public private(set) var view: CoreView?
    /// The phone is not held upright on the path screen right now.
    public private(set) var pathHeldWrong = false
    public private(set) var strings: [String: String] = [:]
    /// Keys of the core's screen text to show above the screen.
    public private(set) var notices: Set<String> = []
    public private(set) var listening = false
    /// Listening stopped after a quiet spell, until a tap.
    public private(set) var resting = false
    public private(set) var partial = ""
    /// While aiming, the way the medicine should move, for the arrow over the camera window (haptics D9).
    public private(set) var aimArrow: String?
    public private(set) var settings = AppSettings.load()
    public let camera = Camera()

    private let config = ServerConfig(info: Bundle.main.infoDictionary)
    private let server: ServerClient
    private let shared = Shared()
    private let speaker: Speaker
    private let listener = Listener()
    private let haptics: Haptics
    private let aim = AimGuide()
    private var working: Task<Void, Never>? // the cue while a label is read
    private var announcing = false // the voice is saying one of the app's own notes
    private var greeted = false
    private var askedAt: Date? // when the person's words arrived, until the app answers aloud
    private var readingSaid = false
    private var statusKnown = false
    private var engine: CoreEngine?
    private var status = ServerStatus.nothing
    private var sound: Task<Void, Never>? // passes the microphone to the stream
    private var lastHeard = Date()
    private var cameraOn = false
    private var opening = false // the microphone is being opened
    private var active = false
    private var logs: [Data] = []
    private var canCall = false

    @ObservationIgnored private lazy var link = SpeechLink(
        open: { [unowned self] language in try? server.speechStream(language: language) },
        heard: { [unowned self] in heard($0) },
        changed: { [unowned self] in streamChanged($0) })

    public init() {
        server = ServerClient(config: config)
        let haptics = Haptics()
        self.haptics = haptics
        speaker = Speaker(haptics: haptics)
        #if canImport(UIKit)
        canCall = UIApplication.shared.canOpenURL(URL(string: "tel:108")!)
        #endif
        startSession()
    }

    /// A new core on the home screen, with nothing remembered.
    private func startSession() {
        do {
            engine = try CoreEngine(ports: ports())
        } catch {
            engine = nil
            notices.insert("loadFailed")
        }
        view = nil
        strings = engine?.strings("en") ?? [:]
    }

    @ObservationIgnored private lazy var light = Light(
        brightness: { [unowned self] in
            guard let frame = await camera.frames(1).first else { return nil }
            return await Task.detached { level(frame) }.value
        },
        torch: { [unowned self] in camera.setTorch($0) },
        keep: { [unowned self] in settings.torchAtStart })

    /// The path camera, on the path screen only (obstacle-alerts).
    @ObservationIgnored private lazy var pathWatcher = PathWatcher(.init(
        camera: camera, engine: { [unowned self] in engine },
        cameraReady: { [unowned self] in active && cameraOn },
        keepTorch: { [unowned self] in settings.torchAtStart },
        heldWrong: { [unowned self] in if pathHeldWrong != $0 { pathHeldWrong = $0 } },
        log: { [unowned self] in record($0) }))

    /// The path screen's button words, in the reply language: the first of the core's own path sentences, so a
    /// press is the same event as saying it.
    public func pathWords(_ kind: String) -> String {
        let phrase = engine?.sentence("pathphrase.\(kind)", view?.lang ?? "en").split(separator: "|").first.map(String.init) ?? ""
        return phrase.prefix(1).uppercased() + phrase.dropFirst()
    }

    /// A path button: the same as saying its words, in the reply language (so Marathi is not taken for Hindi).
    public func pathPress(_ kind: String) {
        lastHeard = Date()
        if resting { wake() }
        engine?.hear(Utterance(pathWords(kind), sttLang: "\(view?.lang ?? "en")-IN"))
    }

    /// One of the core's sentences, for the path screen.
    public func sentence(_ id: String) -> String { engine?.sentence(id, view?.lang ?? "en") ?? "" }

    /// Runs while the app is on screen.
    public func run() async {
        // Set here and not in init: SwiftUI may build a model it never shows.
        ReadRequest.arrived = { [weak self] in Task { await self?.readIfAsked() } }
        LookRequest.arrived = { [weak self] in Task { await self?.lookIfAsked() } }
        guard engine != nil else { return }
        async let watching: Void = watchServer(server) { status in Task { @MainActor in self.apply(status) } }
        async let quiet: Void = holdScreenWhileUsed()
        async let logging: Void = sendLogs()
        _ = await (watching, quiet, logging)
    }

    // MARK: - coming and going

    public func appear() async {
        active = true
        lastHeard = Date()
        keepAwake(true)
        Listener.prepareAudio()
        cameraOn = await camera.start()
        if cameraOn { notices.remove("cameraDenied") } else { warn("cameraDenied") }
        if cameraOn, settings.torchAtStart { camera.setTorch(true) }
        listener.lost = { [weak self] in
            self?.resting = true
            self?.stopListening()
        }
        listener.resume() // after a call, the system may have stopped it
        if !resting { await listen() }
        await readIfAsked()
        await lookIfAsked()
    }

    /// Serves "What's ahead with VoAI": the same as saying "what's ahead" (obstacle-alerts).
    private func lookIfAsked() async {
        guard active, cameraOn, LookRequest.pending else { return }
        LookRequest.pending = false
        for _ in 0..<30 where !statusKnown { try? await Task.sleep(for: .milliseconds(100)) }
        guard active else { return }
        lastHeard = Date()
        engine?.hear(Utterance("what's ahead"))
    }

    /// Serves a shortcut's request once the camera is on: the same as the microphone button's question.
    private func readIfAsked() async {
        guard active, cameraOn, ReadRequest.pending else { return }
        ReadRequest.pending = false
        // A cold start asks the server what it can do; a read before the answer would not use it.
        for _ in 0..<30 where !statusKnown { try? await Task.sleep(for: .milliseconds(100)) }
        guard active, let question = strings["defaultQuestion"] else { return }
        lastHeard = Date()
        engine?.hear(Utterance(question, sttLang: "\(view?.lang ?? "en")-IN"))
    }

    /// The app has gone to the background: for the person it is closed, so the session ends.
    public func disappear() {
        active = false
        engine?.end()
        stopListening()
        link.setLanguage("auto")
        speaker.stop()
        stopHaptics()
        light.forget()
        pathWatcher.stop()
        camera.stop()
        cameraOn = false
        partial = ""
        resting = false
        greeted = false
        notices.formIntersection(["voiceUnavailable"])
        startSession()
        engine?.apply(status)
    }

    private func apply(_ status: ServerStatus) {
        self.status = status
        statusKnown = true
        engine?.apply(status)
        updateCloudState()
        if status.voice {
            notices.remove("voiceUnavailable")
            if active, !listening, !resting { Task { await self.listen() } }
        } else {
            notices.insert("voiceUnavailable")
        }
    }

    // MARK: - what the person does

    /// A tap anywhere starts listening again.
    public func wake() {
        lastHeard = Date()
        guard active, !listening else { return }
        Task { await listen() }
    }

    /// A button that stands for something said.
    public func command(_ words: String) {
        lastHeard = Date()
        if resting { wake() }
        engine?.hear(Utterance(words))
    }

    public func microphone() {
        if status.voice, !listening {
            Task { await listen() }
        } else if let question = strings["defaultQuestion"] {
            engine?.hear(Utterance(question, sttLang: "\(view?.lang ?? "en")-IN"))
        }
    }

    public func change(_ edit: (inout AppSettings) -> Void) {
        var next = settings
        edit(&next)
        // Cloud help can be switched on only when the server has its key; the core says so otherwise.
        if next.cloudHelp, !settings.cloudHelp, !status.cloud {
            next.cloudHelp = false
            engine?.allowCloud()
        }
        settings = next
        settings.save()
        updateCloudState()
    }

    public func hearSample() { engine?.say("settings.sample") }

    public func call(_ number: String) {
        #if canImport(UIKit)
        if let url = URL(string: "tel:\(number)") { UIApplication.shared.open(url) }
        #endif
    }

    // MARK: - listening

    private func listen() async {
        guard active, !listening, !opening, status.voice else { return }
        opening = true
        defer { opening = false }
        guard await Listener.allowed() else { return warn("micDenied") }
        notices.remove("micDenied")
        // The cue ends, then silence, then the microphone: the motor would be heard.
        cue("listening_on")
        await haptics.quiet()
        let (pieces, microphone) = AsyncStream.makeStream(of: Data.self, bufferingPolicy: .bufferingNewest(10))
        // The app may have been closed during the cue.
        guard active else { return }
        // A microphone that is not ready yet, as can happen just after opening, is tried again.
        var opened = listener.start(audio: { microphone.yield($0) })
        for _ in 1...3 where !opened {
            try? await Task.sleep(for: .milliseconds(500))
            guard active else { return }
            opened = listener.start(audio: { microphone.yield($0) })
        }
        guard opened else { return record(["stage": "speech", "outcome": "error", "code": "mic_failed"]) }
        // For a report of quiet replies: where the sound goes and how loud the phone is set.
        record(["stage": "speech", "detail": Listener.output()])
        let link = link
        sound = Task { for await piece in pieces { await link.send(audio: piece) } }
        link.listen()
        listening = true
        resting = false
        lastHeard = Date()
        // Said once a session, so a person who cannot see the screen knows it is ready. A shortcut's read speaks for itself.
        if !greeted, !ReadRequest.pending, !LookRequest.pending { engine?.say("app.ready") }
        greeted = true
    }

    private func stopListening() {
        guard listening else { return }
        listener.stop()
        sound?.cancel()
        link.stop()
        listening = false
        partial = ""
        cue("listening_off")
    }

    /// The stream is reopened by itself; the screen only says when it will not come back at once.
    private func streamChanged(_ state: SpeechLink.State) {
        switch state {
        case .listening:
            notices.remove("voiceUnavailable")
            record(["stage": "speech"])
        case .unavailable(let code):
            record(["stage": "speech", "outcome": "error", "code": code])
            notices.insert("voiceUnavailable")
            if ["key_not_set", "invalid_subscription_key"].contains(code) {
                stopListening()
                warn("voiceUnavailable")
            }
        }
    }

    private func heard(_ event: SpeechEvent) {
        guard let engine, active else { return }
        switch event {
        case .partial(let text):
            guard !engine.isEcho(text, of: speaker.audible) else { return }
            // The voice is not cut here: the core decides what cuts in and what waits its turn.
            haptics.stop()
            partial = text
            lastHeard = Date()
        case .final(let text, let language, let probability):
            // As the web app: an empty sentence is dropped only while the app is talking.
            guard !engine.isEcho(text, of: speaker.audible), !(speaker.speaking && text.trimmingCharacters(in: .whitespaces).isEmpty) else { return }
            partial = ""
            lastHeard = Date()
            askedAt = Date()
            engine.hear(Utterance(text, sttLang: language, probability: probability))
        case .begin, .error:
            break
        }
    }

    /// The screen is held awake while the app is in use. Left unused, the phone may lock as usual.
    private func holdScreenWhileUsed() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if speaker.speaking { lastHeard = Date() }
            // The path screen is used while walking, with no words for a long time: it stays on (obstacle-alerts).
            keepAwake(Date().timeIntervalSince(lastHeard) < Self.quietSeconds || view?.screen == "path")
        }
    }

    private func keepAwake(_ on: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    private func record(_ entry: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: entry) else { return }
        record(data)
    }

    private func record(_ entry: Data) {
        if logs.count < 200, let ready = logEntry(entry, at: Int(Date().timeIntervalSince1970 * 1000)) { logs.append(ready) }
    }

    /// The web page's "Reading the label…" is a status the screen reader reads out; here the app says it, so the
    /// seconds of work are not silent. It never cuts a sentence off.
    private func announceReading() {
        Task {
            guard active, !speaker.speaking, let text = strings["reading"] else { return }
            announcing = true
            _ = await say(text, view?.lang ?? "en", started: {})
            announcing = false
        }
    }

    /// Shows a screen sentence from the core and says it.
    private func warn(_ key: String) {
        notices.insert(key)
        guard let text = strings[key] else { return }
        let language = view?.lang ?? "en"
        Task { _ = await self.say(text, language, started: {}) }
    }

    // MARK: - host functions

    private func cue(_ name: String, _ count: Int? = nil) {
        guard let engine else { return }
        haptics.play(engine.pattern(name, count: count))
    }

    private func stopHaptics() {
        aim.cancel()
        working?.cancel()
        haptics.stop()
    }

    /// Vibrates to guide the hand, then lets the photo be taken.
    private func guideAim() async {
        guard Haptics.supported, cameraOn, let engine else { return }
        while active, speaker.speaking { try? await Task.sleep(for: .milliseconds(100)) }
        await aim.run(camera: camera, every: { engine.every($0) }, cue: { self.cue($0) }, lost: { engine.say("aim.hint") }, say: { engine.say($0) }, arrow: { self.aimArrow = $0 }, alive: { self.active })
    }

    /// Repeats until the reading is done.
    private func showWorking() {
        working?.cancel()
        guard Haptics.supported, let every = engine?.every("working") else { return }
        working = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int(every)))
                if !Task.isCancelled { cue("working") }
            }
        }
    }

    private func say(_ text: String, _ language: String, started: @escaping @Sendable () -> Void) async -> SpeechResult {
        let result = await speaker.say(text, language: language, rate: settings.speechRate, server: status.voice ? server : nil) { [weak self] in
            MainActor.assumeIsolated { self?.answered() } // the speaker calls this on the main thread
            started()
        }
        if result == .unspoken { notices.insert("noVoice") } else { notices.remove("noVoice") }
        return result
    }

    /// For the log: how long the person waited to hear something.
    private func answered() {
        guard let asked = askedAt else { return }
        askedAt = nil
        record(["stage": "answer", "durationMs": Int(Date().timeIntervalSince(asked) * 1000)])
    }

    private func photos() async throws -> Photos {
        guard cameraOn else { throw HostPorts.Unavailable() }
        let frames = await camera.frames()
        guard !frames.isEmpty else { throw HostPorts.Unavailable() }
        let server = server
        return await Task.detached { Photos(frames, server: server) }.value
    }

    private func capture(_ options: Data) async throws -> Data {
        try await light.during { try await read(options) }
    }

    private func read(_ options: Data) async throws -> Data {
        defer { camera.setZoom(1) } // aiming may have zoomed in for a far strip
        struct Options: Decodable { let cloud: Bool? }
        speaker.tone()
        lastHeard = Date()
        defer { notices.remove("reading") }
        let wanted = try? JSONDecoder().decode(Options.self, from: options)
        let clock = ContinuousClock(), aiming = clock.now
        if aimsBefore(screen: view?.screen, followUp: wanted?.cloud != nil) { await guideAim() }
        let started = clock.now
        let photos = try await photos()
        let taken = clock.now
        cue("captured")
        // Said after the photo, so it does not silence the aim cues.
        if view?.screen == "reading" {
            if !readingSaid { announceReading() }
            readingSaid = true
        } else if !["1", "1b", "5d"].contains(view?.screen ?? "1"), notices.insert("reading").inserted {
            announceReading()
        }
        showWorking()
        defer {
            working?.cancel()
            haptics.stop()
        }
        let useServer = wanted?.cloud ?? true
        guard let engine, let data = await engine.readLabel(photos, useServer: useServer && status.textReader == "google"),
              var seen = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw HostPorts.Unavailable() }
        seen["quality"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(photos.quality))
        seen["frontCamera"] = false
        // Where a read spends its time, for the server's log.
        func ms(_ span: Duration) -> Int { Int(span / .milliseconds(1)) }
        record(["stage": "capture", "durationMs": ms(clock.now - started), "detail": ["aimMs": ms(started - aiming), "picturesMs": ms(taken - started), "readMs": ms(clock.now - taken)]])
        return try JSONSerialization.data(withJSONObject: seen)
    }

    private func count() async throws -> Data {
        try await light.during {
            let photos = try await photos()
            guard let data = await engine?.countPills(photos) else { throw HostPorts.Unavailable() }
            return data
        }
    }

    private func cloud(_ request: Data) async throws -> Data {
        guard var body = try JSONSerialization.jsonObject(with: request) as? [String: Any] else { throw HostPorts.Unavailable() }
        if body["image"] as? Bool == true, let frame = await light.during({ await camera.frames(1).first }) {
            body["imageJpeg"] = jpeg(frame, maxWidth: 768, quality: 0.8)?.base64EncodedString()
        }
        body["image"] = nil
        return try await server.cloud(JSONSerialization.data(withJSONObject: body))
    }

    private func updateCloudState() {
        shared.cloudState = CloudState(enabled: settings.cloudHelp, keyConfigured: status.cloud, online: status != .nothing)
    }

    private func sendLogs() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            let batch = Array(logs.prefix(50))
            logs.removeFirst(batch.count)
            await server.log(batch)
        }
    }

    private func ports() -> HostPorts {
        var ports = HostPorts()
        let server = server, shared = shared, canCall = canCall
        // The core calls from its own queue; screen work goes to the main thread, in order.
        @Sendable func onMain(_ work: @escaping @MainActor () -> Void) { DispatchQueue.main.async { MainActor.assumeIsolated(work) } }
        ports.capture = { [weak self] options in
            guard let self else { throw HostPorts.Unavailable() }
            return try await self.capture(options)
        }
        ports.countTablets = { [weak self] in
            guard let self else { throw HostPorts.Unavailable() }
            return try await self.count()
        }
        ports.agent = { try await server.agent($0) }
        ports.say = { [weak self] text, language, started in await self?.say(text, language, started: started) ?? .unspoken }
        ports.stopSpeaking = { [weak self] in onMain { self?.speaker.stop() } }
        ports.setSpeechLanguage = { [weak self] code in
            onMain {
                self?.link.setLanguage(code)
            }
        }
        ports.cloud = { [weak self] request in
            guard let self else { throw HostPorts.Unavailable() }
            return try await self.cloud(request)
        }
        ports.cloudState = { shared.cloudState }
        ports.dial = { [weak self] number in
            if canCall { onMain { self?.call(number) } }
            return canCall
        }
        ports.onView = { [weak self] next in
            onMain {
                guard let self, self.active else { return } // a view still on its way from an ended session
                if next.lang != self.view?.lang { self.strings = self.engine?.strings(next.lang) ?? self.strings }
                if next.screen != "reading" { self.readingSaid = false }
                self.view = next
            }
        }
        ports.log = { [weak self] entry in onMain { self?.record(entry) } }
        ports.watchPath = { [weak self] mode in
            await MainActor.run { self?.pathWatcher.watch(mode) ?? false }
        }
        if Haptics.supported {
            ports.haptic = { [weak self] name, count in
                onMain {
                    guard let self else { return }
                    // A cue of the core's goes before its own sentence, which would cut off the app's note anyway.
                    if self.announcing { self.speaker.stop() }
                    self.cue(name, count)
                }
            }
            ports.stopHaptics = { [weak self] in onMain { self?.stopHaptics() } }
        }
        return ports
    }
}
