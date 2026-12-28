import Foundation
import Testing
import PatchNodeCore
@testable import MediaKit

private typealias F = Fixtures

@Suite("MediaProvider")
struct MediaProviderTests {
    private func provider(_ kind: ServiceKind, url: URL? = nil, httpClient: any HTTPClientProtocol) -> MediaProvider {
        MediaProvider(
            id: F.serviceID, kind: kind, displayName: "Test", baseURL: url ?? F.url(kind), credential: F.credential(kind), httpClient: httpClient
        )
    }

    /// `outcome` on every path but qBittorrent's login, which succeeds.
    private func fake(_ outcome: FakeHTTPClient.Outcome) -> FakeHTTPClient {
        FakeHTTPClient(routes: [F.loginPath: .login(setCookie: F.cookieA)], fallback: outcome)
    }

    private func load(_ kind: ServiceKind, _ http: FakeHTTPClient) async throws -> MediaServiceSnapshot {
        try await MediaProvider.loadSnapshot(
            kind: kind, baseURL: F.url(kind), credential: F.credential(kind), serviceID: F.serviceID, serviceName: "Test",
            tokenCache: AccessTokenCache(), httpClient: http
        )
    }

    private func describe(_ status: HealthStatus) -> String {
        switch status {
        case .ok: "ok"
        case .degraded(let message): "degraded: \(message)"
        case .unreachable(let error): "unreachable: \(error)"
        case .unauthorized: "unauthorized"
        }
    }

    // MARK: healthCheck

