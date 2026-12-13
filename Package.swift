// swift-tools-version: 6.0
// The parts of the app that need no iPhone, so they build and test on any Mac. The app target links this.
import PackageDescription

let package = Package(
    name: "VoAIKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "VoAIPhone", targets: ["VoAIPhone"])],
    targets: [
        .target(name: "VoAIKit", resources: [.copy("Vendor"), .copy("Bridge.js")], plugins: ["VerifyCore"]),
        // Camera, microphone, speaker, vibration and screens. Older concurrency rules: Apple's audio and camera types predate them.
        .target(name: "VoAIPhone", dependencies: ["VoAIKit"], resources: [.copy("Models")], swiftSettings: [.swiftLanguageMode(.v5)]),
        .plugin(name: "VerifyCore", capability: .buildTool()),
        .testTarget(name: "VoAIKitTests", dependencies: ["VoAIKit"], resources: [.copy("Fixtures")]),
    ]
)
