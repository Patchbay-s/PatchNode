import Foundation

public struct HTTPRequestSpec: Sendable {
    public enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        /// Portainer stack updates (1.2). Like POST, never retried.
        case put = "PUT"
        /// Removing a download from a queue (1.4). Never retried either.
        case delete = "DELETE"

        /// Only reads are ever sent twice (CLAUDE.md: no retry on POST, nor
        /// on any request that changes a state).
        public var allowsRetry: Bool { self == .get }
    }

    public var method: Method
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    /// A GET that changes a state (Plex launches a scan with one): never sent
    /// twice, like a POST.
    public var isAction: Bool

    /// Only requests that read are ever sent again.
    public var allowsRetry: Bool { method.allowsRetry && !isAction }

    public init(method: Method, url: URL, headers: [String: String] = [:], body: Data? = nil, isAction: Bool = false) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.isAction = isAction
    }

    /// Compared case-insensitively: covers Authorization, X-API-Key and X-Api-Key,
    /// plus headers no client sends today but that would carry a secret.
    static let sensitiveHeaderNames: Set<String> = [
        "authorization", "x-api-key", "proxy-authorization", "cookie", "x-auth-token",
        "x-plex-token",
    ]

    /// URL without user info or query, which may carry credentials.
    private static func redactedURLString(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return "<unparseable URL>"
        }
        components.user = nil
        components.password = nil
        if components.query != nil { components.query = "<redacted>" }
        components.fragment = nil
        return components.string ?? "<unparseable URL>"
    }

    /// Log-safe description: sensitive header values are replaced and the body is
    /// never included.
    public var redactedDescription: String {
        let maskedHeaders = headers
            .map { key, value -> String in
                Self.sensitiveHeaderNames.contains(key.lowercased()) ? "\(key): <redacted>" : "\(key): \(value)"
            }
            .sorted()
            .joined(separator: ", ")
        return "\(method.rawValue) \(Self.redactedURLString(url)) [\(maskedHeaders)]"
    }
}
