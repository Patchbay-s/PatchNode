import Foundation
import PatchNodeCore

public struct MediaDisk: Sendable, Hashable {
    public let path: String
    /// Bytes.
    public let free: Double
    public let total: Double

    /// Used share from which a disk is reported, and from which it is urgent.
    public static let warningUsage = 0.90
    public static let criticalUsage = 0.97

    init?(path: String?, free: Double?, total: Double?) {
        guard let path, let free, let total, total > 0, free >= 0, free <= total else { return nil }
        self.path = path; self.free = free; self.total = total
    }

    public var usage: Double { (total - free) / total }
}

/// One download, whatever says it: the queue of Radarr, Sonarr or Lidarr,
/// qBittorrent, or both for the same torrent.
public struct MediaDownload: Sendable, Hashable, Identifiable {
    public enum State: Sendable, Hashable {
        case downloading, queued, paused, stalled, checking, importing, completed
        /// Downloaded, but the import needs the user.
        case blocked
        case failed
    }

    /// The entry of a Radarr, Sonarr or Lidarr queue.
    public struct QueueEntry: Sendable, Hashable {
        public let serviceID: UUID
        public let kind: ServiceKind
        public let id: Int
    }

    public struct Torrent: Sendable, Hashable {
        public let serviceID: UUID
        /// The one that pauses and resumes, not Radarr or Sonarr.
        public let serviceName: String
        public let hash: String
    }

    public let id: String
    /// Film, series, artist or name of the release.
    public let title: String
    /// Episode, album, or the category of a torrent.
    public let detail: String?
    /// Episodes or tracks sharing this download (season pack).
    public let itemCount: Int
    public let serviceName: String
    public let kind: ServiceKind
    public let state: State
    /// Bytes.
    public let size: Double?
    /// 0…1.
    public let progress: Double?
    /// Bytes per second.
    public let speed: Double?
    public let secondsLeft: Int?
    /// Why it is blocked, in the service's own words.
    public let messages: [String]
    public let queueEntry: QueueEntry?
    public let torrent: Torrent?

    /// Only qBittorrent can pause: the queues of Radarr and Sonarr can't.
    public var canPause: Bool {
        guard torrent != nil else { return false }
        return switch state {
        case .downloading, .queued, .stalled, .checking: true
        default: false
        }
    }

    public var canResume: Bool { torrent != nil && state == .paused }
}

/// A request, album or playlist Aurral is working on.
public struct MusicActivity: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    /// Tracks still to find.
    public let remaining: Int

    enum CodingKeys: CodingKey { case key, title, subtitle, remaining }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = c.lenientString(.key) else {
            throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "group without key")
        }
        id = key
        title = c.lenientString(.title) ?? ""
        subtitle = c.lenientString(.subtitle).flatMap { $0.isEmpty ? nil : $0 }
        remaining = c.lenientInt(.remaining) ?? 0
    }
}

/// Something that keeps films, series or music from arriving.
public struct MediaProblem: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        /// Searched `searches` times lately without a single result, while
        /// others found some.
        case silentIndexer(searches: Int)
        /// Enabled, but not one answer in the history although `searches`
        /// searches of its categories ran on the others.
        case absentIndexer(searches: Int)
        /// Put aside by Prowlarr after failures.
        case disabledIndexer(until: Date)
        case importBlocked
        case downloadFailed
        case downloadStalled
        /// Bytes.
        case diskAlmostFull(free: Double, total: Double)
        /// Music tracks waiting for the user's choice.
        case musicToReview(count: Int)
        /// A health check of the service itself.
        case healthCheck
    }

    public let id: String
    public let kind: Kind
    public let level: HealthLevel
    public let serviceID: UUID
    public let serviceName: String
    public let serviceKind: ServiceKind
    /// Indexer, release, disk…; empty for a health check.
    public let subject: String
    /// The service's own words.
    public let message: String?
}

public struct MediaRelease: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case movieInCinemas, movieDigital, moviePhysical, episode, album
    }

    public let id: String
    public let serviceID: UUID
    public let kind: Kind
    /// Film, series or artist.
    public let title: String
    /// "S02E05 · Title" or the album's name.
    public let detail: String?
    public let date: Date
    /// A day without a time.
    public let isAllDay: Bool
    public let isDownloaded: Bool
}

public struct MediaSearchResult: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable, CaseIterable {
        case movie, series, album, track
    }

    public enum Availability: Sendable, Hashable {
        case notRequested, requested, partiallyAvailable, available
    }

    /// What is sent to ask for it.
    public enum Request: Sendable, Hashable {
        case movie(tmdbID: Int)
        case series(tmdbID: Int)
        case album(Album)
        case track(Track)

        public struct Album: Sendable, Hashable {
            public let mbid: String
            public let name: String
            public let artistMBID: String
            public let artistName: String
        }

        public struct Track: Sendable, Hashable {
            public let name: String
            public let artistName: String
            public let albumName: String?
            public let mbid: String?
            public let albumMBID: String?
            public let artistMBID: String?
            public let durationMS: Int?
        }
    }

    public let kind: Kind
    public let title: String
    public let subtitle: String?
    public let year: Int?
    public let overview: String?
    public let availability: Availability
    /// nil when the service lacks something to ask for it.
    public let request: Request?

    public var id: String {
        switch request {
        case .movie(let id): "movie-\(id)"
        case .series(let id): "series-\(id)"
        case .album(let album): "album-\(album.mbid)"
        case .track(let track): "track-\(track.mbid ?? "")-\(track.artistName)-\(track.name)-\(track.albumName ?? "")"
        case nil: "\(kind)-\(title)-\(subtitle ?? "")-\(year ?? 0)"
        }
    }

    /// A partly available series can be asked for again: its missing seasons.
    public var canRequest: Bool {
        guard request != nil else { return false }
        return availability == .notRequested || (availability == .partiallyAvailable && kind == .series)
    }
}

public enum MediaRequestOutcome: Sendable, Hashable {
    case requested
    /// Already there or already asked for: nothing changed.
    case alreadyRequested
}
