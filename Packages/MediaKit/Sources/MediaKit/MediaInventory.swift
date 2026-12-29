import Foundation
import PatchNodeCore

/// What one media service returned during a refresh.
public struct MediaServiceSnapshot: Sendable {
    public let serviceID: UUID
    public let serviceName: String
    public let kind: ServiceKind
    var queue: ServarrQueue?
    var health: [ServarrHealth] = []
    var disks: [MediaDisk] = []
    var calendar: [ServarrCalendarItem] = []
    /// Unfinished torrents only.
    var torrents: [QBittorrentTorrent] = []
    var indexers: [ProwlarrIndexer] = []
    var indexerStatuses: [ProwlarrIndexerStatus] = []
    var searches: [ProwlarrEvent] = []
    var activity: AurralActivity?
    var pendingRequests: Int?
    var libraries: [PlexLibrary] = []

    init(serviceID: UUID, serviceName: String, kind: ServiceKind) {
        self.serviceID = serviceID; self.serviceName = serviceName; self.kind = kind
    }
}

public struct MediaInventory: Sendable {
    public struct LibraryItem: Sendable, Hashable, Identifiable {
        public let serviceID: UUID
        public let serviceName: String
        public let library: PlexLibrary
        public var id: String { "\(serviceID.uuidString)|\(library.key)" }
    }

    /// Active first, then waiting, then paused.
    public let downloads: [MediaDownload]
    /// Entries of the queues beyond those read.
    public let unlistedDownloads: Int
    public let music: [MusicActivity]
    public let musicTotal: Int
    public let isMusicPaused: Bool
    /// Most serious first.
    public let problems: [MediaProblem]
    /// Soonest first, from today.
    public let releases: [MediaRelease]
    public let libraries: [LibraryItem]
    /// Seerr requests waiting for an approval.
    public let pendingRequests: Int

    public init(snapshots: [MediaServiceSnapshot], now: Date = .now, calendar: Calendar = .current) {
        let downloads = Self.downloads(snapshots)
        self.downloads = downloads
        unlistedDownloads = snapshots.reduce(0) { total, snapshot in
            total + max(0, (snapshot.queue?.totalRecords ?? 0) - (snapshot.queue?.records.count ?? 0))
        }
        music = snapshots.flatMap { $0.activity?.groups ?? [] }
        musicTotal = snapshots.reduce(0) { $0 + ($1.activity?.groupTotal ?? 0) }
        isMusicPaused = snapshots.contains { $0.activity?.isPaused == true }
        problems = Self.problems(snapshots, downloads: downloads, now: now)
        releases = snapshots.flatMap { Self.releases($0, now: now, calendar: calendar) }
            .sorted { ($0.date, $0.title, $0.id) < ($1.date, $1.title, $1.id) }
        libraries = snapshots.flatMap { snapshot in
            snapshot.libraries.map { LibraryItem(serviceID: snapshot.serviceID, serviceName: snapshot.serviceName, library: $0) }
        }
        pendingRequests = snapshots.reduce(0) { $0 + ($1.pendingRequests ?? 0) }
    }

    /// Bytes per second, all downloads.
    public var downloadSpeed: Double { downloads.reduce(0) { $0 + ($1.speed ?? 0) } }

    /// Critical: no service answered, or a critical problem. Warning: a service
    /// failed, or anything is blocked.
    public func level(failedServices: Int, totalServices: Int) -> HealthLevel {
        if totalServices > 0 && failedServices >= totalServices { return .critical }
        if problems.contains(where: { $0.level == .critical }) { return .critical }
        return failedServices > 0 || !problems.isEmpty ? .warning : .ok
    }

    /// For the App Intent that launches a scan.
    public func sharedLibraryTargets() -> [SharedSnapshot.LibraryTarget] {
        libraries.map {
            SharedSnapshot.LibraryTarget(id: $0.id, serviceID: $0.serviceID, serviceName: $0.serviceName, key: $0.library.key, name: $0.library.title)
        }
    }

