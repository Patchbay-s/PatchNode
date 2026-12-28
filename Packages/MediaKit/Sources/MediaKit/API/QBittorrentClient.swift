import Foundation
import Synchronization
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PatchNodeCore

/// qBittorrent Web API (`/api/v2`) with a user and password. The session cookie
/// lives in `AccessTokenCache` (memory only) and is bound to the server and the
/// credential, so it is never sent anywhere else.
public struct QBittorrentClient: Sendable {
    private let baseURL: URL
    private let serviceID: UUID
    private let credential: String
    private let tokenCache: AccessTokenCache
    private let httpClient: any HTTPClientProtocol

    /// Shorter than qBittorrent's own session timeout (1 hour by default).
    static let sessionLifetime: TimeInterval = 30 * 60

    public init(baseURL: URL, serviceID: UUID, credential: String, tokenCache: AccessTokenCache, httpClient: any HTTPClientProtocol = HTTPClient()) {
        self.baseURL = baseURL; self.serviceID = serviceID; self.credential = credential
        self.tokenCache = tokenCache; self.httpClient = httpClient
    }

    public func checkConnection() async throws {
        _ = try await torrents()
    }

    func torrents() async throws -> [QBittorrentTorrent] {
        try await withSession { headers in
            let list: LossyArray<QBittorrentTorrent> = try await httpClient.fetchJSON(HTTPRequestSpec(
                method: .get, url: endpoint(baseURL, ["api", "v2", "torrents", "info"]), headers: headers
            ))
            return list.elements
        }
    }

    public func pause(hash: String) async throws {
        // qBittorrent 5 renamed pause/resume to stop/start.
        try await post(["stop", "pause"], [("hashes", hash)])
    }

    public func resume(hash: String) async throws {
        try await post(["start", "resume"], [("hashes", hash)])
    }

    public func delete(hash: String, deleteFiles: Bool) async throws {
        try await post(["delete"], [("hashes", hash), ("deleteFiles", deleteFiles ? "true" : "false")])
    }

    // MARK: Requests

    /// Tries the names in order: only a 404 (this version doesn't know that
    /// name, nothing was done) moves on to the next one.
    private func post(_ names: [String], _ form: [(String, String)]) async throws {
        // "all" or "a|b" would act on other torrents than the one confirmed.
        guard form.allSatisfy({ $0.0 != "hashes" || Self.isHash($0.1) }) else { throw ServiceProviderError.invalidResponse }
        try await withSession { headers in
            for (index, name) in names.enumerated() {
                do {
                    try await httpClient.sendAction(HTTPRequestSpec(
                        method: .post, url: endpoint(baseURL, ["api", "v2", "torrents", name]),
                        headers: headers.merging(["Content-Type": "application/x-www-form-urlencoded"]) { _, new in new },
                        body: Data(encodedPairs(form).utf8)
                    ))
                    return
                } catch ServiceProviderError.unexpectedStatus(404) where index + 1 < names.count {
                    continue
                }
            }
        }
    }

