import Foundation
@testable import VoAIKit

/// What happened, in order, from any thread.
final class Record<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []
    func add(_ value: Value) { lock.withLock { stored.append(value) } }
    var all: [Value] { lock.withLock { stored } }
}

/// Holds async work until the test lets it go.
actor Gate {
    private var opened = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func pass() async { if !opened { await withCheckedContinuation { waiting.append($0) } } }
    func open() { opened = true; waiting.forEach { $0.resume() }; waiting = [] }
}

extension CoreEngine {
    func heard(_ text: String, _ language: String = "en-IN") async {
        await withCheckedContinuation { done in hear(Utterance(text, sttLang: language)) { done.resume() } }
    }
}

func object(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }

/// A strip with a name and an expiry date, in the core's reading shape.
func strip(expiry year: Int, _ month: Int) -> Data {
    object([
        "reading": [
            "name": "Dolo 650", "ingredient": "paracetamol", "expiry": ["year": year, "month": month, "day": NSNull()], "dosage": NSNull(),
            "packCount": NSNull(), "warnings": [], "nutrition": [], "labelId": "DOLO650|\(year)-\(month)",
            "lines": [["text": "Dolo 650", "score": 0.99, "box": ["x": 500, "y": 300, "w": 250, "h": 60]]],
            "frame": ["width": 1280, "height": 720],
        ],
        "quality": ["sharpness": 300, "contrast": 60, "brightness": 120, "motion": 2],
    ])
}

/// A phone that works: reads `label`, speaks into `said`, and shows into `views`.
func phone(label: Data = strip(expiry: 2027, 2), said: Record<String>, views: Record<CoreView> = Record()) -> HostPorts {
    var ports = HostPorts()
    ports.capture = { _ in label }
    ports.say = { text, _, started in said.add(text); started(); return .end }
    // Long silences never end in a test, so no question is repeated.
    ports.sleep = { ms in if ms >= 8000 { try? await Task.sleep(for: .seconds(600)) } }
    ports.today = { Today(year: 2026, month: 11, day: 28) }
    ports.onView = { views.add($0) }
    return ports
}
