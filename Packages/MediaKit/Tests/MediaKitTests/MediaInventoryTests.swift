import Foundation
import Testing
import PatchNodeCore
@testable import MediaKit

private typealias F = Fixtures

private let now = Fixtures.date("2026-03-10T22:30:00Z")

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

@Suite("MediaInventory downloads")
struct MediaInventoryDownloadsTests {
    private func episode(_ id: Int, _ number: Int, season: Int = 2, state: String = "downloading", hash: String = F.hashA) -> String {
        F.record(id, title: "Harbour.Lights.S02", state: state, downloadID: hash.uppercased(),
                 extra: #","series":{"title":"Harbour Lights"},"episode":{"seasonNumber":\#(season),"episodeNumber":\#(number)}"#)
    }

    @Test func seasonPackIsOneDownload() throws {
        let inventory = MediaInventory(snapshots: [try F.queueSnapshot(.sonarr, [episode(1, 1), episode(2, 2), episode(3, 3)])])
        #expect(inventory.downloads.count == 1)
        let pack = try #require(inventory.downloads.first)
        #expect(pack.title == "Harbour Lights")
        #expect(pack.detail == "S02")
        #expect(pack.itemCount == 3)
        #expect(pack.queueEntry == .init(serviceID: F.serviceID, kind: .sonarr, id: 1))
        #expect(pack.progress == 0.75)
        #expect(pack.secondsLeft == 600)
        #expect(pack.torrent == nil)
        #expect(!pack.canPause)
    }

    @Test func packAcrossSeasonsHasNoSeasonAndSingleEpisodeHasItsCode() throws {
        let inventory = MediaInventory(snapshots: [try F.queueSnapshot(.sonarr, [
            episode(1, 1), episode(2, 1, season: 3), episode(3, 12, hash: F.hashB),
        ])])
        #expect(Set(inventory.downloads.map(\.detail)) == [nil, "S02E12"])
    }

    @Test func recordsWithoutDownloadIDAreNotGrouped() throws {
        let inventory = MediaInventory(snapshots: [try F.queueSnapshot(.radarr, [F.record(1), F.record(2)])])
        #expect(inventory.downloads.count == 2)
        #expect(Set(inventory.downloads.map(\.id)).count == 2)
    }

    @Test func oneBlockedEpisodeSpeaksForThePack() throws {
        let inventory = MediaInventory(snapshots: [try F.queueSnapshot(.sonarr, [episode(1, 1), episode(2, 2, state: "importBlocked")])])
        #expect(inventory.downloads.map(\.state) == [.blocked])
    }

    @Test func queueAndTorrentAreMergedByHashWhateverTheCase() throws {
        let queue = try F.queueSnapshot(.radarr, [
            F.record(1, downloadID: F.hashA.uppercased(), extra: #","movie":{"title":"The Quiet Orbit"}"#),
        ])
        let torrents = try F.torrentSnapshot([
            F.torrent(F.hashA, state: "stoppedDL", progress: 0.4, size: 2000, speed: 30, eta: 90),
            F.torrent(F.hashB.uppercased(), name: "demo-linux.iso", category: "iso"),
        ])
        for snapshots in [[queue, torrents], [torrents, queue]] {
            let inventory = MediaInventory(snapshots: snapshots)
            #expect(inventory.downloads.count == 2)
            let film = try #require(inventory.downloads.first { $0.title == "The Quiet Orbit" })
            #expect(film.kind == .radarr)
            #expect(film.state == .paused)
            #expect(film.size == 2000)
            #expect(film.progress == 0.4)
            #expect(film.secondsLeft == 90)
            #expect(film.queueEntry?.id == 1)
            #expect(film.torrent?.serviceID == F.otherServiceID)
            #expect(film.torrent?.hash == F.hashA)
            #expect(film.torrent?.serviceName != film.serviceName)
            #expect(film.canResume && !film.canPause)
            let alone = try #require(inventory.downloads.first { $0.title == "demo-linux.iso" })
            #expect(alone.kind == .qBittorrent)
            #expect(alone.detail == "iso")
            #expect(alone.queueEntry == nil)
            #expect(alone.torrent?.hash == F.hashB)
            #expect(alone.canPause)
            #expect(inventory.downloadSpeed == 130)
        }
    }

    @Test func blockedQueueEntryIsNotHiddenByTheTorrent() throws {
        let inventory = MediaInventory(snapshots: [
            try F.queueSnapshot(.radarr, [F.record(1, state: "importBlocked", downloadID: F.hashA)]),
            try F.torrentSnapshot([F.torrent(F.hashA)]),
        ])
        #expect(inventory.downloads.map(\.state) == [.blocked])
    }

    @Test(arguments: [
        ("completed", "ok", "importBlocked", MediaDownload.State.blocked), ("completed", "ok", "importFailed", .blocked),
        ("completed", "ok", "importPending", .importing), ("completed", "warning", "importPending", .blocked),
        ("completed", "error", "importPending", .blocked), ("completed", "ok", "importing", .importing),
        ("completed", "ok", "downloading", .importing), ("downloading", "ok", "failedPending", .failed),
        ("downloading", "ok", "failed", .failed), ("failed", "ok", "downloading", .failed), ("downloading", "error", "downloading", .failed),
        ("downloadClientUnavailable", "ok", "downloading", .failed), ("paused", "ok", "downloading", .paused),
        ("queued", "ok", "downloading", .queued), ("delay", "", "", .queued), ("warning", "warning", "downloading", .stalled),
        ("downloading", "warning", "downloading", .stalled), ("downloading", "ok", "downloading", .downloading), ("", "", "", .downloading),
    ])
    func queueStates(status: String, tracked: String, state: String, expected: MediaDownload.State) throws {
        let record: ServarrQueueRecord = try F.decode(F.record(1, status: status, tracked: tracked, state: state))
        #expect(record.downloadState == expected)
    }

    @Test func problemsComeFirstAndPausedLast() throws {
        let inventory = MediaInventory(snapshots: [try F.queueSnapshot(.radarr, [
            F.record(1, status: "paused"), F.record(2), F.record(3, state: "importBlocked"), F.record(4, state: "failed"), F.record(5, status: "queued"),
        ])])
        #expect(inventory.downloads.compactMap { $0.queueEntry?.id } == [4, 3, 2, 5, 1])
    }

    @Test func entriesBeyondThoseReadAreCounted() throws {
        var snapshot = F.snapshot(.radarr)
        snapshot.queue = try F.decode(F.queue([F.record(1)], total: 250))
        #expect(MediaInventory(snapshots: [snapshot]).unlistedDownloads == 249)
    }
}

@Suite("MediaInventory problems")
struct MediaInventoryProblemsTests {
    private func indexer(_ id: Int, _ name: String, isEnabled: Bool = true, categories: Set<Int> = [2000]) -> ProwlarrIndexer {
        ProwlarrIndexer(id: id, name: name, isEnabled: isEnabled, categories: categories)
    }

    private func events(_ id: Int, _ count: Int, results: Int, isSearch: Bool = true, categories: Set<Int> = [2000]) -> [ProwlarrEvent] {
        (0..<count).map { _ in ProwlarrEvent(indexerID: id, isSearch: isSearch, results: results, categories: categories) }
    }

    private func problems(_ indexers: [ProwlarrIndexer], _ searches: [ProwlarrEvent], statuses: String = "[]") throws -> [MediaProblem] {
        var snapshot = F.snapshot(.prowlarr)
        snapshot.indexers = indexers
        snapshot.searches = searches
        let list: LossyArray<ProwlarrIndexerStatus> = try F.decode(statuses)
        snapshot.indexerStatuses = list.elements
        return MediaInventory(snapshots: [snapshot], now: now).problems
    }

    // MARK: Indexers

    @Test func silentIndexerIsReportedFromFiveSearches() throws {
        let indexers = [indexer(1, "Good"), indexer(2, "Quiet")]
        #expect(try problems(indexers, events(1, 5, results: 3) + events(2, 4, results: 0)).isEmpty)
        let found = try problems(indexers, events(1, 5, results: 3) + events(2, 5, results: 0))
        #expect(found.map(\.kind) == [.silentIndexer(searches: 5)])
        #expect(found.first?.subject == "Quiet")
        #expect(found.first?.level == .warning)
    }

    @Test func oneResultIsEnoughNotToBeSilent() throws {
        let searches = events(1, 5, results: 3) + events(2, 9, results: 0) + events(2, 1, results: 1, isSearch: false)
        #expect(try problems([indexer(1, "Good"), indexer(2, "Quiet")], searches).isEmpty)
    }

    @Test func absentIndexerNeedsTenSearchesOfItsCategories() throws {
        let indexers = [indexer(1, "Good"), indexer(2, "Absent")]
        #expect(try problems(indexers, events(1, 9, results: 3)).isEmpty)
        #expect(try problems(indexers, events(1, 10, results: 3)).map(\.kind) == [.absentIndexer(searches: 10)])
        // Only music was searched: a film indexer has nothing to answer.
        #expect(try problems(indexers, events(1, 10, results: 3, categories: [3000])).isEmpty)
        // RSS reads aren't searches.
        #expect(try problems(indexers, events(1, 10, results: 3, isSearch: false)).isEmpty)
    }

    @Test func absentIndexerCountsTheBusiestOtherOneNotTheSum() throws {
        let indexers = [indexer(1, "A"), indexer(2, "B"), indexer(3, "Absent")]
        #expect(try problems(indexers, events(1, 6, results: 3) + events(2, 6, results: 3)).isEmpty)
    }

    @Test func nothingIsReportedWhenNobodyAnswers() throws {
        let searches = events(1, 20, results: 0) + events(2, 20, results: 0)
        #expect(try problems([indexer(1, "A"), indexer(2, "B"), indexer(3, "C")], searches).isEmpty)
        #expect(try problems([indexer(1, "A")], []).isEmpty)
    }

    @Test func disabledIndexerIsReportedUntilItsDate() throws {
        let statuses = """
        [{"indexerId":1,"disabledTill":"2026-03-10T23:30:00Z"},{"indexerId":2,"disabledTill":"2026-03-10T21:30:00Z"},{"indexerId":3},{"disabledTill":"x"}]
        """
        let found = try problems([indexer(1, "A"), indexer(2, "B"), indexer(3, "C")], [], statuses: statuses)
        #expect(found.map(\.subject) == ["A"])
        #expect(found.map(\.kind) == [.disabledIndexer(until: F.date("2026-03-10T23:30:00Z"))])
    }

    @Test func indexersTurnedOffByTheUserAreIgnored() throws {
        let statuses = #"[{"indexerId":2,"disabledTill":"2026-03-10T23:30:00Z"}]"#
        let searches = events(1, 10, results: 1) + events(2, 10, results: 0)
        #expect(try problems([indexer(1, "Good"), indexer(2, "Off", isEnabled: false)], searches, statuses: statuses).isEmpty)
    }

    @Test func prowlarrPayloadsAreDecoded() async throws {
        let fake = FakeHTTPClient(routes: [
            "/api/v1/indexer": .json(#"[{"id":1,"name":"A","enable":true,"capabilities":{"categories":[{"id":2000,"subCategories":[{"id":2040}]}]}},{"name":"no id"},{"id":2}]"#),
            "/api/v1/history": .json("""
            {"records":[{"indexerId":1,"eventType":"indexerQuery","successful":true,"data":{"queryResults":"14","categories":"2000,2040"}},
            {"indexerId":1,"eventType":"indexerRss","successful":true,"data":{"queryResults":""}},{"indexerId":1,"eventType":"releaseGrabbed"}]}
            """),
        ])
        let client = ProwlarrClient(baseURL: F.url(.prowlarr), apiKey: F.apiKey, httpClient: fake)
        let indexers = try await client.indexers()
        #expect(indexers == [indexer(1, "A", categories: [2000, 2040]), indexer(2, "#2", isEnabled: false, categories: [])])
        #expect(try await client.history() == [
            ProwlarrEvent(indexerID: 1, results: 14, categories: [2000, 2040]), ProwlarrEvent(indexerID: 1, isSearch: false, results: 0),
        ])
        #expect(await fake.receivedSpecs.allSatisfy { $0.headers == ["X-Api-Key": F.apiKey] && $0.method == .get })
    }

    @Test func prowlarrHealthDoesNotRepeatTheIndexers() throws {
        let health = #"[{"source":"IndexerStatusCheck","type":"warning","message":"a"},{"source":"IndexerLongTermStatusCheck","type":"warning","message":"b"},{"source":"ProxyCheck","type":"error","message":"c"}]"#
        var prowlarr = F.snapshot(.prowlarr)
        prowlarr.health = try F.decode(health)
        #expect(MediaInventory(snapshots: [prowlarr], now: now).problems.map(\.message) == ["c"])
        var radarr = F.snapshot(.radarr)
        radarr.health = prowlarr.health
        #expect(MediaInventory(snapshots: [radarr], now: now).problems.map(\.message) == ["a", "b", "c"])
    }

    // MARK: Disks

    private func disks(_ values: [(String, Double, Double)], id: UUID = F.serviceID) -> MediaServiceSnapshot {
        var snapshot = F.snapshot(.radarr, id: id)
        snapshot.disks = values.compactMap { MediaDisk(path: $0.0, free: $0.1, total: $0.2) }
        return snapshot
    }

    @Test func diskThresholds() {
        let inventory = MediaInventory(snapshots: [disks([("/ok", 101, 1000), ("/warn", 100, 1000), ("/almost", 31, 1000), ("/crit", 30, 1000)])], now: now)
        // The critical one first.
        #expect(inventory.problems.map(\.subject) == ["/crit", "/warn", "/almost"])
        #expect(inventory.problems.map(\.level) == [.critical, .warning, .warning])
        #expect(inventory.problems.first?.kind == .diskAlmostFull(free: 30, total: 1000))
    }

    @Test func sameDiskSeenByTwoServicesIsReportedOnce() {
        let first = disks([("/media", 82e9, 1000e9)]), second = disks([("/data", 82e9 - 4096, 1000e9)], id: F.otherServiceID)
        #expect(MediaInventory(snapshots: [first, second], now: now).problems.map(\.subject) == ["/media"])
    }

    /// Same disk, a few bytes apart, on both sides of a round share (95 %).
    @Test func sameDiskSeenAroundARoundShareIsReportedOnce() {
        let first = disks([("/media", 50e9 + 4096, 1000e9)]), second = disks([("/data", 50e9 - 4096, 1000e9)], id: F.otherServiceID)
        #expect(MediaInventory(snapshots: [first, second], now: now).problems.map(\.subject) == ["/media"])
    }

    @Test func disksOfDifferentSizesAreBothReported() {
        let inventory = MediaInventory(snapshots: [disks([("/a", 50, 1000), ("/b", 100, 2000)])], now: now)
        #expect(inventory.problems.count == 2)
    }

    // MARK: Downloads, music, level

    @Test func blockedAndFailedDownloadsAreProblemsWithTheirMessage() throws {
        let snapshot = try F.queueSnapshot(.radarr, [
            F.record(1, state: "importBlocked", extra: #","movie":{"title":"Paper Lanterns"},"statusMessages":[{"title":"x","messages":["No files found"]}]"#),
            F.record(2, state: "failed"), F.record(3), F.record(4, status: "paused"),
        ])
        let problems = MediaInventory(snapshots: [snapshot], now: now).problems
        #expect(problems.map(\.kind) == [.downloadFailed, .importBlocked])
        #expect(problems.last?.subject == "Paper Lanterns")
        #expect(problems.last?.message == "No files found")
        #expect(problems.allSatisfy { $0.serviceID == F.serviceID && $0.serviceKind == .radarr })
    }

    @Test func stalledTorrentIsAProblemAfterAnHour() throws {
        func kinds(addedAgo: Double) throws -> [MediaProblem.Kind] {
            let torrent = F.torrent(F.hashA, state: "stalledDL", addedOn: now.timeIntervalSince1970 - addedAgo)
            return MediaInventory(snapshots: [try F.torrentSnapshot([torrent])], now: now).problems.map(\.kind)
        }
        #expect(try kinds(addedAgo: 3_599).isEmpty)
        #expect(try kinds(addedAgo: 3_600) == [.downloadStalled])
    }

    @Test func musicToReviewAndActivityAreReported() throws {
        var snapshot = F.snapshot(.aurral)
        snapshot.activity = try F.decode(F.mainBody(.aurral))
        let inventory = MediaInventory(snapshots: [snapshot], now: now)
        #expect(inventory.problems.map(\.kind) == [.musicToReview(count: 2)])
        #expect(inventory.music.count == 1)
        #expect(inventory.musicTotal == 3)
        #expect(inventory.isMusicPaused)
    }

    @Test func levelFollowsProblemsAndFailures() {
        let empty = MediaInventory(snapshots: [], now: now)
        #expect(empty.level(failedServices: 0, totalServices: 0) == .ok)
        #expect(empty.level(failedServices: 0, totalServices: 2) == .ok)
        #expect(empty.level(failedServices: 1, totalServices: 2) == .warning)
        #expect(empty.level(failedServices: 2, totalServices: 2) == .critical)
        #expect(MediaInventory(snapshots: [disks([("/w", 80, 1000)])], now: now).level(failedServices: 0, totalServices: 1) == .warning)
        #expect(MediaInventory(snapshots: [disks([("/c", 1, 1000)])], now: now).level(failedServices: 0, totalServices: 1) == .critical)
    }
}

@Suite("MediaInventory calendar")
struct MediaInventoryCalendarTests {
    private func releases(_ kind: ServiceKind, _ items: String, zone: String = "Europe/Paris") throws -> [MediaRelease] {
        var snapshot = F.snapshot(kind)
        let list: LossyArray<ServarrCalendarItem> = try F.decode(items)
        snapshot.calendar = list.elements
        return MediaInventory(snapshots: [snapshot], now: now, calendar: calendar(zone)).releases
    }

    /// 22:30 UTC on March 10th: still the 10th in New York, the 11th in Tokyo.
    @Test(arguments: [("America/New_York", "2026-03-12T04:00:00Z"), ("UTC", "2026-03-12T00:00:00Z"), ("Asia/Tokyo", "2026-03-11T15:00:00Z")])
    func allDayReleaseIsTheSameDayInEveryTimeZone(zone: String, midnight: String) throws {
        let release = try #require(try releases(.radarr, #"[{"id":1,"title":"Northbound","digitalRelease":"2026-03-12T00:00:00Z"}]"#, zone: zone).first)
        #expect(release.date == F.date(midnight))
        #expect(calendar(zone).dateComponents([.year, .month, .day, .hour], from: release.date) == DateComponents(year: 2026, month: 3, day: 12, hour: 0))
        #expect(release.isAllDay)
        #expect(release.kind == .movieDigital)
    }

    @Test func todayDependsOnTheTimeZone() throws {
        let item = #"[{"id":1,"title":"Northbound","inCinemas":"2026-03-10T00:00:00Z"}]"#
        #expect(try releases(.radarr, item, zone: "America/New_York").count == 1)
        #expect(try releases(.radarr, item, zone: "Asia/Tokyo").isEmpty)
    }

    @Test func dayIsGregorianWhateverTheUsersCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "UTC")!
        #expect(MediaInventory.day("2026-03-12", calendar: buddhist) == F.date("2026-03-12T00:00:00Z"))
    }

