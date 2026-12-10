// The only things the app keeps between runs.
import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var speechRate = 1.0
    public var cloudHelp = false // off until the user turns it on
    public var alwaysListening = true
    public var torchAtStart = false
    public init() {}

    public static func load(from store: UserDefaults = .standard) -> AppSettings {
        store.data(forKey: "settings").flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
    }
    public func save(to store: UserDefaults = .standard) {
        store.set(try? JSONEncoder().encode(self), forKey: "settings")
    }
}
