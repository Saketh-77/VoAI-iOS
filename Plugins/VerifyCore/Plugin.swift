// Fails the build when the committed core is not the released one (core-bridge, "Damaged file").
import PackagePlugin
import Foundation

@main
struct VerifyCore: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
        let vendor = context.package.directoryURL.appending(path: "Sources/VoAIKit/Vendor").path(percentEncoded: false)
        return [.prebuildCommand(
            displayName: "Check the released core",
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", #"cd "$1" && /usr/bin/shasum -a 256 --ignore-missing -c SHA256SUMS"#, "sh", vendor],
            outputFilesDirectory: context.pluginWorkDirectoryURL.appending(path: "checked"))]
    }
}