    /// For the widget: soonest first.
    public func sharedUpcoming() -> [SharedSnapshot.UpcomingRelease] {
        releases.filter { !$0.isDownloaded }.map { release in
            let kind: SharedSnapshot.UpcomingRelease.Kind = switch release.kind {
            case .episode: .episode
            case .album: .album
            case .movieInCinemas, .movieDigital, .moviePhysical: .movie
            }
            return SharedSnapshot.UpcomingRelease(
                id: release.id, kind: kind, title: release.title, detail: release.detail, date: release.date, isAllDay: release.isAllDay
            )
        }
    }
}

// MARK: - Downloads

extension MediaInventory {
    static func downloads(_ snapshots: [MediaServiceSnapshot]) -> [MediaDownload] {
        var torrents: [String: (snapshot: MediaServiceSnapshot, torrent: QBittorrentTorrent)] = [:]
        for snapshot in snapshots {
            for torrent in snapshot.torrents { torrents[torrent.hash] = (snapshot, torrent) }
        }
        var result: [MediaDownload] = []
        for snapshot in snapshots {
            // A season pack is one download with an entry per episode.
            var groups: [String: [ServarrQueueRecord]] = [:]
            var order: [String] = []
            for record in snapshot.queue?.records ?? [] {
                let key = record.downloadID?.lowercased() ?? "#\(record.id)"
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(record)
            }
            for key in order {
                let match = torrents.removeValue(forKey: key)
                result.append(download(groups[key] ?? [], key: key, of: snapshot, torrent: match))
            }
        }
        for (snapshot, torrent) in torrents.values {
            result.append(MediaDownload(
                id: "\(snapshot.serviceID.uuidString)|\(torrent.hash)", title: torrent.name, detail: torrent.category, itemCount: 1,
                serviceName: snapshot.serviceName, kind: snapshot.kind, state: torrent.downloadState, size: torrent.size,
                progress: torrent.progress, speed: torrent.downloadSpeed, secondsLeft: torrent.eta, messages: [],
                queueEntry: nil, torrent: .init(serviceID: snapshot.serviceID, serviceName: snapshot.serviceName, hash: torrent.hash)
            ))
        }
        return result.sorted {
            ($0.state.rank, $0.title, $0.id) < ($1.state.rank, $1.title, $1.id)
        }
    }

    private static func download(
        _ records: [ServarrQueueRecord], key: String, of snapshot: MediaServiceSnapshot,
        torrent match: (snapshot: MediaServiceSnapshot, torrent: QBittorrentTorrent)?
    ) -> MediaDownload {
        let first = records[0]
        // The entry with a problem speaks for the whole pack.
        let states = records.map(\.downloadState)
        let queueState = states.min { $0.rank < $1.rank } ?? .queued
        // qBittorrent knows better whether it is paused or stalled.
        let state: MediaDownload.State
        switch queueState {
        case .blocked, .failed, .importing: state = queueState
        default: state = match?.torrent.downloadState ?? queueState
        }
        let size = match?.torrent.size ?? first.size
        var progress = match?.torrent.progress
        if progress == nil, let total = first.size, total > 0, let left = first.remaining {
            progress = min(max((total - left) / total, 0), 1)
        }
        var seen: Set<String> = []
        return MediaDownload(
            id: "\(snapshot.serviceID.uuidString)|\(key)",
            title: first.mediaTitle ?? first.title ?? "#\(first.id)",
            detail: detail(records), itemCount: records.count,
            serviceName: snapshot.serviceName, kind: snapshot.kind, state: state, size: size, progress: progress,
            speed: match?.torrent.downloadSpeed, secondsLeft: match?.torrent.eta ?? first.secondsLeft,
            messages: records.flatMap(\.messages).filter { seen.insert($0).inserted },
            queueEntry: .init(serviceID: snapshot.serviceID, kind: snapshot.kind, id: first.id),
            torrent: match.map { .init(serviceID: $0.snapshot.serviceID, serviceName: $0.snapshot.serviceName, hash: $0.torrent.hash) }
        )
    }

    /// "S02E05", "S02" for a pack, the album, or the release of an unknown media.
    private static func detail(_ records: [ServarrQueueRecord]) -> String? {
        let first = records[0]
        if let album = first.album { return album }
        guard let season = first.season else { return nil }
        if records.count == 1, let episode = first.episode { return episodeCode(season, episode) }
        return Set(records.compactMap(\.season)).count == 1 ? "S" + twoDigits(season) : nil
    }

