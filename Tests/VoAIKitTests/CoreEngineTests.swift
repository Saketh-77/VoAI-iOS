// core-bridge: the released core, run as the app runs it.
import Foundation
import Testing
@testable import VoAIKit

private let vendor = Bundle.module.resourceURL!

struct WebAnswers: Decodable {
    struct Case: Decodable {
        let name: String
        let said: [[String]]
        let spoken: [String]
        let view: CoreView
    }
    let cases: [Case]
}

private func fixture() throws -> (WebAnswers, [[String: Any]]) {
    let data = try Data(contentsOf: vendor.appending(path: "Fixtures/web-answers.json"))
    let raw = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    return (try JSONDecoder().decode(WebAnswers.self, from: data), raw["cases"] as! [[String: Any]])
}

@Suite struct CoreEngineTests {
    @Test func sameAnswersAsTheWebApp() async throws {
        let (web, raw) = try fixture()
        #expect(web.cases.count >= 7)
        for (index, expected) in web.cases.enumerated() {
            let said = Record<String>(), views = Record<CoreView>()
            var ports = phone(label: object(raw[index]["capture"]!), said: said, views: views)
            if let count = raw[index]["count"] {
                let reply = object(count)
                ports.countTablets = { reply }
            }
            let engine = try CoreEngine(ports: ports)
            for utterance in expected.said { await engine.heard(utterance[0], utterance[1]) }
            #expect(said.all == expected.spoken, "\(expected.name)")
            #expect(views.all.last == expected.view, "\(expected.name)")
        }
    }

    @Test func everyHostFunctionInTheContractIsSupplied() throws {
        var ports = HostPorts()
        ports.countTablets = { Data() }
        ports.agent = { _ in nil }
        ports.haptic = { _, _ in }
        let engine = try CoreEngine(ports: ports)
        let script = try String(contentsOf: CoreEngine.resource("Vendor/voai-core.js"), encoding: .utf8)
        let asked = Set(script.matches(of: /\bports\.(\w+)/).map { String($0.1) })
        #expect(asked.count > 15)
        for name in asked.sorted() {
            #expect(engine.evaluate("typeof ports.\(name)") != "undefined", "ports.\(name)")
        }
    }

    @Test func anEndedSessionIsSilent() async throws {
        let said = Record<String>(), views = Record<CoreView>()
        let engine = try CoreEngine(ports: phone(said: said, views: views))
        await engine.heard("How many are left?")
        let before = (said.all.count, views.all.count)
        #expect(before.0 > 0)
        engine.end()
        engine.hear(Utterance("open settings"))
        engine.say("settings.sample")
        try await Task.sleep(for: .milliseconds(300))
        #expect(said.all.count == before.0)
        #expect(views.all.count == before.1)
    }

    @Test func cannotCountIsNullAndSaidAsSuch() async throws {
        let said = Record<String>()
        let engine = try CoreEngine(ports: phone(said: said))
        #expect(engine.evaluate("ports.countTablets") == "null")
        await engine.heard("How many are left?")
        #expect(said.all.last?.contains("count") == true, "\(said.all)")
        #expect(!said.all.contains { $0.contains("entire strip") }, "\(said.all)")
    }

    @Test func aFailingFunctionDoesNotStopTheApp() async throws {
        struct Broken: Error {}
        let said = Record<String>(), views = Record<CoreView>()
        var ports = phone(said: said, views: views)
        ports.capture = { _ in throw Broken() }
        let clock = Record<Bool>() // each look at the clock is a second later
        ports.now = { clock.add(true); return clock.all.count * 1000 }
        ports.say = { text, _, _ in said.add(text); throw Broken() }
        ports.cloud = { _ in throw Broken() }
        ports.cloudState = { CloudState(enabled: true, keyConfigured: true) }
        ports.agent = { _ in throw Broken() }
        ports.countTablets = { throw Broken() }
        let engine = try CoreEngine(ports: ports)
        for question in ["When does this expire?", "How many are left?", "What do you see around me?", "start over"] {
            await engine.heard(question)
        }
        #expect(!said.all.isEmpty)
        #expect(views.all.last?.screen == "1")
    }

    @Test func aSlowServerDoesNotBlockAndCanBeStopped() async throws {
        let said = Record<String>(), views = Record<CoreView>(), asked = Record<Bool>(), gate = Gate(), finished = Record<String>()
        var ports = phone(said: said, views: views)
        ports.agent = { _ in asked.add(true); await gate.pass(); return nil }
        let engine = try CoreEngine(ports: ports)
        engine.hear(Utterance("When does this expire?")) { finished.add("first") } // returns at once
        while asked.all.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await engine.heard("start over")
        #expect(finished.all.isEmpty, "handled while the first still waits")
        #expect(views.all.last?.screen == "1")
        await gate.open()
        while finished.all.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(said.all.isEmpty, "\(said.all)")
    }

    @Test func aSecondQuestionWaitsItsTurn() async throws {
        let said = Record<String>(), reads = Record<Bool>(), gate = Gate(), finished = Record<String>()
        var ports = phone(said: said)
        let label = strip(expiry: 2027, 2)
        ports.capture = { _ in
            let first = reads.all.isEmpty
            reads.add(true)
            if first { await gate.pass() }
            return label
        }
        let engine = try CoreEngine(ports: ports)
        engine.hear(Utterance("When does this expire?")) { finished.add("first") }
        while reads.all.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await engine.heard("What is this medicine?")
        await gate.open()
        while finished.all.isEmpty || said.all.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(said.all.count == 2, "\(said.all)")
        #expect(said.all.first?.contains("February 2027") == true, "\(said.all)")
        #expect(said.all.last?.contains("Dolo 650") == true, "\(said.all)")
    }

    @Test func vibrationCuesReachTheApp() async throws {
        let events = Record<String>()
        var ports = phone(label: strip(expiry: 2026, 8), said: events)
        ports.haptic = { name, _ in events.add("haptic \(name)") }
        let engine = try CoreEngine(ports: ports)
        await engine.heard("When does this expire?")
        #expect(events.all.first == "haptic expired", "\(events.all)")
    }

    @Test func theCoreVersionIsTheOneCommittedHere() throws {
        let version = try String(contentsOf: CoreEngine.resource("Vendor/VERSION"), encoding: .utf8)
        #expect(version == "v1.3.0\n")
    }
}
