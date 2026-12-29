import Foundation
import Testing
import PatchNodeCore
@testable import MediaKit

private typealias F = Fixtures

private func object(_ spec: HTTPRequestSpec?) throws -> NSDictionary {
    let body = try #require(spec?.body)
    return try #require(try JSONSerialization.jsonObject(with: body) as? NSDictionary)
}

@Suite("SeerrClient")
struct SeerrClientTests {
    private func client(_ fake: FakeHTTPClient) -> SeerrClient {
        SeerrClient(baseURL: F.url(.seerr), apiKey: F.apiKey, httpClient: fake)
    }

    /// Seerr refuses reserved characters; a "+" would read as a space.
    @Test func searchTextIsStrictlyEncoded() async throws {
        let fake = FakeHTTPClient(.json(#"{"results":[]}"#))
        _ = try await client(fake).search("a&b c'\u{E9}+", language: "fr")
        let spec = try #require(await fake.receivedSpecs.first)
        #expect(spec.url.absoluteString == "https://seerr.example.invalid/api/v1/search?query=a%26b%20c%27%C3%A9%2B&page=1&language=fr")
        #expect(spec.headers == ["X-Api-Key": F.apiKey])
    }

    @Test(arguments: ["!*()", "/?#[]@", ":;,=$", "%41", "\"<>"])
    func everyReservedCharacterIsEncoded(text: String) async throws {
        let fake = FakeHTTPClient(.json(#"{"results":[]}"#))
        _ = try await client(fake).search(text, language: "en")
        let url = try #require(await fake.receivedURLs.first)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems?.first?.value == text)
        let raw = try #require(components.percentEncodedQuery?.split(separator: "&").first?.dropFirst("query=".count))
        #expect(raw.allSatisfy { $0 == "%" || ($0.isASCII && ($0.isLetter || $0.isNumber)) })
    }

    @Test func resultsAreDecodedWithoutPeopleOrMalformedEntries() async throws {
        let fake = FakeHTTPClient(.json("""
        {"results":[
        {"id":1,"mediaType":"movie","title":"The Quiet Orbit","releaseDate":"2026-03-04","overview":"","mediaInfo":{"status":3}},
        {"id":2,"mediaType":"tv","name":"Harbour Lights","firstAirDate":"","overview":"Text","mediaInfo":{"status":4}},
        {"id":3,"mediaType":"person","name":"Nobody"},{"mediaType":"movie"},null,
        {"id":4,"mediaType":"movie","title":"Northbound","mediaInfo":null},
        {"id":5,"mediaType":"movie","title":"Paper Lanterns","mediaInfo":{"status":5}}]}
        """))
        let results = try await client(fake).search("x", language: "en")
        #expect(results.map(\.id) == ["movie-1", "series-2", "movie-4", "movie-5"])
        #expect(results.map(\.availability) == [.requested, .partiallyAvailable, .notRequested, .available])
        #expect(results.map(\.canRequest) == [false, true, true, false])
        #expect(results[0].year == 2026)
        #expect(results[0].overview == nil)
        #expect(results[1].year == nil)
        #expect(results[1].title == "Harbour Lights")
    }

    @Test func movieRequestIsPostedAsJSON() async throws {
        let fake = FakeHTTPClient(.json("{}", status: 201))
        #expect(try await client(fake).request(.movie(tmdbID: 7)) == .requested)
        let specs = await fake.receivedSpecs
        #expect(specs.count == 1)
        #expect(specs[0].method == .post)
        #expect(specs[0].url.absoluteString == "https://seerr.example.invalid/api/v1/request")
        #expect(specs[0].headers == ["X-Api-Key": F.apiKey, "Content-Type": "application/json"])
        #expect(try object(specs[0]) == ["mediaType": "movie", "mediaId": 7])
    }

    @Test func seriesRequestAsksForEverySeason() async throws {
        let fake = FakeHTTPClient(.json("{}", status: 201))
        #expect(try await client(fake).request(.series(tmdbID: 8)) == .requested)
        #expect(try object(await fake.receivedSpecs.first) == ["mediaType": "tv", "mediaId": 8, "seasons": "all"])
    }

    @Test(arguments: [202, 409])
    func alreadyRequestedStatuses(status: Int) async throws {
        let fake = FakeHTTPClient(.json("{}", status: status))
        #expect(try await client(fake).request(.series(tmdbID: 8)) == .alreadyRequested)
        #expect(await fake.receivedSpecs.count == 1)
    }

    @Test func requestFailuresAreDistinctAndSentOnce() async throws {
        let cases: [(FakeHTTPClient.Outcome, ServiceProviderError)] = [
            (.forbidden, .forbidden), (.unauthorized, .unauthorized), (.timeout, .unreachable), (.serverError, .unexpectedStatus(500)),
        ]
        for (outcome, expected) in cases {
            let fake = FakeHTTPClient(outcome)
            await #expect(throws: expected) { try await client(fake).request(.movie(tmdbID: 7)) }
            #expect(await fake.receivedSpecs.count == 1)
        }
    }

    @Test func musicRequestIsRefusedWithNothingSent() async throws {
        let fake = FakeHTTPClient(.json("{}"))
        await #expect(throws: ServiceProviderError.invalidResponse) {
            try await client(fake).request(.album(.init(mbid: "a", name: "b", artistMBID: "c", artistName: "d")))
        }
        #expect(await fake.receivedSpecs.isEmpty)
    }

    @Test func countWithoutPendingIsADecodingFailure() async throws {
        await #expect(throws: ServiceProviderError.decodingFailed) { try await client(.json(#"{"total":1}"#)).pendingRequests() }
    }
}

@Suite("AurralClient")
struct AurralClientTests {
    private static let album = MediaSearchResult.Request.album(
        .init(mbid: "fake-album", name: "Night Ferry", artistMBID: "fake-artist", artistName: "Harbour Choir")
    )
    private static let track = MediaSearchResult.Request.track(.init(
        name: "First Rain", artistName: "Harbour Choir", albumName: nil, mbid: "fake-track", albumMBID: nil, artistMBID: nil, durationMS: 1000
    ))

    private func client(_ fake: FakeHTTPClient) -> AurralClient {
        AurralClient(baseURL: F.url(.aurral), apiKey: F.apiKey, httpClient: fake)
    }

    @Test func albumRequestAnswering201IsRequested() async throws {
        let fake = FakeHTTPClient(.json("{}", status: 201))
        #expect(try await client(fake).request(Self.album) == .requested)
        let specs = await fake.receivedSpecs
        #expect(specs.count == 1)
        #expect(specs[0].method == .post)
        #expect(specs[0].url.path == "/api/library/albums/request")
        #expect(specs[0].headers["X-Api-Key"] == F.apiKey)
        #expect(try object(specs[0]) == [
            "albumMbid": "fake-album", "albumName": "Night Ferry", "artistMbid": "fake-artist", "artistName": "Harbour Choir",
        ])
    }

    @Test func trackRequestAnswering202IsRequestedAndOmitsUnknownFields() async throws {
        let fake = FakeHTTPClient(.json("{}", status: 202))
        #expect(try await client(fake).request(Self.track) == .requested)
        let spec = await fake.receivedSpecs.first
        #expect(spec?.url.path == "/api/library/downloads/track")
        #expect(try object(spec) == [
            "artistName": "Harbour Choir", "trackName": "First Rain", "trackMbid": "fake-track", "durationMs": 1000,
        ])
    }

    @Test func trackAnswering200IsAlreadyOwned() async throws {
        #expect(try await client(.json("{}", status: 200)).request(Self.track) == .alreadyRequested)
        #expect(try await client(.json("{}", status: 200)).request(Self.album) == .requested)
    }

    @Test func conflictIsAlreadyRequested() async throws {
        #expect(try await client(.json("{}", status: 409)).request(Self.album) == .alreadyRequested)
    }

    @Test func requestFailuresAreDistinctAndSentOnce() async throws {
        let cases: [(FakeHTTPClient.Outcome, ServiceProviderError)] = [
            (.forbidden, .forbidden), (.unauthorized, .unauthorized), (.timeout, .unreachable), (.serverError, .unexpectedStatus(500)),
        ]
        for (outcome, expected) in cases {
            let fake = FakeHTTPClient(outcome)
            await #expect(throws: expected) { try await client(fake).request(Self.album) }
            #expect(await fake.receivedSpecs.count == 1)
        }
    }

    @Test func filmRequestIsRefusedWithNothingSent() async throws {
        let fake = FakeHTTPClient(.json("{}"))
        await #expect(throws: ServiceProviderError.invalidResponse) { try await client(fake).request(.movie(tmdbID: 1)) }
        #expect(await fake.receivedSpecs.isEmpty)
    }

    @Test func searchReturnsAlbumsThenTracks() async throws {
        let fake = FakeHTTPClient(.json("""
        {"albums":[{"id":"al1","title":"Night Ferry","artistName":"Harbour Choir","artistMbid":"ar1","releaseDate":"2023-04-14","inLibrary":true},
        {"id":"al2","title":"No Artist"},{"title":"No ID"}],
        "tracks":[{"title":"First Rain","artistName":"Harbour Choir","albumTitle":"Night Ferry"},{"title":"Alone"}]}
        """))
        let results = try await client(fake).search("rain & sea", limit: 5)
        #expect(await fake.receivedURLs.first?.absoluteString == "https://aurral.example.invalid/api/search/unified?q=rain%20%26%20sea&limit=5")
        #expect(results.map(\.title) == ["Night Ferry", "No Artist", "First Rain"])
        #expect(results.map(\.kind) == [.album, .album, .track])
        #expect(results[0].availability == .available)
        #expect(results[0].year == 2023)
        // Without its artist an album can't be asked for.
        #expect(results[1].request == nil)
        #expect(!results[1].canRequest)
        #expect(results[2].subtitle == "Harbour Choir · Night Ferry")
        #expect(results[2].canRequest)
    }

    @Test func activityAndDisksAreDecoded() async throws {
        let fake = FakeHTTPClient(routes: [
            "/api/requests/overview": .json(F.mainBody(.aurral)),
            "/api/health": .json(#"{"system":{"diskSpace":[{"location":"/music","freeBytes":5,"totalBytes":100},{"location":"/x"}]}}"#),
        ])
        let activity = try await client(fake).activity()
        #expect(activity.groups.map(\.title) == ["Slow Weather"])
        #expect(activity.groups.first?.subtitle == nil)
        #expect(activity.groupTotal == 3)
        #expect(activity.reviewTotal == 2)
        #expect(activity.isPaused)
        #expect(try await client(fake).disks().map(\.path) == ["/music"])
    }
}

