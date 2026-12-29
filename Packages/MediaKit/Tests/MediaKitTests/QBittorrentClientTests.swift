import Foundation
import Testing
import PatchNodeCore
@testable import MediaKit

private typealias F = Fixtures

@Suite("QBittorrentClient")
struct QBittorrentClientTests {
    private func routes(
        login: FakeHTTPClient.Outcome = .login(setCookie: "\(F.cookieA); HttpOnly; path=/"),
        info: FakeHTTPClient.Outcome = .json("[]"), _ more: [String: FakeHTTPClient.Outcome] = [:]
    ) -> FakeHTTPClient {
        FakeHTTPClient(routes: [F.loginPath: login, F.infoPath: info].merging(more) { _, new in new })
    }

    private func client(
        _ fake: FakeHTTPClient, url: URL = F.url(.qBittorrent), credential: String = F.qbCredential, cache: AccessTokenCache = AccessTokenCache()
    ) -> QBittorrentClient {
        QBittorrentClient(baseURL: url, serviceID: F.serviceID, credential: credential, tokenCache: cache, httpClient: fake)
    }

    // MARK: Login

    @Test func logsInWithAnEncodedFormThenSendsTheCookie() async throws {
        let fake = routes()
        _ = try await client(fake).torrents()
        let specs = await fake.receivedSpecs
        #expect(specs.map(\.url.path) == [F.loginPath, F.infoPath])
        #expect(specs[0].method == .post)
        #expect(specs[0].headers == ["Content-Type": "application/x-www-form-urlencoded"])
        // The password holds ":", "@", "&" and "+".
        #expect(specs[0].body.map { String(decoding: $0, as: UTF8.self) } == "username=monitor&password=fake-p%40ss%3Aw%26rd%2B1")
        #expect(specs[1].method == .get)
        #expect(specs[1].headers == ["Cookie": F.cookieA])
        for spec in specs {
            #expect(!spec.redactedDescription.contains("fake-"))
        }
    }

    @Test(arguments: ["", "no-colon", ":fake-pass", "monitor:", ":"])
    func incompleteCredentialIsUnauthorizedWithoutAnyRequest(credential: String) async throws {
        let fake = routes()
        await #expect(throws: ServiceProviderError.unauthorized) { try await client(fake, credential: credential).torrents() }
        #expect(await fake.receivedSpecs.isEmpty)
    }

    @Test(arguments: ["Fails.", "Fails.\n"])
    func loginAnswering200FailsIsUnauthorizedAndNotCached(answer: String) async throws {
        let fake = routes(login: .json(answer))
        let cache = AccessTokenCache()
        await #expect(throws: ServiceProviderError.unauthorized) { try await client(fake, cache: cache).torrents() }
        #expect(await fake.receivedPaths == [F.loginPath])
        #expect(await cache.cachedCount == 0)
    }

    @Test func login204IsAccepted() async throws {
        let fake = routes(login: .login("", status: 204, setCookie: "\(F.cookieB); path=/"))
        _ = try await client(fake).torrents()
        #expect(await fake.receivedSpecs.last?.headers["Cookie"] == F.cookieB)
    }

    @Test func loginWithoutCookieWorksWithoutCookieHeader() async throws {
        let fake = routes(login: .json("Ok."))
        _ = try await client(fake).torrents()
        #expect(await fake.receivedPaths == [F.loginPath, F.infoPath])
        #expect(await fake.receivedSpecs.last?.headers["Cookie"] == nil)
    }

    @Test func loginFailuresAreDistinctAndSentOnce() async throws {
        let cases: [(FakeHTTPClient.Outcome, ServiceProviderError)] = [
            (.unauthorized, .unauthorized), (.forbidden, .forbidden), (.timeout, .unreachable), (.serverError, .unexpectedStatus(500)),
            (.invalidJSON, .invalidResponse), (.emptyBody, .invalidResponse), (.failure(HTTPClientError.blockedByProxy), .blockedByProxy),
        ]
        for (outcome, expected) in cases {
            let fake = routes(login: outcome)
            await #expect(throws: expected) { try await client(fake).torrents() }
            #expect(await fake.receivedPaths == [F.loginPath])
        }
    }

    // MARK: Cookie

    @Test(arguments: [
        ("SID=fake-a; HttpOnly; SameSite=Strict; path=/", "SID=fake-a"),
        ("QBT_SID_8080=fake-b; HttpOnly; path=/", "QBT_SID_8080=fake-b"),
        ("proxy=fake-x; Expires=Wed, 01 Jan 2031 00:00:00 GMT; path=/, SID=fake-c; path=/", "SID=fake-c"),
        ("SID=fake==; path=/", "SID=fake=="),
    ])
    func sessionCookieIsFoundAmongOthers(header: String, expected: String) {
        #expect(QBittorrentClient.sessionCookie(in: header) == expected)
    }

