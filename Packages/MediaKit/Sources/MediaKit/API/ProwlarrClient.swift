import Foundation
import PatchNodeCore

/// Prowlarr (`/api/v1`) with an API key, read only: its indexers, those it
/// disabled after failures, and the history that shows which ones stay silent.
public struct ProwlarrClient: Sendable {
    private let baseURL: URL
    private let apiKey: String
    private let httpClient: any HTTPClientProtocol

    /// Latest events looked at to find silent indexers.
    static let historyLimit = 200

    public init(baseURL: URL, apiKey: String, httpClient: any HTTPClientProtocol = HTTPClient()) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.httpClient = httpClient
    }

    private func spec(_ path: [String], _ query: [(String, String)] = []) -> HTTPRequestSpec {
        HTTPRequestSpec(method: .get, url: endpoint(baseURL, ["api", "v1"] + path, query: query), headers: ["X-Api-Key": apiKey])
    }

    public func checkConnection() async throws {
        _ = try await indexers()
    }

    func indexers() async throws -> [ProwlarrIndexer] {
        let list: LossyArray<ProwlarrIndexer> = try await httpClient.fetchJSON(spec(["indexer"]))
        return list.elements
    }

    func statuses() async throws -> [ProwlarrIndexerStatus] {
        let list: LossyArray<ProwlarrIndexerStatus> = try await httpClient.fetchJSON(spec(["indexerstatus"]))
        return list.elements
    }

    func health() async throws -> [ServarrHealth] {
        let list: LossyArray<ServarrHealth> = try await httpClient.fetchJSON(spec(["health"]))
        return list.elements
    }

    func history() async throws -> [ProwlarrEvent] {
        struct Page: Decodable { let records: LossyArray<ProwlarrEvent> }
        let page: Page = try await httpClient.fetchJSON(spec(["history"], [
            ("page", "1"), ("pageSize", String(Self.historyLimit)), ("sortKey", "date"), ("sortDirection", "descending"),
        ]))
        return page.records.elements
    }
}

struct ProwlarrIndexer: Decodable, Sendable, Hashable {
    let id: Int
    let name: String
    let isEnabled: Bool
    /// Torznab categories it covers, subcategories included.
    let categories: Set<Int>

    enum CodingKeys: CodingKey { case id, name, enable, capabilities }
    private struct Capabilities: Decodable { let categories: LossyArray<Category>? }
    private struct Category: Decodable {
        let ids: [Int]
        enum CodingKeys: CodingKey { case id, subCategories }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let children = (try? c.decode(LossyArray<Category>.self, forKey: .subCategories).elements) ?? []
            ids = [c.lenientInt(.id)].compactMap { $0 } + children.flatMap(\.ids)
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientInt(.id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "indexer without ID")
        }
        self.id = id
        name = c.lenientString(.name) ?? "#\(id)"
        isEnabled = c.lenientBool(.enable) ?? false
        let capabilities = try? c.decode(Capabilities.self, forKey: .capabilities)
        categories = Set((capabilities?.categories?.elements ?? []).flatMap(\.ids))
    }

    init(id: Int, name: String, isEnabled: Bool, categories: Set<Int>) {
        self.id = id; self.name = name; self.isEnabled = isEnabled; self.categories = categories
    }
}

struct ProwlarrIndexerStatus: Decodable, Sendable, Hashable {
    let indexerID: Int
    let disabledUntil: Date?

    enum CodingKeys: CodingKey { case indexerId, disabledTill }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientInt(.indexerId) else {
            throw DecodingError.dataCorruptedError(forKey: .indexerId, in: c, debugDescription: "status without indexer")
        }
        indexerID = id
        disabledUntil = c.lenientString(.disabledTill).flatMap(RFC3339Timestamp.parse)
    }
}

/// One search or RSS read of an indexer. Search terms are not kept.
struct ProwlarrEvent: Decodable, Sendable, Hashable {
    let indexerID: Int
    let isSearch: Bool
    let isSuccessful: Bool
    let results: Int
    let categories: Set<Int>

    enum CodingKeys: CodingKey { case indexerId, eventType, successful, data }
    private enum DataKeys: CodingKey { case queryResults, categories }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = (c.lenientString(.eventType) ?? "").lowercased()
        guard let id = c.lenientInt(.indexerId), type == "indexerquery" || type == "indexerrss" else {
            throw DecodingError.dataCorruptedError(forKey: .eventType, in: c, debugDescription: "not a search")
        }
        indexerID = id
        isSearch = type == "indexerquery"
        isSuccessful = c.lenientBool(.successful) ?? false
        let data = try? c.nestedContainer(keyedBy: DataKeys.self, forKey: .data)
        results = data?.lenientInt(.queryResults) ?? 0
        categories = Set((data?.lenientString(.categories) ?? "").split(separator: ",").compactMap { Int($0) })
    }

    init(indexerID: Int, isSearch: Bool = true, isSuccessful: Bool = true, results: Int, categories: Set<Int> = []) {
        self.indexerID = indexerID; self.isSearch = isSearch; self.isSuccessful = isSuccessful
        self.results = results; self.categories = categories
    }
}
