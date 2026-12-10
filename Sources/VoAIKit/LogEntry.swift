// The core's log entries as the server's contract takes them: a time, and a flat `detail`.
import Foundation

public func logEntry(_ entry: Data, at milliseconds: Int) -> Data? {
    guard var object = try? JSONSerialization.jsonObject(with: entry) as? [String: Any], object["stage"] is String else { return nil }
    object["at"] = milliseconds
    object["outcome"] = object["outcome"] ?? "ok"
    if let detail = object["detail"] as? [String: Any] {
        var flat: [String: Any] = [:]
        for (key, value) in detail.sorted(by: { $0.key < $1.key }).prefix(20) {
            var value = value
            if value is [Any] || value is [String: Any], let text = try? JSONSerialization.data(withJSONObject: value) {
                value = String(decoding: text, as: UTF8.self)
            }
            flat[key] = (value as? String).map { String($0.prefix(500)) as Any } ?? value
        }
        object["detail"] = flat
    }
    return try? JSONSerialization.data(withJSONObject: object)
}