    @Test(arguments: ["", "SID=; path=/", "OTHER_SID=fake; path=/", "sid=fake", "proxy=fake-x; path=/"])
    func otherCookiesAreIgnored(header: String) {
        #expect(QBittorrentClient.sessionCookie(in: header) == nil)
    }

    @Test func loginIsCachedAcrossCallsAndClients() async throws {
        let fake = routes(["/api/v2/torrents/stop": .json("")])
        let cache = AccessTokenCache()
        _ = try await client(fake, cache: cache).torrents()
        _ = try await client(fake, cache: cache).torrents()
        try await client(fake, cache: cache).pause(hash: F.hashA)
        #expect(await fake.receivedPaths == [F.loginPath, F.infoPath, F.infoPath, "/api/v2/torrents/stop"])
    }

    @Test func concurrentCallsShareOneLogin() async throws {
        let fake = routes()
        let client = client(fake)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { _ = try await client.torrents() } }
            try await group.waitForAll()
        }
        #expect(await fake.receivedPaths.count { $0 == F.loginPath } == 1)
        #expect(await fake.receivedPaths.count { $0 == F.infoPath } == 8)
    }

    @Test func cookieIsNeverReusedForAnotherServerOrCredential() async throws {
        let cache = AccessTokenCache()
        _ = try await client(routes(), cache: cache).torrents()

        let other = routes(login: .login(setCookie: F.cookieB))
        _ = try await client(other, url: URL(string: "https://other.example.invalid")!, cache: cache).torrents()
        #expect(await other.receivedPaths == [F.loginPath, F.infoPath])
        #expect(await other.receivedSpecs.compactMap { $0.headers["Cookie"] } == [F.cookieB])

        let changed = routes(login: .login(setCookie: "SID=fake-session-c"))
        _ = try await client(changed, url: URL(string: "https://other.example.invalid")!, credential: "monitor:fake-new", cache: cache).torrents()
        #expect(await changed.receivedPaths == [F.loginPath, F.infoPath])
        #expect(await changed.receivedSpecs.compactMap { $0.headers["Cookie"] } == ["SID=fake-session-c"])
    }

    @Test func expiredSessionIsForgottenAndNothingIsSentTwice() async throws {
        let cache = AccessTokenCache()
        _ = try await client(routes(), cache: cache).torrents()
        let fake = routes(info: .forbidden)
        await #expect(throws: ServiceProviderError.unexpectedStatus(403)) { try await client(fake, cache: cache).torrents() }
        #expect(await fake.receivedPaths == [F.infoPath])
        #expect(await cache.cachedCount == 0)
        // The next refresh signs in again.
        let next = routes()
        _ = try await client(next, cache: cache).torrents()
        #expect(await next.receivedPaths == [F.loginPath, F.infoPath])
    }

    @Test func expiredSessionDuringAnActionIsNotReplayed() async throws {
        let cache = AccessTokenCache()
        _ = try await client(routes(), cache: cache).torrents()
        let fake = routes(["/api/v2/torrents/stop": .forbidden])
        await #expect(throws: ServiceProviderError.unexpectedStatus(403)) { try await client(fake, cache: cache).pause(hash: F.hashA) }
        #expect(await fake.receivedPaths == ["/api/v2/torrents/stop"])
        #expect(await cache.cachedCount == 0)
    }

    @Test func refusalRightAfterSigningInPausesTheService() async throws {
        let fake = routes(info: .forbidden)
        let cache = AccessTokenCache()
        await #expect(throws: ServiceProviderError.forbidden) { try await client(fake, cache: cache).torrents() }
        #expect(await fake.receivedPaths == [F.loginPath, F.infoPath])
        #expect(await cache.cachedCount == 0)
    }

    @Test func otherFailuresKeepTheSession() async throws {
        let cache = AccessTokenCache()
        for outcome in [FakeHTTPClient.Outcome.timeout, .serverError, .invalidJSON, .failure(HTTPClientError.blockedByProxy)] {
            await #expect(throws: ServiceProviderError.self) { try await client(routes(info: outcome), cache: cache).torrents() }
            #expect(await cache.cachedCount == 1)
        }
    }

    // MARK: Actions

    @Test func pauseAndResumeUseTheNamesOfVersion5First() async throws {
        let fake = routes(["/api/v2/torrents/stop": .json(""), "/api/v2/torrents/start": .json("")])
        let client = client(fake)
        try await client.pause(hash: F.hashA)
        try await client.resume(hash: F.hashA)
        let specs = await fake.receivedSpecs.dropFirst()
        #expect(specs.map(\.url.path) == ["/api/v2/torrents/stop", "/api/v2/torrents/start"])
        for spec in specs {
            #expect(spec.method == .post)
            #expect(spec.headers["Cookie"] == F.cookieA)
            #expect(spec.headers["Content-Type"] == "application/x-www-form-urlencoded")
            #expect(spec.body == Data("hashes=\(F.hashA)".utf8))
        }
    }

    @Test func pauseAndResumeFallBackToTheOldNamesOn404() async throws {
        let fake = routes(["/api/v2/torrents/pause": .json(""), "/api/v2/torrents/resume": .json("")])
        let client = client(fake)
        try await client.pause(hash: F.hashA)
        try await client.resume(hash: F.hashA)
        #expect(await fake.receivedPaths == [
            F.loginPath, "/api/v2/torrents/stop", "/api/v2/torrents/pause", "/api/v2/torrents/start", "/api/v2/torrents/resume",
        ])
    }

    @Test func pauseDoesNotFallBackOnOtherErrors() async throws {
        let cases: [(FakeHTTPClient.Outcome, ServiceProviderError)] = [
            (.serverError, .unexpectedStatus(500)), (.timeout, .unreachable), (.unauthorized, .unauthorized),
        ]
        for (outcome, expected) in cases {
            let fake = routes(["/api/v2/torrents/stop": outcome])
            await #expect(throws: expected) { try await client(fake).pause(hash: F.hashA) }
            #expect(await fake.receivedPaths == [F.loginPath, "/api/v2/torrents/stop"])
        }
    }

    @Test func pauseUnknownUnderBothNamesReports404() async throws {
        let fake = routes()
        await #expect(throws: ServiceProviderError.unexpectedStatus(404)) { try await client(fake).pause(hash: F.hashA) }
        #expect(await fake.receivedPaths == [F.loginPath, "/api/v2/torrents/stop", "/api/v2/torrents/pause"])
    }

    @Test(arguments: [true, false])
    func deleteSendsTheHashAndTheChoiceForFiles(deleteFiles: Bool) async throws {
        let fake = routes(["/api/v2/torrents/delete": .json("")])
        try await client(fake).delete(hash: F.hashA, deleteFiles: deleteFiles)
        let last = try #require(await fake.receivedSpecs.last)
        #expect(last.body == Data("hashes=\(F.hashA)&deleteFiles=\(deleteFiles)".utf8))
    }

    /// "all" would act on every torrent, "a|b" on two.
    @Test(arguments: [
        "all", "", "a|b", "\(Fixtures.hashA)|\(Fixtures.hashB)", String(repeating: "g", count: 40), String(repeating: "a", count: 39),
        String(repeating: "a", count: 41), String(repeating: "\u{FF11}", count: 40), "\(String(repeating: "a", count: 38))%7",
    ])
    func anythingButOneHashIsRefusedWithNothingSent(hash: String) async throws {
        let fake = routes()
        let client = client(fake)
        await #expect(throws: ServiceProviderError.invalidResponse) { try await client.delete(hash: hash, deleteFiles: true) }
        await #expect(throws: ServiceProviderError.invalidResponse) { try await client.pause(hash: hash) }
        await #expect(throws: ServiceProviderError.invalidResponse) { try await client.resume(hash: hash) }
        #expect(await fake.receivedSpecs.isEmpty)
    }

    @Test func version2HashIsAccepted() {
        #expect(QBittorrentClient.isHash(String(repeating: "0F", count: 32)))
    }

    // MARK: Torrents

    @Test func torrentsAreDecodedAndMalformedOnesDropped() async throws {
        let fake = routes(info: .json("""
        [\(F.torrent(F.hashA.uppercased(), progress: 1.5, speed: -5, eta: 8_640_000, category: "", addedOn: -1)),{"name":"no hash"},{"hash":""},3,{"hash":"x1"}]
        """))
        let torrents = try await client(fake).torrents()
        #expect(torrents.map(\.hash) == [F.hashA, "x1"])
        let first = torrents[0]
        #expect(first.progress == 1)
        #expect(first.downloadSpeed == 0)
        #expect(first.eta == nil)
        #expect(first.category == nil)
        #expect(first.addedOn == nil)
        #expect(torrents[1].name == "x1")
    }

    @Test(arguments: [
        ("error", MediaDownload.State.failed), ("missingFiles", .failed), ("stoppedDL", .paused), ("pausedDL", .paused),
        ("queuedDL", .queued), ("stalledDL", .stalled), ("metaDL", .checking), ("checkingDL", .checking),
        ("downloading", .downloading), ("forcedDL", .downloading), ("uploading", .completed), ("somethingNew", .downloading),
    ])
    func torrentStates(state: String, expected: MediaDownload.State) throws {
        let torrent: QBittorrentTorrent = try F.decode(F.torrent(F.hashA, state: state))
        #expect(torrent.downloadState == expected)
    }

    @Test func seedingTorrentsAreNotDownloadsButBrokenOnesAre() throws {
        let seeding: QBittorrentTorrent = try F.decode(F.torrent(F.hashA, state: "stalledUP", progress: 1))
        let broken: QBittorrentTorrent = try F.decode(F.torrent(F.hashA, state: "missingFiles", progress: 1))
        #expect(!seeding.isUnfinished)
        #expect(broken.isUnfinished)
    }
}
