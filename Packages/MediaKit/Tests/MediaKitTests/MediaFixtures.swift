import Foundation
import PatchNodeCore
@testable import MediaKit

/// Fictitious titles, reserved `.invalid` hosts and obviously fake secrets only.
enum Fixtures {
    static let serviceID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    static let otherServiceID = UUID(uuidString: "99999999-2222-3333-4444-555555555555")!
    static let apiKey = "fake-api-key-1234"
    static let plexToken = "fake-plex-token-1234"
    static let qbCredential = "monitor:fake-p@ss:w&rd+1"
    static let hashA = String(repeating: "ab", count: 20)
    static let hashB = String(repeating: "cd", count: 20)
    static let hashC = String(repeating: "ef", count: 20)

    static func url(_ kind: ServiceKind) -> URL {
        URL(string: "https://\(kind.rawValue.lowercased()).example.invalid")!
    }

    static func credential(_ kind: ServiceKind) -> String {
        switch kind {
        case .qBittorrent: qbCredential
        case .plex: plexToken
        default: apiKey
        }
    }

    // MARK: qBittorrent

    static let loginPath = "/api/v2/auth/login"
    static let infoPath = "/api/v2/torrents/info"
    static let cookieA = "SID=fake-session-a"
    static let cookieB = "QBT_SID_8080=fake-session-b"

    static func torrent(
        _ hash: String, name: String = "Quiet.Orbit.1080p", state: String = "downloading", progress: Double = 0.5,
        size: Double = 1000, speed: Double = 100, eta: Int = 60, category: String = "films", addedOn: Double = 1_700_000_000
    ) -> String {
        """
        {"hash":"\(hash)","name":"\(name)","state":"\(state)","progress":\(progress),"size":\(size),"amount_left":\(size * (1 - progress)),\
        "dlspeed":\(speed),"eta":\(eta),"category":"\(category)","added_on":\(addedOn)}
        """
    }

    // MARK: Servarr

    /// A queue entry; `extra` is appended as is (starting with a comma).
    static func record(
        _ id: Int, title: String = "Quiet.Orbit.1080p", status: String = "downloading", tracked: String = "ok",
        state: String = "downloading", downloadID: String? = nil, extra: String = ""
    ) -> String {
        """
        {"id":\(id),"title":"\(title)","status":"\(status)","trackedDownloadStatus":"\(tracked)","trackedDownloadState":"\(state)",\
        "size":1000,"sizeleft":250,"timeleft":"00:10:00"\(downloadID.map { ",\"downloadId\":\"\($0)\"" } ?? "")\(extra)}
        """
    }

    static func queue(_ records: [String], total: Int? = nil) -> String {
        #"{"page":1,"totalRecords":\#(total ?? records.count),"records":[\#(records.joined(separator: ","))]}"#
    }

    // MARK: Main read of each kind

    static func mainPath(_ kind: ServiceKind) -> String {
        switch kind {
        case .radarr, .sonarr: "/api/v3/queue"
        case .lidarr: "/api/v1/queue"
        case .prowlarr: "/api/v1/indexer"
        case .qBittorrent: infoPath
        case .seerr: "/api/v1/request/count"
        case .aurral: "/api/requests/overview"
        default: "/library/sections"
        }
    }

    static func mainBody(_ kind: ServiceKind) -> String {
        switch kind {
        case .radarr, .sonarr, .lidarr: queue([record(1)])
        case .prowlarr: #"[{"id":1,"name":"Test indexer","enable":true}]"#
        case .qBittorrent: "[\(torrent(hashA))]"
        case .seerr: #"{"total":9,"pending":2}"#
        case .aurral: #"{"groups":{"total":3,"items":[{"key":"request:1","title":"Slow Weather","subtitle":"","remaining":4}]},"review":{"total":2},"paused":true}"#
        default: #"{"MediaContainer":{"size":1,"Directory":[{"key":"1","title":"Films","type":"movie","refreshing":false}]}}"#
        }
    }

    /// Request of the connection test.
    static func checkPath(_ kind: ServiceKind) -> String {
        switch kind {
        case .radarr, .sonarr: "/api/v3/system/status"
        case .lidarr: "/api/v1/system/status"
        default: mainPath(kind)
        }
    }

    static func checkBody(_ kind: ServiceKind) -> String {
        switch kind {
        case .radarr: #"{"appName":"Radarr","version":"5.0"}"#
        case .sonarr: #"{"appName":"Sonarr","version":"4.0"}"#
        case .lidarr: #"{"appName":"Lidarr","version":"2.0"}"#
        default: mainBody(kind)
        }
    }

    static func date(_ text: String) -> Date { RFC3339Timestamp.parse(text)! }

    static func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    static func snapshot(_ kind: ServiceKind, id: UUID = serviceID) -> MediaServiceSnapshot {
        MediaServiceSnapshot(serviceID: id, serviceName: "Test \(kind.rawValue)", kind: kind)
    }

    static func queueSnapshot(_ kind: ServiceKind, _ records: [String]) throws -> MediaServiceSnapshot {
        var result = snapshot(kind)
        result.queue = try decode(queue(records))
        return result
    }

    static func torrentSnapshot(_ torrents: [String]) throws -> MediaServiceSnapshot {
        var result = snapshot(.qBittorrent, id: otherServiceID)
        result.torrents = try decode("[\(torrents.joined(separator: ","))]")
        return result
    }
}
