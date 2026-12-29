import Foundation
import PatchNodeCore
import MediaKit

/// What can be done on a download. Each one is confirmed first (`ActionsSection`)
/// and sent once.
nonisolated enum MediaDownloadAction: String {
    case pause, resume
    /// Removed with its files.
    case delete
    /// Removed, and another release is searched (Radarr, Sonarr, Lidarr).
    case blocklist
    /// Removed from qBittorrent, the files stay.
    case removeOnly
}

extension ServiceStore where Snapshot == MediaServiceSnapshot, Inventory == MediaInventory {
    func perform(_ action: MediaDownloadAction, on download: MediaDownload) async -> ActionOutcome {
        let outcome: ActionOutcome
        switch action {
        case .delete, .blocklist:
            if let entry = download.queueEntry {
                outcome = await run(on: entry.serviceID) { service, credential, http in
                    try await ServarrClient(kind: entry.kind, baseURL: service.url, apiKey: credential, httpClient: http)
                        .removeFromQueue(id: entry.id, blocklist: action == .blocklist)
                    return String(localized: "Removed.")
                }
            } else {
                outcome = await onTorrent(download) { client, hash in
                    try await client.delete(hash: hash, deleteFiles: true)
                    return String(localized: "Removed.")
                }
            }
        case .removeOnly:
            outcome = await onTorrent(download) { client, hash in
                try await client.delete(hash: hash, deleteFiles: false)
                return String(localized: "Removed.")
            }
        case .pause:
            outcome = await onTorrent(download) { client, hash in
                try await client.pause(hash: hash)
                return String(localized: "Paused.")
            }
        case .resume:
            outcome = await onTorrent(download) { client, hash in
                try await client.resume(hash: hash)
                return String(localized: "Resumed.")
            }
        }
        // The list refreshes in the background: the result shows right away.
        Task { await refreshAfterAction() }
        return outcome
    }

    /// Requests a search result from the service that found it.
    func request(_ request: MediaSearchResult.Request, from serviceID: UUID) async -> ActionOutcome {
        let outcome = await run(on: serviceID) { service, credential, http in
            let result = try await service.kind == .aurral
                ? AurralClient(baseURL: service.url, apiKey: credential, httpClient: http).request(request)
                : SeerrClient(baseURL: service.url, apiKey: credential, httpClient: http).request(request)
            return switch result {
            case .requested: String(localized: "Requested.")
            case .alreadyRequested: String(localized: "Already there or already requested.")
            }
        }
        Task { await refreshAfterAction() }
        return outcome
    }

    /// Asks Plex to look for new files in a library.
    func scan(libraryKey: String, on serviceID: UUID) async -> ActionOutcome {
        let outcome = await run(on: serviceID) { service, credential, http in
            try await PlexClient(baseURL: service.url, token: credential, httpClient: http).scan(libraryKey: libraryKey)
            return String(localized: "Scan started.")
        }
        Task { await refreshAfterAction() }
        return outcome
    }

    private func onTorrent(
        _ download: MediaDownload, _ work: @Sendable (QBittorrentClient, _ hash: String) async throws -> String
    ) async -> ActionOutcome {
        guard let torrent = download.torrent else { return .failed(String(localized: "This target can't be acted on.")) }
        return await run(on: torrent.serviceID) { service, credential, http in
            let client = QBittorrentClient(
                baseURL: service.url, serviceID: service.id, credential: credential, tokenCache: MediaSessions.cache, httpClient: http
            )
            return try await work(client, torrent.hash)
        }
    }

    /// Runs `work` with the service's credential and a transport that never
    /// sends twice, and turns its error into a sentence.
    private func run(
        on serviceID: UUID, _ work: @Sendable (ServiceDescriptor, _ credential: String, HTTPClient) async throws -> String
    ) async -> ActionOutcome {
        guard let (service, credential) = await credentials(for: serviceID) else {
            return .failed(String(localized: "The service is unavailable or paused; nothing was sent."))
        }
        do {
            return .succeeded(try await work(service, credential, httpClient(for: service, maxAttempts: 1)))
        } catch ServiceProviderError.unauthorized {
            reportRejectedToken(for: serviceID, state: .unauthorized)
            return .failed(String(localized: "The token was rejected."))
        } catch ServiceProviderError.forbidden where service.kind == .qBittorrent {
            // The login itself was refused (address banned): the password isn't
            // sent again by the refresh that follows.
            reportRejectedToken(for: serviceID, state: .forbidden)
            return .failed(String(localized: "Refused by the service: this account lacks the right, or its quota is used up."))
        } catch ServiceProviderError.forbidden {
            // Seerr's quota or a right missing for this action only: the service
            // itself still answers, so it isn't paused.
            return .failed(String(localized: "Refused by the service: this account lacks the right, or its quota is used up."))
        } catch ServiceProviderError.unexpectedStatus(404) {
            return .failed(String(localized: "The service no longer knows it. Pull to refresh the list."))
        } catch ServiceProviderError.unreachable {
            return .failed(String(localized: "No answer in time; the action may still complete. Pull to refresh in a moment."))
        } catch is CancellationError {
            return .failed(String(localized: "Interrupted; the action may still complete. Pull to refresh in a moment."))
        } catch {
            let reason = ServiceLoadState(error: error).message ?? String(localized: "unexpected response")
            return .failed(String(localized: "The action failed: \(reason)."))
        }
    }
}
