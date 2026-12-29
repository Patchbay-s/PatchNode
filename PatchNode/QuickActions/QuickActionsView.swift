import SwiftUI
import PatchNodeCore
import ProxmoxKit
import DockerKit
import MediaKit

/// Something a quick action can restart or scan.
enum QuickTarget: Identifiable {
    case guest(SharedSnapshot.GuestTarget)
    case container(SharedSnapshot.ContainerTarget)
    case library(SharedSnapshot.LibraryTarget)

    /// Stays the same when a container is recreated (new ID, same name): kept
    /// in the favorites.
    var id: String {
        switch self {
        case .guest(let guest): "guest|\(guest.id)"
        case .container(let container): "container|\(container.serviceID.uuidString)|\(container.endpointID.map(String.init) ?? "")|\(container.name)"
        case .library(let library): "library|\(library.id)"
        }
    }

    var name: String {
        switch self {
        case .guest(let guest): guest.name
        case .container(let container): container.name
        case .library(let library): library.name
        }
    }

    var detail: String {
        switch self {
        case .guest(let guest): "\(GuestEntity.label(guest)) · \(guest.node)"
        case .container(let container): container.host
        case .library(let library): library.serviceName
        }
    }

    var systemImage: String {
        switch self {
        case .guest(let guest): guest.type == "lxc" ? "cube" : "desktopcomputer"
        case .container: "shippingbox"
        case .library: "play.rectangle"
        }
    }

    var serviceName: String {
        switch self {
        case .guest(let guest): guest.serviceName
        case .container(let container): container.serviceName
        case .library(let library): library.serviceName
        }
    }

    /// Same key as the detail screens: one action at a time on a target,
    /// wherever it is launched from.
    var targetKey: String {
        switch self {
        case .guest(let guest): guest.id
        case .container(let container): container.id
        case .library(let library): "library|\(library.id)"
        }
    }

    var targetDescription: String {
        switch self {
        case .guest(let guest): "\(GuestEntity.label(guest)) “\(guest.name)” (\(guest.node))"
        case .container(let container): String(localized: "container “\(container.name)” (\(String(container.containerID.prefix(12)))) on \(container.host)")
        case .library(let library): String(localized: "Plex library “\(library.name)”")
        }
    }

    var option: ActionOption {
        switch self {
        case .guest, .container:
            ActionOption(id: "restart", title: String(localized: "action.restart", defaultValue: "Restart"), systemImage: "arrow.clockwise", isForced: false)
        case .library:
            ActionOption(id: "scan", title: String(localized: "Scan for new files"), systemImage: "arrow.triangle.2.circlepath", isForced: false)
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || name.localizedStandardContains(query) || detail.localizedStandardContains(query)
    }
}

/// Favorites of the quick actions: target IDs only, no secret.
enum QuickActionFavorites {
    static let key = "quickActionFavorites"

    static func decode(_ stored: String) -> [String] {
        stored.split(separator: "\n").map(String.init)
    }

    static func toggled(_ id: String, in stored: String) -> String {
        let ids = decode(stored)
        return (ids.contains(id) ? ids.filter { $0 != id } : ids + [id]).joined(separator: "\n")
    }
}

/// Restart an LXC, a VM or a container, or have Plex scan a library, without
/// going through their screens. Favorites come first, ready to launch.
struct QuickActionsView: View {
    @Environment(ProxmoxStore.self) private var proxmoxStore
    @Environment(DockerStore.self) private var dockerStore
    @Environment(MediaStore.self) private var mediaStore
    @Environment(ActionLog.self) private var actionLog
    @AppStorage(QuickActionFavorites.key) private var storedFavorites = ""
    @AppStorage(RefreshSettings.key) private var refreshInterval = RefreshSettings.defaultInterval
    @State private var searchText = ""

    /// The media services only matter here for the libraries of Plex.
    private var stores: [any ManagedStore] {
        mediaStore.services(of: .plex).isEmpty ? [proxmoxStore, dockerStore] : [proxmoxStore, dockerStore, mediaStore]
    }

