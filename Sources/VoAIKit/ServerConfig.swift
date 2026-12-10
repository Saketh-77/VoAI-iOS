import Foundation

/// Where the server is and how to sign in, from the build configuration (`Config/*.xcconfig` through Info.plist).
public struct ServerConfig: Equatable, Sendable {
    public let host: String
    let token: String

    /// `nil` when the app was built without a host or a token: it then calls nothing.
    public init?(host: String?, token: String?) {
        let host = host?.trimmingCharacters(in: .whitespaces) ?? ""
        let token = token?.trimmingCharacters(in: .whitespaces) ?? ""
        // An xcconfig value that was never filled in reaches Info.plist as "" or as "$(NAME)".
        guard !host.isEmpty, !token.isEmpty, !host.contains("$("), !token.contains("$(") else { return nil }
        self.host = host
        self.token = token
    }

    public init?(info: [String: Any]?) {
        self.init(host: info?["VOAI_SERVER_HOST"] as? String, token: info?["VOAI_APP_TOKEN"] as? String)
    }

    /// Only ever HTTPS and WSS.
    func request(_ path: String, socket: Bool = false) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(socket ? "wss" : "https")://\(host)\(path)")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
