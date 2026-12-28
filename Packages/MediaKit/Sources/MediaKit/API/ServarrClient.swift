import Foundation
import PatchNodeCore

/// Radarr, Sonarr (`/api/v3`) or Lidarr (`/api/v1`) with an API key: queue,
/// health, disk space and calendar; removing an entry of the queue is the only
/// thing it changes.
public struct ServarrClient: Sendable {
    private let kind: ServiceKind
    private let baseURL: URL
    private let apiKey: String
    private let httpClient: any HTTPClientProtocol

    /// Entries read at most. Beyond, the screen says how many there are in total.
    static let queueLimit = 200

    public init(kind: ServiceKind, baseURL: URL, apiKey: String, httpClient: any HTTPClientProtocol = HTTPClient()) {
        self.kind = kind; self.baseURL = baseURL; self.apiKey = apiKey; self.httpClient = httpClient
    }

    private var version: String { kind == .lidarr ? "v1" : "v3" }

    private func spec(_ method: HTTPRequestSpec.Method, _ path: [String], _ query: [(String, String)] = []) -> HTTPRequestSpec {
        HTTPRequestSpec(method: method, url: endpoint(baseURL, ["api", version] + path, query: query), headers: ["X-Api-Key": apiKey])
    }

    public func checkConnection() async throws {
        struct Status: Decodable {
            let appName: String?
            enum CodingKeys: CodingKey { case appName }
            init(from decoder: any Decoder) throws {
                appName = try decoder.container(keyedBy: CodingKeys.self).lenientString(.appName)
            }
        }
        let status: Status = try await httpClient.fetchJSON(spec(.get, ["system", "status"]))
        // Radarr's address typed for Sonarr answers the same paths.
        let expected = switch kind {
        case .radarr: "Radarr"
        case .sonarr: "Sonarr"
        default: "Lidarr"
        }
        if let name = status.appName, name.caseInsensitiveCompare(expected) != .orderedSame {
            throw MediaProviderError.wrongApplication(name)
        }
    }

    func queue() async throws -> ServarrQueue {
        var query = [("page", "1"), ("pageSize", String(Self.queueLimit))]
        switch kind {
        case .radarr: query += [("includeMovie", "true"), ("includeUnknownMovieItems", "true")]
        case .sonarr: query += [("includeSeries", "true"), ("includeEpisode", "true"), ("includeUnknownSeriesItems", "true")]
        default: query += [("includeArtist", "true"), ("includeAlbum", "true"), ("includeUnknownArtistItems", "true")]
        }
        return try await httpClient.fetchJSON(spec(.get, ["queue"], query))
    }

    func health() async throws -> [ServarrHealth] {
        let list: LossyArray<ServarrHealth> = try await httpClient.fetchJSON(spec(.get, ["health"]))
        return list.elements
    }

    func diskSpace() async throws -> [MediaDisk] {
        let list: LossyArray<ServarrDisk> = try await httpClient.fetchJSON(spec(.get, ["diskspace"]))
        return list.elements.compactMap(\.disk)
    }

    /// Releases between two dates.
    func calendar(from start: Date, to end: Date) async throws -> [ServarrCalendarItem] {
        var query = [("start", start.formatted(.iso8601)), ("end", end.formatted(.iso8601)), ("unmonitored", "false")]
        switch kind {
        case .sonarr: query.append(("includeSeries", "true"))
        case .lidarr: query.append(("includeArtist", "true"))
        default: break
        }
        let list: LossyArray<ServarrCalendarItem> = try await httpClient.fetchJSON(spec(.get, ["calendar"], query))
        return list.elements
    }

    /// Removes a download from the queue and from the download client, with its
    /// files. `blocklist`: this release is never taken again, another one is
    /// searched if the service is set up to.
    public func removeFromQueue(id: Int, blocklist: Bool) async throws {
        try await httpClient.sendAction(spec(.delete, ["queue", String(id)], [
            ("removeFromClient", "true"), ("blocklist", blocklist ? "true" : "false"), ("skipRedownload", "false"),
        ]))
    }
}

// MARK: - Payloads

struct ServarrQueue: Decodable, Sendable {
    let totalRecords: Int
    let records: [ServarrQueueRecord]

    enum CodingKeys: CodingKey { case totalRecords, records }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        records = try c.decode(LossyArray<ServarrQueueRecord>.self, forKey: .records).elements
        totalRecords = c.lenientInt(.totalRecords) ?? records.count
    }
}

