// What the server can do is asked at start and again each time the network returns.
import Foundation
import Network

/// The network, now and on each change.
public func networkChanges() -> AsyncStream<Bool> {
    AsyncStream { continuation in
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
        continuation.onTermination = { _ in monitor.cancel() }
        monitor.start(queue: DispatchQueue(label: "voai.network"))
    }
}

/// `apply` gets what is available: nothing while offline or when the server cannot be asked.
public func watchServer(_ client: ServerClient, online: AsyncStream<Bool> = networkChanges(), apply: @Sendable (ServerStatus) -> Void) async {
    var wasOnline: Bool?
    for await isOnline in online where isOnline != wasOnline {
        wasOnline = isOnline
        apply(isOnline ? (try? await client.status()) ?? .nothing : .nothing)
    }
}
