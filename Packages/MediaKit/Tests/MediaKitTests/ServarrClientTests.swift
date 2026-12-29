import Foundation
import Testing
import PatchNodeCore
@testable import MediaKit

private typealias F = Fixtures

@Suite("ServarrClient")
struct ServarrClientTests {
    private func client(_ kind: ServiceKind, _ fake: FakeHTTPClient) -> ServarrClient {
        ServarrClient(kind: kind, baseURL: F.url(kind), apiKey: F.apiKey, httpClient: fake)
    }

    private func query(_ url: URL?) -> [String: String] {
        let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Requests

    @Test(arguments: [
        (ServiceKind.radarr, "/api/v3/queue", "includeMovie"), (.sonarr, "/api/v3/queue", "includeEpisode"),
        (.lidarr, "/api/v1/queue", "includeAlbum"),
    ])
    func queueUsesTheVersionAndDetailsOfTheKind(kind: ServiceKind, path: String, flag: String) async throws {
        let fake = FakeHTTPClient(routes: [path: .json(F.queue([]))])
        _ = try await client(kind, fake).queue()
        let spec = try #require(await fake.receivedSpecs.first)
        #expect(spec.method == .get)
        #expect(spec.url.path == path)
        #expect(spec.headers["X-Api-Key"] == F.apiKey)
        #expect(!spec.url.absoluteString.contains(F.apiKey))
        #expect(query(spec.url)["pageSize"] == "200")
        #expect(query(spec.url)[flag] == "true")
    }

    @Test func calendarSendsBothDatesInUTC() async throws {
        let fake = FakeHTTPClient(routes: ["/api/v3/calendar": .json("[]")])
        _ = try await client(.sonarr, fake).calendar(from: F.date("2026-03-01T10:00:00Z"), to: F.date("2026-03-31T10:00:00Z"))
        let values = query(await fake.receivedURLs.first)
        #expect(values["start"] == "2026-03-01T10:00:00Z")
        #expect(values["end"] == "2026-03-31T10:00:00Z")
        #expect(values["includeSeries"] == "true")
    }

    @Test(arguments: [true, false])
    func removeFromQueueSendsOneDelete(blocklist: Bool) async throws {
        let fake = FakeHTTPClient(routes: ["/api/v3/queue/42": .json("{}")])
        try await client(.radarr, fake).removeFromQueue(id: 42, blocklist: blocklist)
        let specs = await fake.receivedSpecs
        #expect(specs.count == 1)
        #expect(specs.first?.method == .delete)
        #expect(query(specs.first?.url) == ["removeFromClient": "true", "blocklist": String(blocklist), "skipRedownload": "false"])
    }

    @Test func removeFromQueueErrorsAreReportedAndSentOnce() async throws {
        let cases: [(FakeHTTPClient.Outcome, ServiceProviderError)] = [
            (.unauthorized, .unauthorized), (.forbidden, .forbidden), (.timeout, .unreachable),
            (.serverError, .unexpectedStatus(500)), (.json("{}", status: 404), .unexpectedStatus(404)),
        ]
        for (outcome, expected) in cases {
            let fake = FakeHTTPClient(outcome)
            await #expect(throws: expected) { try await client(.sonarr, fake).removeFromQueue(id: 1, blocklist: false) }
            #expect(await fake.receivedSpecs.count == 1)
        }
    }

    @Test func wrongApplicationIsNamed() async throws {
        let fake = FakeHTTPClient(.json(#"{"appName":"Radarr"}"#))
        await #expect(throws: MediaProviderError.wrongApplication("Radarr")) { try await client(.sonarr, fake).checkConnection() }
    }

    @Test func applicationNameIsComparedWithoutCaseAndMayBeMissing() async throws {
        try await client(.lidarr, FakeHTTPClient(.json(#"{"appName":"lidarr"}"#))).checkConnection()
        try await client(.radarr, FakeHTTPClient(.json(#"{"version":"3"}"#))).checkConnection()
    }

    // MARK: Queue decoding

    @Test func malformedRecordsAreDroppedAndTheOthersKept() throws {
        let queue: ServarrQueue = try F.decode(F.queue([
            F.record(1), #"{"title":"no id"}"#, "null", #""text""#, "[]", #"{"id":"7","status":null,"statusMessages":"x","movie":[]}"#,
        ], total: 6))
        #expect(queue.records.map(\.id) == [1, 7])
        #expect(queue.totalRecords == 6)
        let bare = queue.records[1]
        #expect(bare.status == "")
        #expect(bare.messages.isEmpty)
        #expect(bare.mediaTitle == nil)
        #expect(bare.size == nil)
    }

    @Test func missingTotalIsTheNumberOfRecords() throws {
        let queue: ServarrQueue = try F.decode(#"{"records":[{"id":1},{"id":2}]}"#)
        #expect(queue.totalRecords == 2)
    }

    @Test func queueWithoutRecordsIsADecodingFailure() async throws {
        await #expect(throws: ServiceProviderError.decodingFailed) {
            try await client(.radarr, .json(#"{"page":1}"#)).queue()
        }
    }

    @Test func recordFieldsAreDecoded() throws {
        let record: ServarrQueueRecord = try F.decode(F.record(
            5, status: "Completed", tracked: "Warning", state: "importBlocked", downloadID: "ABC",
            extra: #","indexer":"Test indexer","downloadClient":"qb","errorMessage":"Disk error","series":{"title":"Harbour Lights"},"seasonNumber":1,"episode":{"seasonNumber":2,"episodeNumber":5},"statusMessages":[{"title":"file.mkv","messages":["Not eligible","Disk error"]},{"title":"Only a title","messages":[]}]"#
        ))
        #expect(record.status == "completed")
        #expect(record.trackedStatus == "warning")
        #expect(record.trackedState == "importblocked")
        #expect(record.downloadID == "ABC")
        #expect(record.indexer == "Test indexer")
        #expect(record.mediaTitle == "Harbour Lights")
        #expect(record.season == 2)
        #expect(record.episode == 5)
        #expect(record.secondsLeft == 600)
        // Without duplicates; the title stands in for missing details.
        #expect(record.messages == ["Disk error", "Not eligible", "Only a title"])
    }

    @Test func lidarrRecordHasArtistAndAlbum() throws {
        let record: ServarrQueueRecord = try F.decode(F.record(
            5, downloadID: "", extra: #","artist":{"artistName":"Harbour Choir"},"album":{"title":"Night Ferry"}"#
        ))
        #expect(record.mediaTitle == "Harbour Choir")
        #expect(record.album == "Night Ferry")
        #expect(record.downloadID == nil)
    }

    @Test(arguments: [
        ("00:12:05", 725), ("1.02:03:04", 93_784), ("10.00:00:00", 864_000), ("00:00:09.8765432", 9), ("23:59:59", 86_399),
    ])
    func dotNetTimeSpanIsParsed(text: String, seconds: Int) {
        #expect(ServarrQueueRecord.seconds(text) == seconds)
    }

    @Test(arguments: ["", "12", "12:05", "00:60:00", "00:00:60", "25:00:00", "-1.00:00:00", "99999.00:00:00", "aa:bb:cc", "1:2:3:4", "00:00:nan"])
    func invalidTimeSpanIsNil(text: String) {
        #expect(ServarrQueueRecord.seconds(text) == nil)
    }

    // MARK: Health and disks

    @Test func onlyWarningsAndErrorsAreProblemsExceptUpdates() throws {
        let checks: LossyArray<ServarrHealth> = try F.decode("""
        [{"source":"A","type":"Warning","message":"w"},{"source":"B","type":"error","message":"e"},{"source":"C","type":"notice","message":"n"},
         {"source":"UpdateCheck","type":"warning","message":"u"},{"source":"D","type":"error","message":""},{"source":"E","type":"error"}]
        """)
        #expect(checks.elements.map(\.source) == ["A", "B", "C", "UpdateCheck"])
        #expect(checks.elements.filter(\.isProblem).map(\.source) == ["A", "B"])
    }

    @Test func impossibleDisksAreDropped() async throws {
        let fake = FakeHTTPClient(.json("""
        [{"path":"/media","freeSpace":100,"totalSpace":1000},{"path":"/zero","freeSpace":0,"totalSpace":0},
         {"path":"/more","freeSpace":20,"totalSpace":10},{"path":"/neg","freeSpace":-1,"totalSpace":10},{"freeSpace":1,"totalSpace":2}]
        """))
        let disks = try await client(.radarr, fake).diskSpace()
        #expect(disks.map(\.path) == ["/media"])
        #expect(disks.first?.usage == 0.9)
    }
}
