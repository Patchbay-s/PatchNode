import Foundation
import PatchNodeCore

/// Aurral with a personal API key: search music, request an album or a track,
/// and what is being looked for.
public struct AurralClient: Sendable {
    private let baseURL: URL
    private let apiKey: String
    private let httpClient: any HTTPClientProtocol

    public init(baseURL: URL, apiKey: String, httpClient: any HTTPClientProtocol = HTTPClient()) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.httpClient = httpClient
    }

    private func get(_ path: [String], _ query: [(String, String)] = []) -> HTTPRequestSpec {
        HTTPRequestSpec(method: .get, url: endpoint(baseURL, ["api"] + path, query: query), headers: ["X-Api-Key": apiKey])
    }

    public func checkConnection() async throws {
        _ = try await activity()
    }

    func activity() async throws -> AurralActivity {
        try await httpClient.fetchJSON(get(["requests", "overview"]))
    }

    func disks() async throws -> [MediaDisk] {
        struct Health: Decodable {
            struct System: Decodable { let diskSpace: LossyArray<Entry>? }
            struct Entry: Decodable {
                let disk: MediaDisk?
                enum CodingKeys: CodingKey { case location, freeBytes, totalBytes }
                init(from decoder: any Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    disk = MediaDisk(path: c.lenientString(.location), free: c.lenientDouble(.freeBytes), total: c.lenientDouble(.totalBytes))
                }
            }
            let system: System?
        }
        let health: Health = try await httpClient.fetchJSON(get(["health"]))
        return (health.system?.diskSpace?.elements ?? []).compactMap(\.disk)
    }

    public func search(_ text: String, limit: Int = 20) async throws -> [MediaSearchResult] {
        struct Answer: Decodable {
            let albums: LossyArray<AurralAlbum>?
            let tracks: LossyArray<AurralTrack>?
        }
        let answer: Answer = try await httpClient.fetchJSON(get(["search", "unified"], [("q", text), ("limit", String(limit))]))
        return (answer.albums?.elements ?? []).map(\.result) + (answer.tracks?.elements ?? []).map(\.result)
    }

    public func request(_ item: MediaSearchResult.Request) async throws -> MediaRequestOutcome {
        let path: [String]
        let body: [String: Any]
        switch item {
        case .album(let album):
            path = ["library", "albums", "request"]
            body = ["albumMbid": album.mbid, "albumName": album.name, "artistMbid": album.artistMBID, "artistName": album.artistName]
        case .track(let track):
            path = ["library", "downloads", "track"]
            var fields: [String: Any] = ["artistName": track.artistName, "trackName": track.name]
            if let value = track.albumName { fields["albumName"] = value }
            if let value = track.albumMBID { fields["albumMbid"] = value }
            if let value = track.artistMBID { fields["artistMbid"] = value }
            if let value = track.mbid { fields["trackMbid"] = value }
            if let value = track.durationMS { fields["durationMs"] = value }
            body = fields
        default: throw ServiceProviderError.invalidResponse
        }
        do {
            let (status, _) = try await httpClient.sendAction(HTTPRequestSpec(
                method: .post, url: endpoint(baseURL, ["api"] + path),
                headers: ["X-Api-Key": apiKey, "Content-Type": "application/json"], body: jsonBody(body)
            ))
            // A track answers 202 once queued, 200 when it is already owned.
            if case .track = item, status == 200 { return .alreadyRequested }
            return .requested
        } catch ServiceProviderError.unexpectedStatus(409) {
            return .alreadyRequested
        }
    }
}

struct AurralActivity: Decodable, Sendable {
    /// Requests, albums or playlists being looked for, the first ones.
    let groups: [MusicActivity]
    let groupTotal: Int
    /// Tracks waiting for a choice of the user.
    let reviewTotal: Int
    let isPaused: Bool

    enum CodingKeys: CodingKey { case groups, review, paused }
    private enum ListKeys: CodingKey { case total, items }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list = try c.nestedContainer(keyedBy: ListKeys.self, forKey: .groups)
        groups = (try? list.decode(LossyArray<MusicActivity>.self, forKey: .items).elements) ?? []
        groupTotal = list.lenientInt(.total) ?? groups.count
        reviewTotal = (try? c.nestedContainer(keyedBy: ListKeys.self, forKey: .review))?.lenientInt(.total) ?? 0
        isPaused = c.lenientBool(.paused) ?? false
    }
}

private struct AurralAlbum: Decodable {
    let result: MediaSearchResult

    enum CodingKeys: CodingKey { case id, title, artistName, artistMbid, releaseDate, inLibrary }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientString(.id), let title = c.lenientString(.title), !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "album without ID")
        }
        let artist = c.lenientString(.artistName) ?? ""
        let artistMBID = c.lenientString(.artistMbid) ?? ""
        let date = c.lenientString(.releaseDate) ?? ""
        // Aurral refuses a request without the four values.
        let request: MediaSearchResult.Request? = artist.isEmpty || artistMBID.isEmpty
            ? nil : .album(.init(mbid: id, name: title, artistMBID: artistMBID, artistName: artist))
        result = MediaSearchResult(
            kind: .album, title: title, subtitle: artist.isEmpty ? nil : artist,
            year: date.count >= 4 ? Int(date.prefix(4)) : nil, overview: nil,
            availability: c.lenientBool(.inLibrary) == true ? .available : .notRequested, request: request
        )
    }
}

private struct AurralTrack: Decodable {
    let result: MediaSearchResult

    enum CodingKeys: CodingKey { case title, artistName, albumTitle, albumMbid, trackMbid, artistMbid, durationMs, inLibrary }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let title = c.lenientString(.title), let artist = c.lenientString(.artistName), !title.isEmpty, !artist.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .title, in: c, debugDescription: "track without title or artist")
        }
        let album = c.lenientString(.albumTitle).flatMap { $0.isEmpty ? nil : $0 }
        result = MediaSearchResult(
            kind: .track, title: title, subtitle: [artist, album].compactMap { $0 }.joined(separator: " · "), year: nil, overview: nil,
            availability: c.lenientBool(.inLibrary) == true ? .available : .notRequested,
            request: .track(.init(
                name: title, artistName: artist, albumName: album, mbid: c.lenientString(.trackMbid),
                albumMBID: c.lenientString(.albumMbid), artistMBID: c.lenientString(.artistMbid), durationMS: c.lenientInt(.durationMs)
            ))
        )
    }
}
