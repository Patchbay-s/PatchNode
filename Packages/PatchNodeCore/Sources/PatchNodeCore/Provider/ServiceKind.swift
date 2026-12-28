public enum ServiceKind: String, Sendable, Codable, CaseIterable {
    case proxmoxVE
    case proxmoxBackupServer
    case dockerPortainer
    case dockerSocketProxy
    case tailscale
    case grafana
    case prometheus
    case alertmanager
    case uptimeKuma
    case crowdSec
    case homeAssistant
    case adGuardHome
    case nginxProxyManager
    case glances
    // Media (1.4). New kinds go at the end: the demo IDs follow this order.
    case radarr
    case sonarr
    case lidarr
    case prowlarr
    case qBittorrent
    case seerr
    case aurral
    case plex
}
