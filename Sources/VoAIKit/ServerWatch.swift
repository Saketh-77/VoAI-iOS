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

/// `apply` gets what is available: nothing while offline or when the server cannot be asked. A server that could
/// not be reached while online is asked again after each of `waits`, so that one bad moment at launch does not
/// leave the app unable to listen.
public func watchServer(_ client: ServerClient, online: AsyncStream<Bool> = networkChanges(),
                        waits: [Duration] = [2, 4, 8, 16, 32].map { .seconds($0) },
                        apply: @escaping @Sendable (ServerStatus) -> Void) async {
    var wasOnline: Bool?
    var retry: Task<Void, Never>?
    for await isOnline in online where isOnline != wasOnline {
        wasOnline = isOnline
        retry?.cancel()
        guard isOnline else {
            apply(.nothing)
            continue
        }
        do {
            apply(try await client.status())
        } catch {
            apply(.nothing)
            guard error as? ServerError == .unavailable else { continue }
            retry = Task {
                for wait in waits {
                    try? await Task.sleep(for: wait)
                    if Task.isCancelled { return }
                    if let found = try? await client.status() { return apply(found) }
                }
            }
        }
    }
    if Task.isCancelled { retry?.cancel() }
    await retry?.value
}