    @Test(arguments: ["", "2026", "2026-13-01", "2026-00-10", "2026-01-32", "soon"])
    func invalidDayIsNil(text: String) {
        #expect(MediaInventory.day(text, calendar: calendar("UTC")) == nil)
    }

    @Test func filmShowsItsNextDate() throws {
        let found = try releases(.radarr, """
        [{"id":1,"title":"A","inCinemas":"2026-01-01T00:00:00Z","digitalRelease":"2026-03-20T00:00:00Z","physicalRelease":"2026-03-15T00:00:00Z"},
         {"id":2,"title":"B","inCinemas":"2026-03-14T00:00:00Z","digitalRelease":"2026-03-25T00:00:00Z"},
         {"id":3,"title":"C","inCinemas":"2026-01-01T00:00:00Z"},{"id":4,"title":"D"},{"title":"no id","inCinemas":"2026-03-14T00:00:00Z"}]
        """)
        #expect(found.map(\.title) == ["B", "A"])
        #expect(found.map(\.kind) == [.movieInCinemas, .moviePhysical])
        #expect(found[1].date == F.date("2026-03-14T23:00:00Z"))
    }

    @Test func episodeKeepsItsTime() throws {
        let found = try releases(.sonarr, """
        [{"id":1,"title":"The Tide","seasonNumber":2,"episodeNumber":5,"airDateUtc":"2026-03-11T20:00:00Z","series":{"title":"Harbour Lights"}},
         {"id":2,"title":"Low Water","airDateUtc":"2026-03-10T23:30:00Z","series":{"title":"Harbour Lights"},"hasFile":true},
         {"id":3,"title":"Old","airDateUtc":"2026-03-10T22:59:59Z"},{"id":4,"title":"Unknown"}]
        """)
        // Midnight in Paris is 23:00 UTC, and now is 23:30 on the 10th there.
        #expect(found.map(\.detail) == ["Old", "Low Water", "S02E05 · The Tide"])
        #expect(found.last?.title == "Harbour Lights")
        #expect(found.last?.date == F.date("2026-03-11T20:00:00Z"))
        #expect(found.allSatisfy { $0.kind == .episode && !$0.isAllDay })
        #expect(found.map(\.isDownloaded) == [false, true, false])
    }

