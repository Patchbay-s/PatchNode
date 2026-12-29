import Foundation
import PatchNodeCore

/// Plex Media Server with an `X-Plex-Token`: its libraries, and launching the
/// scan of one of them.
public struct PlexClient: Sendable {
    private let baseURL: URL
    private let token: String
    private let httpClient: any HTTPClientProtocol

    public init(baseURL: URL, token: String, httpClient: any HTTPClientProtocol = HTTPClient()) {
        self.baseURL = baseURL; self.token = token; self.httpClient = httpClient
    }

    /// Always in a header: a token in the URL would end up in logs.
    private func get(_ path: [String]) -> HTTPRequestSpec {
        HTTPRequestSpec(method: .get, url: endpoint(baseURL, path), headers: ["X-Plex-Token": token, "Accept": "application/json"])
    }

    public func checkConnection() async throws {
        _ = try await libraries()
    }

    public func libraries() async throws -> [PlexLibrary] {
        struct Answer: Decodable {
            struct Container: Decodable {
                let directory: LossyArray<PlexLibrary>?
                enum CodingKeys: String, CodingKey { case directory = "Directory" }
            }
            let container: Container
            enum CodingKeys: String, CodingKey { case container = "MediaContainer" }
        }
        let answer: Answer = try await httpClient.fetchJSON(get(["library", "sections"]))
        return answer.container.directory?.elements ?? []
    }

    /// Scans a library for new files. Plex launches it with a GET, but it is an
    /// action: marked as one, it is never sent twice, like a POST.
    public func scan(libraryKey: String) async throws {
        guard PlexLibrary.isKey(libraryKey) else { throw ServiceProviderError.invalidResponse }
        var spec = get(["library", "sections", libraryKey, "refresh"])
        spec.isAction = true
        try await httpClient.sendAction(spec)
    }
}

public struct PlexLibrary: Decodable, Sendable, Hashable, Identifiable {
    /// Number of the section, as Plex writes it.
    public let key: String
    public let title: String
    /// "movie", "show", "artist", "photo".
    public let type: String
    public let isScanning: Bool

    public var id: String { key }

    enum CodingKeys: CodingKey { case key, title, type, refreshing }

    static func isKey(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 9 && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = c.lenientString(.key), Self.isKey(key) else {
            throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "library without key")
        }
        self.key = key
        title = c.lenientString(.title) ?? "#\(key)"
        type = c.lenientString(.type) ?? ""
        isScanning = c.lenientBool(.refreshing) ?? false
    }

    public init(key: String, title: String, type: String, isScanning: Bool = false) {
        self.key = key; self.title = title; self.type = type; self.isScanning = isScanning
    }
}
