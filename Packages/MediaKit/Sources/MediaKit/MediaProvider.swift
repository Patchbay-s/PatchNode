import Foundation
import PatchNodeCore

public enum MediaProviderError: Error, Sendable, Equatable {
    case unreachable
    case unsupportedKind
    /// Another application answers at this address (Radarr for Sonarr…).
    case wrongApplication(String)
}

/// Radarr, Sonarr, Lidarr, Prowlarr, qBittorrent, Seerr, Aurral or Plex.
public struct MediaProvider: ServiceProvider {
    public static let supportedKinds: [ServiceKind] = [
        .radarr, .sonarr, .lidarr, .prowlarr, .qBittorrent, .seerr, .aurral, .plex,
    ]

    public let id: UUID
    public let kind: ServiceKind
    public let displayName: String
    private let baseURL: URL
    private let credential: String
    private let tokenCache: AccessTokenCache
    private let httpClient: any HTTPClientProtocol

    /// `credential`: an API key, a Plex token, or `user:password` (qBittorrent).
    public init(
        id: UUID, kind: ServiceKind, displayName: String, baseURL: URL, credential: String,
        tokenCache: AccessTokenCache = AccessTokenCache(), httpClient: any HTTPClientProtocol = HTTPClient()
    ) {
        self.id = id; self.kind = kind; self.displayName = displayName; self.baseURL = baseURL
        self.credential = credential; self.tokenCache = tokenCache; self.httpClient = httpClient
    }

    public func healthCheck() async throws -> HealthStatus {
        do {
            switch kind {
            case .radarr, .sonarr, .lidarr:
                try await ServarrClient(kind: kind, baseURL: baseURL, apiKey: credential, httpClient: httpClient).checkConnection()
            case .prowlarr:
                try await ProwlarrClient(baseURL: baseURL, apiKey: credential, httpClient: httpClient).checkConnection()
            case .qBittorrent:
                try await QBittorrentClient(baseURL: baseURL, serviceID: id, credential: credential, tokenCache: tokenCache, httpClient: httpClient).checkConnection()
            case .seerr:
                try await SeerrClient(baseURL: baseURL, apiKey: credential, httpClient: httpClient).checkConnection()
            case .aurral:
                try await AurralClient(baseURL: baseURL, apiKey: credential, httpClient: httpClient).checkConnection()
            case .plex:
                try await PlexClient(baseURL: baseURL, token: credential, httpClient: httpClient).checkConnection()
            default:
                return .degraded("unsupported service")
            }
            return .ok
        } catch ServiceProviderError.blockedByProxy {
            // The reverse proxy refused (VPN off?): not a token problem.
            return .unreachable(ServiceProviderError.blockedByProxy)
        } catch ServiceProviderError.unauthorized, ServiceProviderError.forbidden {
            return .unauthorized
        } catch ServiceProviderError.unexpectedStatus(let code) {
            return .degraded("HTTP \(code)")
        } catch ServiceProviderError.invalidResponse, ServiceProviderError.decodingFailed {
            return .degraded("invalid response")
        } catch MediaProviderError.wrongApplication(let name) {
            // Shown in the form: the server's text is cut short.
            return .degraded(String(name.prefix(40)))
        } catch let error as CancellationError {
            throw error
        } catch {
            return .unreachable(MediaProviderError.unreachable)
        }
    }

    public func summary() async throws -> ServiceSummary {
        let snapshot = try await Self.loadSnapshot(
            kind: kind, baseURL: baseURL, credential: credential, serviceID: id, serviceName: displayName,
            tokenCache: tokenCache, httpClient: httpClient
        )
        let inventory = MediaInventory(snapshots: [snapshot])
        return ServiceSummary(
            headline: String(inventory.downloads.count),
            details: ["downloads": String(inventory.downloads.count), "problems": String(inventory.problems.count)]
        )
    }

    /// The service's main read decides its state; the others (health, disks,
    /// calendar, history) are left out when they fail.
    public static func loadSnapshot(
        kind: ServiceKind, baseURL: URL, credential: String, serviceID: UUID, serviceName: String,
        tokenCache: AccessTokenCache, httpClient: any HTTPClientProtocol, now: Date = .now
    ) async throws -> MediaServiceSnapshot {
        var snapshot = MediaServiceSnapshot(serviceID: serviceID, serviceName: serviceName, kind: kind)
        switch kind {
        case .radarr, .sonarr, .lidarr:
            let client = ServarrClient(kind: kind, baseURL: baseURL, apiKey: credential, httpClient: httpClient)
            // First alone: a refused key is sent once, not four times.
            snapshot.queue = try await client.queue()
            let start = now.addingTimeInterval(-86_400)
            let end = now.addingTimeInterval(Double(MediaInventory.calendarDays) * 86_400)
            async let health = optional { try await client.health() }
            async let disks = optional { try await client.diskSpace() }
            async let calendar = optional { try await client.calendar(from: start, to: end) }
            snapshot.health = try await health ?? []
            snapshot.disks = try await disks ?? []
            snapshot.calendar = try await calendar ?? []
        case .prowlarr:
            let client = ProwlarrClient(baseURL: baseURL, apiKey: credential, httpClient: httpClient)
            snapshot.indexers = try await client.indexers()
            async let statuses = optional { try await client.statuses() }
            async let health = optional { try await client.health() }
            async let history = optional { try await client.history() }
            snapshot.indexerStatuses = try await statuses ?? []
            snapshot.health = try await health ?? []
            snapshot.searches = try await history ?? []
        case .qBittorrent:
            let client = QBittorrentClient(baseURL: baseURL, serviceID: serviceID, credential: credential, tokenCache: tokenCache, httpClient: httpClient)
            snapshot.torrents = try await client.torrents().filter(\.isUnfinished)
        case .seerr:
            snapshot.pendingRequests = try await SeerrClient(baseURL: baseURL, apiKey: credential, httpClient: httpClient).pendingRequests()
        case .aurral:
            let client = AurralClient(baseURL: baseURL, apiKey: credential, httpClient: httpClient)
            snapshot.activity = try await client.activity()
            snapshot.disks = try await optional { try await client.disks() } ?? []
        case .plex:
            snapshot.libraries = try await PlexClient(baseURL: baseURL, token: credential, httpClient: httpClient).libraries()
        default:
            throw MediaProviderError.unsupportedKind
        }
        return snapshot
    }
}
