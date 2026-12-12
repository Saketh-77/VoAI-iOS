// The app. Everything it does is in the VoAIPhone and VoAIKit package targets.
import AppIntents
import SwiftUI
import VoAIPhone

@main
struct VoAIApp: App {
    var body: some Scene {
        WindowGroup { VoAIScreen() }
    }
}

// Here and not in a package, where Xcode would not find them without more setup (open-by-voice D1).
struct ReadMedicineIntent: AppIntent {
    static let title: LocalizedStringResource = "Read my medicine"
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        ReadRequest.pending = true
        return .result()
    }
}

struct VoAIShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ReadMedicineIntent(),
            phrases: ["Read my medicine with \(.applicationName)", "Check medicine in \(.applicationName)"],
            shortTitle: "Read my medicine",
            systemImageName: "pills")
    }
}