    static func episodeCode(_ season: Int, _ episode: Int) -> String {
        "S\(twoDigits(season))E\(twoDigits(episode))"
    }

    private static func twoDigits(_ value: Int) -> String {
        (0..<10).contains(value) ? "0\(value)" : String(value)
    }
}

extension MediaDownload.State {
    /// Display order.
    var rank: Int {
        switch self {
        case .failed: 0
        case .blocked: 1
        case .downloading: 2
        case .importing: 3
        case .checking: 4
        case .stalled: 5
        case .queued: 6
        case .paused: 7
        case .completed: 8
        }
    }
}

extension ServarrQueueRecord {
    var downloadState: MediaDownload.State {
        switch trackedState {
        case "importblocked", "importfailed": return .blocked
        // Waiting to be imported is normal, with a warning it is stuck.
        case "importpending": return trackedStatus == "warning" || trackedStatus == "error" ? .blocked : .importing
        case "importing", "imported": return .importing
        case "failed", "failedpending": return .failed
        default: break
        }
        if trackedStatus == "error" || status == "failed" { return .failed }
        return switch status {
        case "downloadclientunavailable": .failed
        case "paused": .paused
        case "queued", "delay", "fallback": .queued
        case "completed": .importing
        case "warning": .stalled
        default: trackedStatus == "warning" ? .stalled : .downloading
        }
    }
}

// MARK: - Problems

extension MediaInventory {
    /// A torrent without a source is only a problem after a while.
    static let stallDelay: TimeInterval = 3_600
    /// Searches needed before calling an indexer silent.
    static let silentSearches = 5
    /// More for one that left no trace: it may have been left out on purpose.
    static let absentSearches = 10

    static func problems(_ snapshots: [MediaServiceSnapshot], downloads: [MediaDownload], now: Date) -> [MediaProblem] {
        var result: [MediaProblem] = []
        let addedOn = Dictionary(snapshots.flatMap(\.torrents).map { ($0.hash, $0.addedOn) }, uniquingKeysWith: { first, _ in first })
        for download in downloads {
            guard let serviceID = download.queueEntry?.serviceID ?? download.torrent?.serviceID else { continue }
            let kind: MediaProblem.Kind
            switch download.state {
            case .blocked: kind = .importBlocked
            case .failed: kind = .downloadFailed
            case .stalled:
                let added = download.torrent.flatMap { addedOn[$0.hash] ?? nil }
                if let added, now.timeIntervalSince(added) < stallDelay { continue }
                kind = .downloadStalled
            default: continue
            }
            result.append(MediaProblem(
                id: "download|\(download.id)", kind: kind, level: .warning, serviceID: serviceID, serviceName: download.serviceName,
                serviceKind: download.kind, subject: [download.title, download.detail].compactMap { $0 }.joined(separator: " · "),
                message: download.messages.first
            ))
        }
        var seenDisks: [MediaDisk] = []
        for snapshot in snapshots {
            func problem(_ id: String, _ kind: MediaProblem.Kind, _ level: HealthLevel, _ subject: String, _ message: String? = nil) {
                result.append(MediaProblem(
                    id: "\(snapshot.serviceID.uuidString)|\(id)", kind: kind, level: level, serviceID: snapshot.serviceID,
                    serviceName: snapshot.serviceName, serviceKind: snapshot.kind, subject: subject, message: message
                ))
            }
            for disk in snapshot.disks where disk.usage >= MediaDisk.warningUsage {
                // The same disk seen by several services, a few bytes apart.
                guard !seenDisks.contains(where: { $0.total == disk.total && abs($0.usage - disk.usage) < 0.0005 }) else { continue }
                seenDisks.append(disk)
                problem("disk|\(disk.path)", .diskAlmostFull(free: disk.free, total: disk.total),
                        disk.usage >= MediaDisk.criticalUsage ? .critical : .warning, disk.path)
            }
            for (name, id, kind) in indexerProblems(snapshot, now: now) { problem("indexer|\(id)", kind, .warning, name) }
            for (index, check) in snapshot.health.enumerated() where check.isProblem {
                // Said indexer by indexer above.
                if snapshot.kind == .prowlarr, check.source.hasPrefix("IndexerStatus") || check.source.hasPrefix("IndexerLongTermStatus") { continue }
                problem("health|\(index)|\(check.source)", .healthCheck, .warning, "", check.message)
            }
            if let review = snapshot.activity?.reviewTotal, review > 0 {
                problem("review", .musicToReview(count: review), .warning, "")
            }
        }
        return result.enumerated()
            .sorted { ($0.element.level == .critical ? 0 : 1, $0.offset) < ($1.element.level == .critical ? 0 : 1, $1.offset) }
            .map(\.element)
    }

