import Foundation
import Testing
import PatchNodeCore
@testable import MediaKit

/// The demo responder through the real `HTTPClient`. Each test registers its own
/// hosts: the registry is shared by the whole process.
struct MediaDemoTests {
    private struct Demo {
        let http = HTTPClient(sessions: RenewableSession(make: HTTPClient.makeSession), label: nil, log: nil)
        let cache = AccessTokenCache()
        let prefix = UUID().uuidString.lowercased()

        init() {
            for kind in MediaProvider.supportedKinds {
                DemoServer.register(MediaDemoResponder(kind: kind), host: "\(kind.rawValue.lowercased())-\(prefix).\(DemoServer.domain)")
            }
        }

        func url(_ kind: ServiceKind) -> URL {
            URL(string: "https://\(kind.rawValue.lowercased())-\(prefix).\(DemoServer.domain)")!
        }

        func service(_ kind: ServiceKind) -> DemoService { DemoCatalog.services.first { $0.kind == kind }! }

        func load(_ kinds: [ServiceKind]) async throws -> MediaInventory {
            var snapshots: [MediaServiceSnapshot] = []
            for kind in kinds {
                let service = service(kind)
                snapshots.append(try await MediaProvider.loadSnapshot(
                    kind: kind, baseURL: url(kind), credential: service.credential, serviceID: service.id, serviceName: service.name,
                    tokenCache: cache, httpClient: http
                ))
            }
            return MediaInventory(snapshots: snapshots)
        }

        var qBittorrent: QBittorrentClient {
            let service = service(.qBittorrent)
            return QBittorrentClient(
                baseURL: url(.qBittorrent), serviceID: service.id, credential: service.credential, tokenCache: cache, httpClient: http
            )
        }
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func everyKindPassesItsConnectionTest(kind: ServiceKind) async throws {
        let demo = Demo()
        let provider = MediaProvider(
            id: UUID(), kind: kind, displayName: "Demo", baseURL: demo.url(kind), credential: demo.service(kind).credential, httpClient: demo.http
        )
        guard case .ok = try await provider.healthCheck() else {
            Issue.record("\(kind) is not ok in the demo")
            return
        }
    }

    @Test func wholeDemoLoads() async throws {
        let inventory = try await Demo().load(MediaProvider.supportedKinds)
        // Film and season pack merged with their torrents, one blocked import, one paused image.
        #expect(inventory.downloads.count == 4)
        #expect(inventory.downloads.count { $0.torrent != nil && $0.queueEntry != nil } == 2)
        #expect(inventory.downloads.first { $0.kind == .sonarr }?.itemCount == 8)
        #expect(inventory.downloads.count { $0.state == .paused } == 1)
        let kinds = inventory.problems.map(\.kind)
        #expect(kinds.count == 5)
        // The same disk in Radarr, Sonarr and Lidarr.
        #expect(kinds.count { if case .diskAlmostFull = $0 { true } else { false } } == 1)
        #expect(kinds.contains(.importBlocked))
        #expect(kinds.contains(.healthCheck))
        #expect(kinds.contains(.silentIndexer(searches: 6)))
        #expect(kinds.contains { if case .disabledIndexer = $0 { true } else { false } })
        #expect(inventory.releases.count == 6)
        #expect(Set(inventory.releases.map(\.kind)) == [.movieDigital, .movieInCinemas, .episode, .album])
        #expect(inventory.libraries.map(\.library.title) == ["Films", "Series", "Music"])
        #expect(inventory.music.map(\.title) == ["Slow Weather"])
        #expect(inventory.pendingRequests == 1)
        #expect(inventory.level(failedServices: 0, totalServices: 8) == .warning)
    }

    @Test func pauseResumeAndDeleteAreRemembered() async throws {
        let demo = Demo()
        let paused = try #require(try await demo.load([.qBittorrent]).downloads.first { $0.state == .paused }?.torrent)
        try await demo.qBittorrent.resume(hash: paused.hash)
        #expect(try await demo.load([.qBittorrent]).downloads.allSatisfy { $0.state == .downloading })
        try await demo.qBittorrent.pause(hash: paused.hash)
        #expect(try await demo.load([.qBittorrent]).downloads.count { $0.state == .paused } == 1)
        try await demo.qBittorrent.delete(hash: paused.hash, deleteFiles: true)
        #expect(try await demo.load([.qBittorrent]).downloads.contains { $0.torrent == paused } == false)
    }

    @Test func removingAQueueEntryIsRemembered() async throws {
        let demo = Demo()
        let entry = try #require(try await demo.load([.radarr]).downloads.first { $0.state == .blocked }?.queueEntry)
        try await ServarrClient(kind: .radarr, baseURL: demo.url(.radarr), apiKey: "demo-api-key", httpClient: demo.http)
            .removeFromQueue(id: entry.id, blocklist: true)
        let after = try await demo.load([.radarr]).downloads
        #expect(after.count == 1)
        #expect(!after.contains { $0.queueEntry == entry })
    }

    /// A season pack is removed through one of its entries: the whole pack goes.
    @Test func removingASeasonPackRemovesEveryEpisode() async throws {
        let demo = Demo()
        let entry = try #require(try await demo.load([.sonarr]).downloads.first?.queueEntry)
        try await ServarrClient(kind: .sonarr, baseURL: demo.url(.sonarr), apiKey: "demo-api-key", httpClient: demo.http)
            .removeFromQueue(id: entry.id, blocklist: false)
        #expect(try await demo.load([.sonarr]).downloads.isEmpty)
    }

    @Test func seerrSearchAndRequest() async throws {
        let demo = Demo()
        let client = SeerrClient(baseURL: demo.url(.seerr), apiKey: "demo-api-key", httpClient: demo.http)
        let film = try #require(try await client.search("northbound", language: "en").first)
        #expect(film.canRequest)
        #expect(try await client.request(try #require(film.request)) == .requested)
        #expect(try await client.search("northbound", language: "en").map(\.availability) == [.requested])
        #expect(try await client.search("a&b c'\u{E9}+", language: "en").count == 5)
    }

    @Test func aurralSearchAndRequests() async throws {
        let demo = Demo()
        let client = AurralClient(baseURL: demo.url(.aurral), apiKey: "demo-api-key", httpClient: demo.http)
        let results = try await client.search("paper kites")
        #expect(results.map(\.kind) == [.album, .track])
        for result in results {
            #expect(try await client.request(try #require(result.request)) == .requested)
        }
    }

    @Test func plexScanShowsTheLibraryScanning() async throws {
        let demo = Demo()
        let client = PlexClient(baseURL: demo.url(.plex), token: "demo-api-key", httpClient: demo.http)
        try await client.scan(libraryKey: "2")
        #expect(try await client.libraries().filter(\.isScanning).map(\.key) == ["2"])
    }
}
