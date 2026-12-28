import Foundation
import Synchronization
import PatchNodeCore

/// Demo media services. Fictitious titles only. Pausing, removing and
/// requesting are remembered while the app runs, nothing else happens.
public final class MediaDemoResponder: DemoResponder {
    /// What was done in the demo, shared by its services: a download removed in
    /// Sonarr also leaves qBittorrent.
    public final class Lab: Sendable {
        struct State {
            var paused: Set<String> = [MediaDemoResponder.pausedHash]
            /// Hashes.
            var removed: Set<String> = []
            var requested: Set<Int> = []
            var scanned: [String: Date] = [:]
        }

        let state = Mutex(State())

        public init() {}
    }

    private let kind: ServiceKind
    private let lab: Lab

    private static let filmHash = String(repeating: "a1", count: 20)
    private static let packHash = String(repeating: "b2", count: 20)
    private static let pausedHash = String(repeating: "c3", count: 20)

    public init(kind: ServiceKind, lab: Lab = Lab()) { self.kind = kind; self.lab = lab }

    public func respond(to request: DemoRequest, now: Date) -> DemoResponse {
        switch kind {
        case .radarr, .sonarr, .lidarr: servarr(request, now: now)
        case .prowlarr: prowlarr(request, now: now)
        case .qBittorrent: qBittorrent(request, now: now)
        case .seerr: seerr(request)
        case .aurral: aurral(request)
        case .plex: plex(request, now: now)
        default: .notFound
        }
    }

    /// Goes round in about 40 minutes, so the demo moves.
    private static func progress(_ now: Date, offset: Double) -> Double {
        (now.timeIntervalSince1970 / 2_400 + offset).truncatingRemainder(dividingBy: 1) * 0.98
    }

    // MARK: Radarr, Sonarr, Lidarr