    @Test func everyMediaKindIsSupported() {
        #expect(Set(MediaProvider.supportedKinds) == Set(ServiceCategory.media.kinds))
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func healthCheckOkSendsTheCredentialOnlyInItsPlace(kind: ServiceKind) async throws {
        let http = FakeHTTPClient(routes: [F.loginPath: .login(setCookie: F.cookieA), F.checkPath(kind): .json(F.checkBody(kind))])
        #expect(describe(try await provider(kind, httpClient: http).healthCheck()) == "ok")
        let specs = await http.receivedSpecs
        #expect(specs.map(\.url.path) == (kind == .qBittorrent ? [F.loginPath] : []) + [F.checkPath(kind)])
        let last = try #require(specs.last)
        switch kind {
        case .qBittorrent: #expect(last.headers == ["Cookie": F.cookieA])
        case .plex: #expect(last.headers["X-Plex-Token"] == F.plexToken)
        default: #expect(last.headers == ["X-Api-Key": F.apiKey])
        }
        for spec in specs {
            #expect(!spec.url.absoluteString.contains("fake-"))
            #expect(!spec.redactedDescription.contains("fake-"))
        }
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func healthCheck401And403AreUnauthorizedWithoutRetry(kind: ServiceKind) async throws {
        // For qBittorrent, the login itself refuses.
        for outcome in [FakeHTTPClient.Outcome.unauthorized, .forbidden] {
            let http = FakeHTTPClient(outcome)
            #expect(describe(try await provider(kind, httpClient: http).healthCheck()) == "unauthorized")
            #expect(await http.receivedSpecs.count == 1)
        }
    }

    /// An expired session is told apart in `QBittorrentClientTests`.
    @Test func healthCheckRefusedRightAfterSigningInIsUnauthorized() async throws {
        #expect(describe(try await provider(.qBittorrent, httpClient: fake(.forbidden)).healthCheck()) == "unauthorized")
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func healthCheckTransportFailures(kind: ServiceKind) async throws {
        let cases: [(FakeHTTPClient.Outcome, String)] = [
            (.timeout, "unreachable: unreachable"), (.failure(HTTPClientError.blockedByProxy), "unreachable: blockedByProxy"),
            (.serverError, "degraded: HTTP 500"), (.invalidJSON, "degraded: invalid response"), (.emptyBody, "degraded: invalid response"),
            (.failure(HTTPClientError.invalidResponse), "degraded: invalid response"),
        ]
        for (outcome, expected) in cases {
            #expect(describe(try await provider(kind, httpClient: fake(outcome)).healthCheck()) == expected)
        }
    }

    @Test func healthCheckNamesTheWrongApplicationCutShort() async throws {
        let sonarr = provider(.sonarr, httpClient: FakeHTTPClient(.json(#"{"appName":"Radarr"}"#)))
        #expect(describe(try await sonarr.healthCheck()) == "degraded: Radarr")
        let long = String(repeating: "x", count: 500)
        let radarr = provider(.radarr, httpClient: FakeHTTPClient(.json(#"{"appName":"\#(long)"}"#)))
        #expect(describe(try await radarr.healthCheck()) == "degraded: \(long.prefix(40))")
    }

    @Test func healthCheckUnsupportedKindSendsNothing() async throws {
        let http = FakeHTTPClient(.json("{}"))
        #expect(describe(try await provider(.grafana, httpClient: http).healthCheck()) == "degraded: unsupported service")
        #expect(await http.receivedSpecs.isEmpty)
        await #expect(throws: MediaProviderError.unsupportedKind) { try await load(.grafana, http) }
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func healthCheckPropagatesCancellation(kind: ServiceKind) async throws {
        await #expect(throws: CancellationError.self) {
            _ = try await provider(kind, httpClient: FakeHTTPClient(.failure(CancellationError()))).healthCheck()
        }
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func healthCheckRefusesPlainHTTPBeforeAnyNetworkAccess(kind: ServiceKind) async throws {
        // Real HTTPClient: the scheme is checked before any URLSession call.
        let status = try await provider(kind, url: URL(string: "http://insecure.example.invalid")!, httpClient: HTTPClient()).healthCheck()
        #expect(describe(status) == "unreachable: unreachable")
    }

    // MARK: loadSnapshot

    @Test(arguments: MediaProvider.supportedKinds)
    func snapshotLoadsWhenOnlyTheMainReadAnswers(kind: ServiceKind) async throws {
        for failure in [FakeHTTPClient.Outcome.serverError, .forbidden, .unauthorized, .timeout, .invalidJSON] {
            let http = FakeHTTPClient(
                routes: [F.loginPath: .login(setCookie: F.cookieA), F.mainPath(kind): .json(F.mainBody(kind))], fallback: failure
            )
            let snapshot = try await load(kind, http)
            #expect(snapshot.health.isEmpty && snapshot.disks.isEmpty && snapshot.calendar.isEmpty && snapshot.searches.isEmpty)
            switch kind {
            case .radarr, .sonarr, .lidarr: #expect(snapshot.queue?.records.count == 1)
            case .prowlarr: #expect(snapshot.indexers.count == 1)
            case .qBittorrent: #expect(snapshot.torrents.count == 1)
            case .seerr: #expect(snapshot.pendingRequests == 2)
            case .aurral: #expect(snapshot.activity?.groupTotal == 3)
            default: #expect(snapshot.libraries.map(\.title) == ["Films"])
            }
        }
    }

    @Test(arguments: MediaProvider.supportedKinds)
    func refusedKeyIsSentOnlyOnce(kind: ServiceKind) async throws {
        for (outcome, expected) in [(FakeHTTPClient.Outcome.unauthorized, ServiceProviderError.unauthorized), (.forbidden, .forbidden)] {
            let http = FakeHTTPClient(outcome)
            await #expect(throws: expected) { try await load(kind, http) }
            #expect(await http.receivedSpecs.count == 1)
        }
    }

    @Test func servarrSnapshotReadsEverything() async throws {
        let http = FakeHTTPClient(routes: [
            "/api/v3/queue": .json(F.queue([F.record(1)])), "/api/v3/health": .json(#"[{"source":"A","type":"error","message":"m"}]"#),
            "/api/v3/diskspace": .json(#"[{"path":"/media","freeSpace":1,"totalSpace":2}]"#), "/api/v3/calendar": .json(#"[{"id":1}]"#),
        ])
        let snapshot = try await load(.radarr, http)
        #expect(snapshot.health.count == 1)
        #expect(snapshot.disks.count == 1)
        #expect(snapshot.calendar.count == 1)
        let paths = await http.receivedPaths
        #expect(paths.first == "/api/v3/queue")
        #expect(Set(paths) == ["/api/v3/queue", "/api/v3/health", "/api/v3/diskspace", "/api/v3/calendar"])
        #expect(paths.count == 4)
    }

    @Test func finishedTorrentsAreLeftOut() async throws {
        let http = FakeHTTPClient(routes: [
            F.loginPath: .login(setCookie: F.cookieA),
            F.infoPath: .json("[\(F.torrent(F.hashA)),\(F.torrent(F.hashB, state: "uploading", progress: 1))]"),
        ])
        #expect(try await load(.qBittorrent, http).torrents.map(\.hash) == [F.hashA])
    }

    @Test func cancellationOfASecondaryReadGoesThrough() async throws {
        let http = FakeHTTPClient(routes: [F.mainPath(.radarr): .json(F.mainBody(.radarr))], fallback: .failure(CancellationError()))
        await #expect(throws: CancellationError.self) { try await load(.radarr, http) }
    }

    @Test func summaryCountsDownloadsAndProblems() async throws {
        let http = FakeHTTPClient(routes: [F.mainPath(.sonarr): .json(F.queue([F.record(1), F.record(2, state: "failed")]))])
        let summary = try await provider(.sonarr, httpClient: http).summary()
        #expect(summary.headline == "2")
        #expect(summary.details == ["downloads": "2", "problems": "1"])
    }
}
