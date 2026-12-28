import Foundation
import PatchNodeCore

/// Seerr, Overseerr or Jellyseerr (`/api/v1`) with an API key: search films and
/// series, and request them.
public struct SeerrClient: Sendable {
    private let baseURL: URL
    private let apiKey: String
    private let httpClient: any HTTPClientProtocol

    public init(baseURL: URL, apiKey: String, httpClient: any HTTPClientProtocol = HTTPClient()) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.httpClient = httpClient
    }

    private func url(_ path: [String], _ query: [(String, String)] = []) -> URL {
        endpoint(baseURL, ["api", "v1"] + path, query: query)
    }

    public func checkConnection() async throws {
        _ = try await pendingRequests()
    }

    /// Requests waiting for an approval.
    func pendingRequests() async throws -> Int {
        struct Count: Decodable {
            let pending: Int
            enum CodingKeys: CodingKey { case pending }
            init(from decoder: any Decoder) throws {
                guard let value = try decoder.container(keyedBy: CodingKeys.self).lenientInt(.pending) else {
                    throw ServiceProviderError.decodingFailed
                }
                pending = value
            }
        }
        // `/status` answers without a key: this one checks it.
        let count: Count = try await httpClient.fetchJSON(HTTPRequestSpec(method: .get, url: url(["request", "count"]), headers: ["X-Api-Key": apiKey]))
        return count.pending
    }

    public func search(_ text: String, language: String) async throws -> [MediaSearchResult] {
        struct Page: Decodable { let results: LossyArray<SeerrResult> }
        let page: Page = try await httpClient.fetchJSON(HTTPRequestSpec(
            method: .get, url: url(["search"], [("query", text), ("page", "1"), ("language", language)]), headers: ["X-Api-Key": apiKey]
        ))
        return page.results.elements.map(\.result)
    }

    /// Requests a film, or every season of a series.
    public func request(_ item: MediaSearchResult.Request) async throws -> MediaRequestOutcome {
        var body: [String: Any]
        switch item {
        case .movie(let id): body = ["mediaType": "movie", "mediaId": id]
        case .series(let id): body = ["mediaType": "tv", "mediaId": id, "seasons": "all"]
        default: throw ServiceProviderError.invalidResponse
        }
        do {
            let (status, _) = try await httpClient.sendAction(HTTPRequestSpec(
                method: .post, url: url(["request"]),
                headers: ["X-Api-Key": apiKey, "Content-Type": "application/json"], body: jsonBody(body)
            ))
            // 202: every season is already there or requested.
            return status == 202 ? .alreadyRequested : .requested
        } catch ServiceProviderError.unexpectedStatus(409) {
            return .alreadyRequested
        }
    }
}

struct SeerrResult: Decodable, Sendable {
    let result: MediaSearchResult

    enum CodingKeys: CodingKey { case id, mediaType, title, name, releaseDate, firstAirDate, overview, mediaInfo }
    private enum InfoKeys: CodingKey { case status }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = c.lenientString(.mediaType)
        guard let id = c.lenientInt(.id), type == "movie" || type == "tv" else {
            throw DecodingError.dataCorruptedError(forKey: .mediaType, in: c, debugDescription: "neither a film nor a series")
        }
        let isMovie = type == "movie"
        let info = try? c.nestedContainer(keyedBy: InfoKeys.self, forKey: .mediaInfo)
        let availability: MediaSearchResult.Availability = switch info?.lenientInt(.status) {
        case 2, 3: .requested
        case 4: .partiallyAvailable
        case 5: .available
        default: .notRequested
        }
        let date = c.lenientString(isMovie ? .releaseDate : .firstAirDate) ?? ""
        result = MediaSearchResult(
            kind: isMovie ? .movie : .series,
            title: c.lenientString(isMovie ? .title : .name) ?? "#\(id)",
            subtitle: nil,
            year: date.count >= 4 ? Int(date.prefix(4)) : nil,
            overview: c.lenientString(.overview).flatMap { $0.isEmpty ? nil : $0 },
            availability: availability,
            request: isMovie ? .movie(tmdbID: id) : .series(tmdbID: id)
        )
    }
}