    private func servarr(_ request: DemoRequest, now: Date) -> DemoResponse {
        let path = Array(request.segments.dropFirst(2))
        switch (request.method, path) {
        case ("GET", ["system", "status"]):
            return .json(object: ["appName": kind == .radarr ? "Radarr" : kind == .sonarr ? "Sonarr" : "Lidarr", "version": "demo"])
        case ("GET", ["queue"]):
            let removed = lab.state.withLock { $0.removed }
            let records = queue(now: now).filter { !removed.contains(($0["downloadId"] as? String ?? "").lowercased()) }
            return .json(object: ["page": 1, "totalRecords": records.count, "records": records])
        case ("DELETE", let p) where p.count == 2 && p[0] == "queue":
            guard let entry = queue(now: now).first(where: { String($0["id"] as? Int ?? 0) == p[1] }),
                  let hash = entry["downloadId"] as? String
            else { return .notFound }
            lab.state.withLock { _ = $0.removed.insert(hash.lowercased()) }
            return .json("{}")
        case ("GET", ["health"]):
            return .json(kind == .radarr
                ? #"[{"source":"ImportMechanismCheck","type":"warning","message":"Enable Completed Download Handling"}]"# : "[]")
        case ("GET", ["diskspace"]):
            return .json(#"[{"path":"/media","label":"","freeSpace":620000000000,"totalSpace":8000000000000}]"#)
        case ("GET", ["calendar"]):
            return .json(object: calendar(now: now))
        default:
            return .notFound
        }
    }

    private func queue(now: Date) -> [[String: Any]] {
        func record(_ id: Int, _ title: String, hash: String, size: Double, left: Double, extra: [String: Any]) -> [String: Any] {
            [
                "id": id, "title": title, "status": "downloading", "trackedDownloadStatus": "ok", "trackedDownloadState": "downloading",
                "downloadId": hash.uppercased(), "protocol": "torrent", "downloadClient": "qBittorrent", "indexer": "Demo indexer",
                "size": size, "sizeleft": left, "timeleft": "00:18:20",
            ].merging(extra) { _, new in new }
        }
        switch kind {
        case .radarr:
            return [
                record(1, "The.Quiet.Orbit.2026.1080p", hash: Self.filmHash, size: 8e9, left: 8e9 * (1 - Self.progress(now, offset: 0.2)),
                       extra: ["movie": ["title": "The Quiet Orbit"]]),
                record(2, "Paper.Lanterns.2025.1080p", hash: String(repeating: "d4", count: 20), size: 6e9, left: 0, extra: [
                    "movie": ["title": "Paper Lanterns"], "status": "completed", "trackedDownloadStatus": "warning",
                    "trackedDownloadState": "importBlocked",
                    "statusMessages": [["title": "Paper.Lanterns.2025.1080p", "messages": ["No files found are eligible for import"]]],
                ]),
            ]
        case .sonarr:
            let left = 24e9 * (1 - Self.progress(now, offset: 0.6))
            return (1...8).map { (episode: Int) -> [String: Any] in
                let details: [String: Any] = ["seasonNumber": 2, "episodeNumber": episode, "title": "Episode \(episode)"]
                let extra: [String: Any] = ["series": ["title": "Harbour Lights"], "seasonNumber": 2, "episode": details]
                return record(10 + episode, "Harbour.Lights.S02.1080p", hash: Self.packHash, size: 24e9, left: left, extra: extra)
            }
        default:
            return []
        }
    }

    private func calendar(now: Date) -> [[String: Any]] {
        func day(_ days: Int) -> String {
            now.addingTimeInterval(Double(days) * 86_400).formatted(.iso8601.year().month().day()) + "T00:00:00Z"
        }
        switch kind {
        case .radarr:
            return [
                ["id": 101, "title": "Northbound", "digitalRelease": day(2), "physicalRelease": day(25), "hasFile": false],
                ["id": 102, "title": "The Glass Valley", "inCinemas": day(9), "hasFile": false],
            ]
        case .sonarr:
            return ["The Tide", "Low Water", "Landfall"].enumerated().map { (index: Int, title: String) -> [String: Any] in
                let airDate = now.addingTimeInterval(Double(index * 7 + 1) * 86_400).formatted(.iso8601)
                return ["id": 201 + index, "title": title, "seasonNumber": 3, "episodeNumber": 4 + index,
                        "airDateUtc": airDate, "hasFile": false, "series": ["title": "Harbour Lights"]]
            }
        default:
            return [["id": 301, "title": "Slow Weather", "releaseDate": day(5), "artist": ["artistName": "The Paper Kites Club"], "statistics": ["percentOfTracks": 0]]]
        }
    }

    // MARK: Prowlarr

    private func prowlarr(_ request: DemoRequest, now: Date) -> DemoResponse {
        guard request.method == "GET" else { return .notFound }
        switch Array(request.segments.dropFirst(2)) {
        case ["indexer"]:
            let capabilities: [String: Any] = ["categories": [["id": 2000, "subCategories": [["id": 2040]]], ["id": 5000]]]
            return .json(object: ["Demo indexer", "Quiet indexer", "Archive indexer"].enumerated().map { (index: Int, name: String) -> [String: Any] in
                ["id": index + 1, "name": name, "enable": true, "capabilities": capabilities]
            })
        case ["indexerstatus"]:
            return .json(object: [["indexerId": 3, "disabledTill": now.addingTimeInterval(5_400).formatted(.iso8601)]])
        case ["health"]:
            return .json("[]")
        case ["history"]:
            let records = (0..<12).map { (index: Int) -> [String: Any] in
                let quiet = index % 2 == 1
                return ["indexerId": quiet ? 2 : 1, "eventType": "indexerQuery", "successful": !quiet,
                        "data": ["queryResults": quiet ? "" : "14", "categories": "2000"]]
            }
            return .json(object: ["page": 1, "totalRecords": records.count, "records": records])
        default:
            return .notFound
        }
    }

    // MARK: qBittorrent

    private func qBittorrent(_ request: DemoRequest, now: Date) -> DemoResponse {
        let form = Self.form(request.body)
        let hash = form["hashes"] ?? ""
        switch (request.method, Array(request.segments.dropFirst(2))) {
        case ("POST", ["auth", "login"]):
            return DemoResponse(contentType: "text/plain", body: Data("Ok.".utf8))
        case ("GET", ["torrents", "info"]):
            let (paused, removed) = lab.state.withLock { ($0.paused, $0.removed) }
            func torrent(_ hash: String, _ name: String, _ size: Double, _ progress: Double, _ category: String) -> [String: Any]? {
                guard !removed.contains(hash) else { return nil }
                let isPaused = paused.contains(hash)
                return [
                    "hash": hash, "name": name, "size": size, "progress": progress, "amount_left": size * (1 - progress), "category": category,
                    "state": isPaused ? "stoppedDL" : "downloading", "dlspeed": isPaused ? 0 : 6_400_000, "eta": isPaused ? 8_640_000 : 1_100,
                    "added_on": now.timeIntervalSince1970 - 5_400,
                ]
            }
            return .json(object: [
                torrent(Self.filmHash, "The.Quiet.Orbit.2026.1080p", 8e9, Self.progress(now, offset: 0.2), "radarr"),
                torrent(Self.packHash, "Harbour.Lights.S02.1080p", 24e9, Self.progress(now, offset: 0.6), "sonarr"),
                torrent(Self.pausedHash, "demo-linux-26.04-desktop.iso", 5.8e9, 0.42, "iso"),
            ].compactMap { $0 })
        case ("POST", ["torrents", "stop"]):
            lab.state.withLock { _ = $0.paused.insert(hash) }
        case ("POST", ["torrents", "start"]):
            lab.state.withLock { _ = $0.paused.remove(hash) }
        case ("POST", ["torrents", "delete"]):
            lab.state.withLock { _ = $0.removed.insert(hash) }
        default:
            return .notFound
        }
        return DemoResponse(contentType: "text/plain", body: Data())
    }

    private static func form(_ body: Data?) -> [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = body.map { String(decoding: $0, as: UTF8.self) }
        return Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Seerr and Aurral

    private func seerr(_ request: DemoRequest) -> DemoResponse {
        switch (request.method, Array(request.segments.dropFirst(2))) {
        case ("GET", ["request", "count"]):
            return .json(#"{"total":12,"pending":1}"#)
        case ("GET", ["search"]):
            let requested = lab.state.withLock { $0.requested }
            func item(_ id: Int, _ type: String, _ title: String, _ date: String, _ overview: String, _ status: Int) -> [String: Any] {
                let isMovie = type == "movie"
                return ["id": id, "mediaType": type, isMovie ? "title" : "name": title, isMovie ? "releaseDate" : "firstAirDate": date,
                        "overview": overview, "mediaInfo": ["status": requested.contains(id) ? 3 : status]]
            }
            return .json(object: ["page": 1, "results": Self.matching(request.query["query"], [
                item(1, "movie", "The Quiet Orbit", "2026-03-04", "A maintenance crew hears a signal nobody sent.", 3),
                item(2, "movie", "Northbound", "2026-11-20", "Two sisters drive the last night train across the country.", 1),
                item(3, "movie", "Paper Lanterns", "2025-09-12", "A village prepares for a festival cancelled years ago.", 5),
                item(4, "tv", "Harbour Lights", "2024-01-15", "The keepers of an old lighthouse and their secrets.", 4),
                item(5, "tv", "The Long Shift", "2026-05-02", "One night at a time in a small-town emergency room.", 1),
            ]) { [$0["title"], $0["name"]] }])
        case ("POST", ["request"]):
            let body = request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            if let id = body?["mediaId"] as? Int { lab.state.withLock { _ = $0.requested.insert(id) } }
            return .json(#"{"id":1}"#, status: 201)
        default:
            return .notFound
        }
    }

    private func aurral(_ request: DemoRequest) -> DemoResponse {
        switch (request.method, Array(request.segments.dropFirst())) {
        case ("GET", ["requests", "overview"]):
            return .json(object: [
                "groups": ["total": 1, "items": [["key": "request:1", "title": "Slow Weather", "subtitle": "The Paper Kites Club", "remaining": 7]]],
                "review": ["total": 0, "items": []], "paused": false,
            ] as [String: Any])
        case ("GET", ["health"]):
            return .json(#"{"status":"ok","system":{"diskSpace":[]}}"#)
        case ("GET", ["search", "unified"]):
            let albums: [[String: Any]] = [
                ["id": "demo-album-1", "title": "Slow Weather", "artistName": "The Paper Kites Club", "artistMbid": "demo-artist-1", "releaseDate": "2026-10-02", "inLibrary": false],
                ["id": "demo-album-2", "title": "Night Ferry", "artistName": "Harbour Choir", "artistMbid": "demo-artist-2", "releaseDate": "2023-04-14", "inLibrary": true],
            ]
            let tracks: [[String: Any]] = [
                ["title": "First Rain", "artistName": "The Paper Kites Club", "albumTitle": "Slow Weather", "trackMbid": "demo-track-1", "inLibrary": false],
            ]
            let text = request.query["q"]
            return .json(object: [
                "albums": Self.matching(text, albums) { [$0["title"], $0["artistName"]] },
                "tracks": Self.matching(text, tracks) { [$0["title"], $0["artistName"]] },
            ])
        case ("POST", ["library", "albums", "request"]):
            return .json("{}", status: 201)
        case ("POST", ["library", "downloads", "track"]):
            return .json("{}", status: 202)
        default:
            return .notFound
        }
    }

    /// Entries whose names hold the text; all of them when none does, so any
    /// search shows something in the demo.
    private static func matching(_ text: String?, _ items: [[String: Any]], names: ([String: Any]) -> [Any?]) -> [[String: Any]] {
        let text = (text ?? "").lowercased()
        let found = items.filter { item in names(item).contains { ($0 as? String)?.lowercased().contains(text) == true } }
        return found.isEmpty ? items : found
    }

    // MARK: Plex

    private func plex(_ request: DemoRequest, now: Date) -> DemoResponse {
        guard request.method == "GET" else { return .notFound }
        let segments = request.segments
        if segments == ["library", "sections"] {
            let scanned = lab.state.withLock { $0.scanned }
            let libraries: [[String: Any]] = [("1", "Films", "movie"), ("2", "Series", "show"), ("3", "Music", "artist")].map { key, title, type in
                ["key": key, "title": title, "type": type, "refreshing": scanned[key].map { now.timeIntervalSince($0) < 20 } ?? false]
            }
            return .json(object: ["MediaContainer": ["size": libraries.count, "Directory": libraries] as [String: Any]])
        }
        if segments.count == 4, segments[0] == "library", segments[3] == "refresh" {
            lab.state.withLock { $0.scanned[segments[2]] = now }
            return DemoResponse(contentType: "text/plain", body: Data())
        }
        return .notFound
    }
}
