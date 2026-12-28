import Foundation
import PatchNodeCore
import MediaKit

typealias MediaStore = ServiceStore<MediaServiceSnapshot, MediaInventory>

/// qBittorrent's session cookies: memory only, shared by the refreshes and the
/// actions so there is a single sign-in, dropped in the background.
nonisolated enum MediaSessions {
    static let cache = AccessTokenCache()
}

extension ServiceStore where Snapshot == MediaServiceSnapshot, Inventory == MediaInventory {
    static func media(secretStore: any SecretStore) -> MediaStore {
        MediaStore(
            secretStore: secretStore,
            fetch: { service, credential, httpClient in
                try await MediaProvider.loadSnapshot(
                    kind: service.kind, baseURL: service.url, credential: credential,
                    serviceID: service.id, serviceName: service.name,
                    tokenCache: MediaSessions.cache, httpClient: httpClient
                )
            },
            makeInventory: { MediaInventory(snapshots: $0) },
            level: { inventory, failed, total in inventory.level(failedServices: failed, totalServices: total) },
            onEnterBackground: { await MediaSessions.cache.removeAll() }
        )
    }

    func services(of kind: ServiceKind) -> [ServiceDescriptor] {
        services.filter { $0.kind == kind }
    }

    /// Whether the search has a service to ask.
    var canSearch: Bool {
        services.contains { $0.kind == .seerr || $0.kind == .aurral }
    }

    /// Whether a service can announce releases.
    var hasCalendar: Bool {
        services.contains { [.radarr, .sonarr, .lidarr].contains($0.kind) }
    }
}