    /// Indexers put aside, silent, or without any trace.
    static func indexerProblems(_ snapshot: MediaServiceSnapshot, now: Date) -> [(name: String, id: Int, kind: MediaProblem.Kind)] {
        let disabled = Dictionary(
            snapshot.indexerStatuses.compactMap { status in status.disabledUntil.map { (status.indexerID, $0) } },
            uniquingKeysWith: max
        )
        let byIndexer = Dictionary(grouping: snapshot.searches, by: \.indexerID)
        let someoneAnswers = snapshot.searches.contains { $0.results > 0 }
        return snapshot.indexers.filter(\.isEnabled).compactMap { indexer in
            if let until = disabled[indexer.id], until > now { return (indexer.name, indexer.id, .disabledIndexer(until: until)) }
            guard someoneAnswers else { return nil }
            guard let events = byIndexer[indexer.id] else {
                // Searches of its categories that got results elsewhere, on the
                // busiest other indexer (one search is one event per indexer).
                let relevant = byIndexer.values.map { events in
                    events.count { event in
                        event.isSearch && event.results > 0
                            && (event.categories.isEmpty || !event.categories.isDisjoint(with: indexer.categories))
                    }
                }
                let searches = relevant.max() ?? 0
                return searches >= absentSearches ? (indexer.name, indexer.id, .absentIndexer(searches: searches)) : nil
            }
            let searches = events.count(where: \.isSearch)
            guard searches >= silentSearches, events.allSatisfy({ $0.results == 0 }) else { return nil }
            return (indexer.name, indexer.id, .silentIndexer(searches: searches))
        }
    }
}

// MARK: - Calendar

extension MediaInventory {
    /// Days shown from today.
    public static let calendarDays = 30

    static func releases(_ snapshot: MediaServiceSnapshot, now: Date, calendar: Calendar) -> [MediaRelease] {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: calendarDays + 1, to: today) ?? .distantFuture
        func release(_ item: ServarrCalendarItem, _ kind: MediaRelease.Kind, _ title: String, _ detail: String?, _ date: Date, _ isAllDay: Bool) -> MediaRelease {
            MediaRelease(
                id: "\(snapshot.serviceID.uuidString)|\(item.id)", serviceID: snapshot.serviceID, kind: kind, title: title, detail: detail,
                date: date, isAllDay: isAllDay, isDownloaded: item.hasFile
            )
        }
        return snapshot.calendar.compactMap { item in
            switch snapshot.kind {
            case .radarr:
                // The film's next date: cinema, then online, then disc.
                let dates: [(MediaRelease.Kind, Date)] = [
                    (.movieInCinemas, item.inCinemas), (.movieDigital, item.digitalRelease), (.moviePhysical, item.physicalRelease),
                ].compactMap { kind, text in text.flatMap { day($0, calendar: calendar) }.map { (kind, $0) } }
                guard let next = dates.filter({ $0.1 >= today && $0.1 < end }).min(by: { $0.1 < $1.1 }) else { return nil }
                return release(item, next.0, item.title ?? "", nil, next.1, true)
            case .sonarr:
                guard let date = item.airDate, date >= today else { return nil }
                let code = item.season.flatMap { season in item.episode.map { episodeCode(season, $0) } }
                return release(item, .episode, item.parent ?? item.title ?? "", [code, item.title].compactMap { $0 }.joined(separator: " · "), date, false)
            case .lidarr:
                guard let date = item.releaseDate.flatMap({ day($0, calendar: calendar) }), date >= today else { return nil }
                return release(item, .album, item.parent ?? item.title ?? "", item.title, date, true)
            default:
                return nil
            }
        }
    }

    /// "2026-01-02T00:00:00Z" is a day, not a moment: the same day everywhere.
    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