@Suite("PlexClient")
struct PlexClientTests {
    private func client(_ fake: FakeHTTPClient) -> PlexClient {
        PlexClient(baseURL: F.url(.plex), token: F.plexToken, httpClient: fake)
    }

    @Test func tokenOnlyTravelsInAHeader() async throws {
        let fake = FakeHTTPClient(routes: [
            "/library/sections": .json(F.mainBody(.plex)), "/library/sections/12/refresh": .emptyBody,
        ])
        _ = try await client(fake).libraries()
        try await client(fake).scan(libraryKey: "12")
        #expect(await fake.receivedSpecs.last?.allowsRetry == false)
        let specs = await fake.receivedSpecs
        #expect(specs.map(\.url.absoluteString) == [
            "https://plex.example.invalid/library/sections", "https://plex.example.invalid/library/sections/12/refresh",
        ])
        for spec in specs {
            #expect(spec.method == .get)
            #expect(spec.body == nil)
            #expect(spec.headers == ["X-Plex-Token": F.plexToken, "Accept": "application/json"])
            #expect(!spec.redactedDescription.contains(F.plexToken))
        }
    }

    @Test(arguments: ["", "all", "1/../2", "1?x=1", "-1", "1 ", "\u{0661}", "1234567890"])
    func invalidLibraryKeyIsRefusedWithNothingSent(key: String) async throws {
        let fake = FakeHTTPClient(.emptyBody)
        await #expect(throws: ServiceProviderError.invalidResponse) { try await client(fake).scan(libraryKey: key) }
        #expect(await fake.receivedSpecs.isEmpty)
    }

    @Test func scanFailuresAreReportedAndSentOnce() async throws {
        let cases: [(FakeHTTPClient.Outcome, ServiceProviderError)] = [
            (.unauthorized, .unauthorized), (.forbidden, .forbidden), (.timeout, .unreachable), (.json("", status: 404), .unexpectedStatus(404)),
        ]
        for (outcome, expected) in cases {
            let fake = FakeHTTPClient(outcome)
            await #expect(throws: expected) { try await client(fake).scan(libraryKey: "1") }
            #expect(await fake.receivedSpecs.count == 1)
        }
    }

    @Test func librariesWithoutAValidKeyAreDropped() async throws {
        let fake = FakeHTTPClient(.json(#"{"MediaContainer":{"Directory":[{"key":3,"refreshing":1},{"key":"../x","title":"Bad"},{"title":"No key"}]}}"#))
        #expect(try await client(fake).libraries() == [PlexLibrary(key: "3", title: "#3", type: "", isScanning: true)])
    }

    @Test func serverWithoutLibraryIsEmptyAndOtherJSONIsRefused() async throws {
        #expect(try await client(.json(#"{"MediaContainer":{"size":0}}"#)).libraries().isEmpty)
        await #expect(throws: ServiceProviderError.decodingFailed) { try await client(.json("{}")).libraries() }
    }
}