    var body: some View {
        let libraries = mediaStore.inventory.sharedLibraryTargets().map(QuickTarget.library)
        let guests = proxmoxStore.inventory.sharedGuestTargets().map(QuickTarget.guest)
        let containers = dockerStore.inventory.sharedContainerTargets().map(QuickTarget.container)
        let all = libraries + guests + containers
        let favorites = QuickActionFavorites.decode(storedFavorites)
        let query = searchText.trimmingCharacters(in: .whitespaces)
        List {
            if query.isEmpty {
                Section("Favorites") {
                    // In the order they were added; those gone meanwhile are skipped.
                    ForEach(favorites.compactMap { id in all.first { $0.id == id } }) { target in
                        row(target, isFavorite: true)
                    }
                    if favorites.isEmpty {
                        Text("Tap a star to keep a target here.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            group("Plex libraries", libraries, query: query, favorites: favorites)
            group("VMs and LXC", guests, query: query, favorites: favorites)
            group("Containers", containers, query: query, favorites: favorites)
        }
        .readableWidth(ReadableWidth.data)
        .navigationTitle("Quick actions")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: Text("Search by name"))
        .tabBarClearance()
        .overlay {
            if all.isEmpty {
                ContentUnavailableView("Nothing to act on yet.", systemImage: "bolt.slash")
            } else if !query.isEmpty, !all.contains(where: { $0.matches(query) }) {
                ContentUnavailableView.search(text: query)
            }
        }
        .refreshable { await refresh { await $0.refresh(force: true) } }
        .polling(every: refreshInterval) {
            let maxAge = max(refreshInterval - 5, 5)
            await refresh { await $0.refresh(ifOlderThan: maxAge) }
        }
    }

    private func refresh(_ work: @escaping @MainActor (any ManagedStore) async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            for store in stores where !store.services.isEmpty {
                group.addTask { await work(store) }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: LocalizedStringKey, _ targets: [QuickTarget], query: String, favorites: [String]) -> some View {
        let shown = targets.filter { $0.matches(query) && (!query.isEmpty || !favorites.contains($0.id)) }
        if !shown.isEmpty {
            Section(title) {
                ForEach(shown) { target in
                    row(target, isFavorite: favorites.contains(target.id))
                }
            }
        }
    }

    /// Tapping the name asks for the confirmation; the star keeps it on top.
    private func row(_ target: QuickTarget, isFavorite: Bool) -> some View {
        HStack {
            ActionsSection(
                options: [target.option], targetKey: target.targetKey, targetDescription: target.targetDescription,
                serviceName: target.serviceName, rowLabel: AnyView(label(target))
            ) { _ in
                await perform(target)
            }
            Spacer(minLength: 8)
            Button {
                storedFavorites = QuickActionFavorites.toggled(target.id, in: storedFavorites)
            } label: {
                Label(isFavorite ? "Remove from favorites" : "Add to favorites", systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.yellow)
            }
            // Moving the row would lose the result of the action it runs.
            .disabled(actionLog.inFlightTargets.contains(target.targetKey))
        }
        // Two buttons in one row: each reacts to its own tap only.
        .buttonStyle(.borderless)
    }

    private func label(_ target: QuickTarget) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(verbatim: target.name).foregroundStyle(Color.primary)
                Text(verbatim: "\(target.option.title) · \(target.detail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: target.systemImage)
        }
        .accessibilityElement(children: .combine)
    }

    private func perform(_ target: QuickTarget) async -> ActionOutcome {
        switch target {
        case .guest(let guest):
            guard let actionTarget = ProxmoxActionTarget(shared: guest) else {
                return .failed(String(localized: "This target can't be acted on."))
            }
            let outcome = await proxmoxStore.perform(.reboot, on: actionTarget)
            Task { await proxmoxStore.refreshAfterAction() }
            return outcome
        case .container(let container):
            let outcome = await dockerStore.perform(
                .restart, on: DockerHost(shared: container), containerID: container.containerID, serviceID: container.serviceID
            )
            Task { await dockerStore.refreshAfterAction() }
            return outcome
        case .library(let library):
            return await mediaStore.scan(libraryKey: library.key, on: library.serviceID)
        }
    }
}