    static func isHash(_ text: String) -> Bool {
        (text.count == 40 || text.count == 64) && text.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    /// Runs `work` with the session's cookie. An expired session answers 403:
    /// it is forgotten and reported as an unexpected answer, not as a refused
    /// password, so the next refresh signs in again. A 403 right after signing
    /// in is a real refusal and pauses the service, instead of a login at every
    /// refresh. Nothing is sent twice.
    private func withSession<T: Sendable>(_ work: (_ headers: [String: String]) async throws -> T) async throws -> T {
        let (cookie, isNew) = try await sessionCookie()
        do {
            return try await work(cookie.isEmpty ? [:] : ["Cookie": cookie])
        } catch ServiceProviderError.forbidden {
            await tokenCache.invalidate(serviceID, token: cookie)
            throw isNew ? ServiceProviderError.forbidden : .unexpectedStatus(403)
        }
    }

    private func sessionCookie() async throws -> (cookie: String, isNew: Bool) {
        let parts = credential.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { throw ServiceProviderError.unauthorized }
        let spec = HTTPRequestSpec(
            method: .post, url: endpoint(baseURL, ["api", "v2", "auth", "login"]),
            headers: ["Content-Type": "application/x-www-form-urlencoded"],
            body: Data(encodedPairs([("username", String(parts[0])), ("password", String(parts[1]))]).utf8)
        )
        let httpClient = httpClient
        let signedIn = Mutex(false)
        let cookie = try await tokenCache.token(for: serviceID, credential: "\(baseURL.absoluteString)\n\(credential)") {
            // 401, or 200 "Fails." before qBittorrent 5.2: wrong password. 403:
            // too many failures, this IP is banned for a while. Both pause the
            // service (never tried again on their own).
            let (data, response) = try await httpClient.fetchResponse(spec)
            guard response.statusCode == 200 || response.statusCode == 204 else {
                throw ServiceProviderError.unexpectedStatus(response.statusCode)
            }
            if response.statusCode == 200 {
                let answer = String(decoding: data.prefix(16), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if answer == "Fails." { throw ServiceProviderError.unauthorized }
                guard answer == "Ok." else { throw ServiceProviderError.invalidResponse }
            }
            // No cookie: authentication is bypassed for this network.
            let cookie = Self.sessionCookie(in: response.value(forHTTPHeaderField: "Set-Cookie") ?? "")
            signedIn.withLock { $0 = true }
            return AccessToken(value: cookie ?? "", expiresAt: Date.now.addingTimeInterval(Self.sessionLifetime))
        }
        return (cookie, signedIn.withLock { $0 })
    }

    /// `SID=…` or `QBT_SID_8080=…` among the cookies set by the answer (a proxy
    /// may add its own, joined with commas).
    static func sessionCookie(in header: String) -> String? {
        for piece in header.split(whereSeparator: { $0 == ";" || $0 == "," }) {
            let text = piece.trimmingCharacters(in: .whitespaces)
            guard let equal = text.firstIndex(of: "=") else { continue }
            let name = text[..<equal]
            if (name == "SID" || name.hasPrefix("QBT_SID")) && text.index(after: equal) != text.endIndex { return text }
        }
        return nil
    }
}

struct QBittorrentTorrent: Decodable, Sendable, Hashable {
    let hash: String
    let name: String
    let state: String
    let category: String?
    let size: Double?
    let remaining: Double?
    /// 0…1.
    let progress: Double
    let downloadSpeed: Double
    let eta: Int?
    let addedOn: Date?

    enum CodingKeys: String, CodingKey {
        case hash, name, state, category, size, progress, dlspeed, eta
        case amountLeft = "amount_left", addedOn = "added_on"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let hash = c.lenientString(.hash), !hash.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .hash, in: c, debugDescription: "torrent without hash")
        }
        self.hash = hash.lowercased()
        name = c.lenientString(.name) ?? hash
        state = c.lenientString(.state) ?? ""
        category = c.lenientString(.category).flatMap { $0.isEmpty ? nil : $0 }
        size = c.lenientDouble(.size)
        remaining = c.lenientDouble(.amountLeft)
        progress = min(max(c.lenientDouble(.progress) ?? 0, 0), 1)
        downloadSpeed = max(c.lenientDouble(.dlspeed) ?? 0, 0)
        // 8640000 (100 days) means "never".
        eta = c.lenientInt(.eta).flatMap { (1..<8_640_000).contains($0) ? $0 : nil }
        addedOn = c.lenientDouble(.addedOn).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
    }

    /// Finished torrents only seed: they aren't downloads any more.
    var isUnfinished: Bool { progress < 1 || downloadState == .failed }

    var downloadState: MediaDownload.State {
        switch state {
        case "error", "missingFiles": .failed
        case "stoppedDL", "pausedDL", "stoppedUP", "pausedUP": .paused
        case "queuedDL", "queuedUP": .queued
        case "stalledDL": .stalled
        case "checkingDL", "checkingUP", "checkingResumeData", "moving", "metaDL", "forcedMetaDL": .checking
        case "uploading", "stalledUP", "forcedUP": .completed
        default: .downloading
        }
    }
}
