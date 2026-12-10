// privacy-and-calls: what is kept and what is sent.
import Foundation
import Testing
@testable import VoAIKit

@Suite struct PrivacyTests {
    @Test func settingsAreKeptAndCloudHelpStartsOff() {
        let store = UserDefaults(suiteName: "voai-tests-\(UUID())")!
        var settings = AppSettings.load(from: store)
        #expect(!settings.cloudHelp)
        settings.cloudHelp = true
        settings.speechRate = 1.25
        settings.save(to: store)
        #expect(AppSettings.load(from: store) == settings)
    }

    @Test func logEntriesFitTheContract() throws {
        let sent = try #require(logEntry(Data(#"{"stage":"label","detail":{"name":"Dolo","expiry":{"year":2027,"month":2},"count":3}}"#.utf8), at: 5))
        let object = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        let detail = try #require(object["detail"] as? [String: Any])
        #expect(object["at"] as? Int == 5 && object["outcome"] as? String == "ok")
        #expect(detail["expiry"] is String && detail["count"] as? Int == 3)
        #expect(logEntry(Data("[]".utf8), at: 1) == nil)
    }
}
