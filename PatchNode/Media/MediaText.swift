import SwiftUI
import PatchNodeCore
import MediaKit

extension MediaDownload.State {
    var title: String {
        switch self {
        case .downloading: String(localized: "Downloading")
        case .queued: String(localized: "Queued")
        case .paused: String(localized: "Paused")
        case .stalled: String(localized: "No source")
        case .checking: String(localized: "Checking")
        case .importing: String(localized: "Importing")
        case .completed: String(localized: "Downloaded")
        case .blocked: String(localized: "Import blocked")
        case .failed: String(localized: "Failed")
        }
    }

    var systemImage: String {
        switch self {
        case .downloading: "arrow.down.circle.fill"
        case .queued: "clock"
        case .paused: "pause.circle"
        case .stalled: "hourglass"
        case .checking: "magnifyingglass.circle"
        case .importing: "tray.and.arrow.down"
        case .completed: "checkmark.circle"
        case .blocked: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .failed: .red
        case .blocked, .stalled: .orange
        case .downloading, .importing: .accentColor
        case .queued, .paused, .checking, .completed: .secondary
        }
    }
}

extension MediaProblem {
    /// What is wrong, naming the indexer, the release or the disk.
    var title: String {
        switch kind {
        case .silentIndexer, .absentIndexer: String(localized: "Silent indexer: \(subject)")
        case .disabledIndexer: String(localized: "Indexer put aside: \(subject)")
        case .importBlocked: String(localized: "Import blocked: \(subject)")
        case .downloadFailed: String(localized: "Download failed: \(subject)")
        case .downloadStalled: String(localized: "No source: \(subject)")
        case .diskAlmostFull: String(localized: "Disk almost full: \(subject)")
        case .musicToReview: String(localized: "Music waiting for your choice")
        case .healthCheck: String(localized: "\(serviceName) reports a problem")
        }
    }

    /// Why, and what to do about it.
    var explanation: String {
        switch kind {
        case .silentIndexer(let searches):
            String(localized: "No result in its last \(searches) searches, while other indexers found some. Test it in Prowlarr, or disable it.")
        case .absentIndexer(let searches):
            String(localized: "No trace of it, while \(searches) searches it covers ran on another indexer. It may hold up every search: test it in Prowlarr, or disable it.")
        case .disabledIndexer(let until):
            String(localized: "Prowlarr stopped asking it after failures, until \(until.formatted(date: .abbreviated, time: .shortened)).")
        case .diskAlmostFull(let free, let total):
            String(localized: "\(Format.bytes(free)) left of \(Format.bytes(total)).")
        case .musicToReview(let count):
            String(localized: "\(count) tracks to choose in Aurral.")
        case .importBlocked:
            message ?? String(localized: "The files are there but couldn't be sorted. Open the service to import them by hand.")
        case .downloadFailed:
            message ?? String(localized: "The download client reports an error.")
        case .downloadStalled:
            message ?? String(localized: "Nobody shares this release at the moment. Another one may be faster.")
        case .healthCheck:
            message ?? ""
        }
    }

    var systemImage: String {
        switch kind {
        case .silentIndexer, .absentIndexer, .disabledIndexer: "antenna.radiowaves.left.and.right.slash"
        case .importBlocked: "tray.full"
        case .downloadFailed: "xmark.octagon"
        case .downloadStalled: "hourglass"
        case .diskAlmostFull: "externaldrive.badge.exclamationmark"
        case .musicToReview: "music.note.list"
        case .healthCheck: "stethoscope"
        }
    }

    /// The download it is about, if any (`MediaInventory` builds the ID).
    func download(in inventory: MediaInventory) -> MediaDownload? {
        inventory.downloads.first { "download|\($0.id)" == id }
    }
}

extension MediaRelease {
    var kindTitle: String {
        switch kind {
        case .movieInCinemas: String(localized: "In cinemas")
        case .movieDigital: String(localized: "Online release")
        case .moviePhysical: String(localized: "Disc release")
        case .episode: String(localized: "Episode")
        case .album: String(localized: "Album")
        }
    }

    var systemImage: String {
        switch kind {
        case .movieInCinemas, .movieDigital, .moviePhysical: "film"
        case .episode: "tv"
        case .album: "music.note"
        }
    }
}

extension MediaSearchResult.Kind {
    var sectionTitle: LocalizedStringKey {
        switch self {
        case .movie: "Films"
        case .series: "Series"
        case .album: "Albums"
        case .track: "Tracks"
        }
    }

    var systemImage: String {
        switch self {
        case .movie: "film"
        case .series: "tv"
        case .album: "square.stack"
        case .track: "music.note"
        }
    }
}

extension MediaSearchResult.Availability {
    /// nil: nothing to say, it can be requested.
    var title: String? {
        switch self {
        case .notRequested: nil
        case .requested: String(localized: "Requested")
        case .partiallyAvailable: String(localized: "Partly available")
        case .available: String(localized: "Available")
        }
    }

    var color: Color {
        switch self {
        case .available: .green
        case .partiallyAvailable, .requested: .orange
        case .notRequested: .secondary
        }
    }
}