struct ServarrQueueRecord: Decodable, Sendable, Hashable {
    let id: Int
    /// Name of the release.
    let title: String?
    let status: String
    let trackedStatus: String
    let trackedState: String
    let messages: [String]
    let downloadID: String?
    let downloadClient: String?
    let indexer: String?
    let size: Double?
    let remaining: Double?
    let secondsLeft: Int?
    /// Film, series or artist; nil when the service couldn't match the release.
    let mediaTitle: String?
    /// Album title.
    let album: String?
    let season: Int?
    let episode: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, status, trackedDownloadStatus, trackedDownloadState, statusMessages, errorMessage
        case downloadId, downloadClient, indexer, size, sizeleft, timeleft, movie, series, episode, artist, album, seasonNumber
    }
    private enum MediaKeys: CodingKey { case title, artistName, seasonNumber, episodeNumber }
    private struct Message: Decodable {
        let title: String?
        let messages: [String]
        enum CodingKeys: CodingKey { case title, messages }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = c.lenientString(.title)
            messages = (try? c.decode(LossyArray<String>.self, forKey: .messages).elements) ?? []
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientInt(.id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "queue entry without ID")
        }
        self.id = id
        title = c.lenientString(.title)
        status = (c.lenientString(.status) ?? "").lowercased()
        trackedStatus = (c.lenientString(.trackedDownloadStatus) ?? "").lowercased()
        trackedState = (c.lenientString(.trackedDownloadState) ?? "").lowercased()
        var texts: [String] = []
        if let error = c.lenientString(.errorMessage), !error.isEmpty { texts.append(error) }
        for message in (try? c.decode(LossyArray<Message>.self, forKey: .statusMessages).elements) ?? [] {
            // Without details, the message's title is the explanation.
            texts += message.messages.isEmpty ? [message.title].compactMap { $0 } : message.messages
        }
        var seen: Set<String> = []
        messages = texts.filter { seen.insert($0).inserted }
        downloadID = c.lenientString(.downloadId).flatMap { $0.isEmpty ? nil : $0 }
        downloadClient = c.lenientString(.downloadClient)
        indexer = c.lenientString(.indexer)
        size = c.lenientDouble(.size)
        remaining = c.lenientDouble(.sizeleft)
        secondsLeft = c.lenientString(.timeleft).flatMap(Self.seconds)
        let movie = try? c.nestedContainer(keyedBy: MediaKeys.self, forKey: .movie)
        let series = try? c.nestedContainer(keyedBy: MediaKeys.self, forKey: .series)
        let artist = try? c.nestedContainer(keyedBy: MediaKeys.self, forKey: .artist)
        mediaTitle = movie?.lenientString(.title) ?? series?.lenientString(.title) ?? artist?.lenientString(.artistName)
        album = (try? c.nestedContainer(keyedBy: MediaKeys.self, forKey: .album))?.lenientString(.title)
        let episode = try? c.nestedContainer(keyedBy: MediaKeys.self, forKey: .episode)
        season = episode?.lenientInt(.seasonNumber) ?? c.lenientInt(.seasonNumber)
        self.episode = episode?.lenientInt(.episodeNumber)
    }

    /// .NET TimeSpan: "00:12:05" or "1.02:03:04" (days first).
    static func seconds(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 3, let minutes = Int(parts[1]), let seconds = Double(parts[2]), (0..<60).contains(seconds) else { return nil }
        let head = parts[0].split(separator: ".")
        guard let hours = head.last.flatMap({ Int($0) }), (0...24).contains(hours), (0..<60).contains(minutes) else { return nil }
        let days = head.count == 2 ? Int(head[0]) ?? 0 : 0
        guard (0..<10_000).contains(days) else { return nil }
        return days * 86_400 + hours * 3_600 + minutes * 60 + Int(seconds)
    }
}

struct ServarrHealth: Decodable, Sendable, Hashable {
    let source: String
    let type: String
    let message: String

    enum CodingKeys: CodingKey { case source, type, message }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = c.lenientString(.source) ?? ""
        type = (c.lenientString(.type) ?? "").lowercased()
        guard let message = c.lenientString(.message), !message.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .message, in: c, debugDescription: "health check without message")
        }
        self.message = message
    }

    var isProblem: Bool { (type == "warning" || type == "error") && !source.hasPrefix("UpdateCheck") }
}

struct ServarrDisk: Decodable, Sendable {
    let disk: MediaDisk?

    enum CodingKeys: CodingKey { case path, freeSpace, totalSpace }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        disk = MediaDisk(path: c.lenientString(.path), free: c.lenientDouble(.freeSpace), total: c.lenientDouble(.totalSpace))
    }
}

struct ServarrCalendarItem: Decodable, Sendable, Hashable {
    let id: Int
    let title: String?
    /// Series or artist.
    let parent: String?
    let season: Int?
    let episode: Int?
    let airDate: Date?
    let inCinemas: String?
    let digitalRelease: String?
    let physicalRelease: String?
    let releaseDate: String?
    let hasFile: Bool

    enum CodingKeys: CodingKey {
        case id, title, series, artist, seasonNumber, episodeNumber, airDateUtc, inCinemas, digitalRelease, physicalRelease, releaseDate, hasFile, statistics
    }
    private enum ParentKeys: CodingKey { case title, artistName, percentOfTracks }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientInt(.id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "calendar entry without ID")
        }
        self.id = id
        title = c.lenientString(.title)
        let series = try? c.nestedContainer(keyedBy: ParentKeys.self, forKey: .series)
        let artist = try? c.nestedContainer(keyedBy: ParentKeys.self, forKey: .artist)
        parent = series?.lenientString(.title) ?? artist?.lenientString(.artistName)
        season = c.lenientInt(.seasonNumber)
        episode = c.lenientInt(.episodeNumber)
        airDate = c.lenientString(.airDateUtc).flatMap(RFC3339Timestamp.parse)
        inCinemas = c.lenientString(.inCinemas)
        digitalRelease = c.lenientString(.digitalRelease)
        physicalRelease = c.lenientString(.physicalRelease)
        releaseDate = c.lenientString(.releaseDate)
        let statistics = try? c.nestedContainer(keyedBy: ParentKeys.self, forKey: .statistics)
        hasFile = c.lenientBool(.hasFile) ?? ((statistics?.lenientDouble(.percentOfTracks) ?? 0) >= 100)
    }
}