    @Test func albumIsDownloadedOnceEveryTrackIs() throws {
        let found = try releases(.lidarr, """
        [{"id":1,"title":"Slow Weather","releaseDate":"2026-03-12T00:00:00Z","artist":{"artistName":"Harbour Choir"},"statistics":{"percentOfTracks":100}},
         {"id":2,"title":"Night Ferry","releaseDate":"2026-03-13T00:00:00Z","artist":{"artistName":"Harbour Choir"},"statistics":{"percentOfTracks":60}}]
        """)
        #expect(found.map(\.detail) == ["Slow Weather", "Night Ferry"])
        #expect(found.map(\.isDownloaded) == [true, false])
        #expect(found.allSatisfy { $0.kind == .album && $0.isAllDay && $0.title == "Harbour Choir" })
    }

    @Test func sharedSnapshotGetsUpcomingReleasesAndLibraries() throws {
        var radarr = F.snapshot(.radarr)
        radarr.calendar = try F.decode(#"[{"id":1,"title":"A","inCinemas":"2026-03-14T00:00:00Z"},{"id":2,"title":"B","inCinemas":"2026-03-12T00:00:00Z","hasFile":true}]"#)
        var plex = F.snapshot(.plex, id: F.otherServiceID)
        plex.libraries = [PlexLibrary(key: "4", title: "Films", type: "movie")]
        let inventory = MediaInventory(snapshots: [radarr, plex], now: now, calendar: calendar("UTC"))
        #expect(inventory.sharedUpcoming() == [
            .init(id: "\(F.serviceID.uuidString)|1", kind: .movie, title: "A", detail: nil, date: F.date("2026-03-14T00:00:00Z"), isAllDay: true),
        ])
        #expect(inventory.sharedLibraryTargets() == [
            .init(id: "\(F.otherServiceID.uuidString)|4", serviceID: F.otherServiceID, serviceName: "Test plex", key: "4", name: "Films"),
        ])
    }
}
